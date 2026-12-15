#include <sys/resource.h>
#include <transcribe.h>

#include <algorithm>
#include <cassert>
#include <chrono>
#include <cstdio>
#include <cstdlib>
#include <fstream>
#include <string>
#include <thread>
#include <vector>

using Clock = std::chrono::steady_clock;
using Ms    = std::chrono::duration<double, std::milli>;

static double elapsed(Clock::time_point start) {
    return Ms(Clock::now() - start).count();
}

static double cpu() {
    rusage r{};
    getrusage(RUSAGE_SELF, &r);
    return 1000. * (r.ru_utime.tv_sec + r.ru_stime.tv_sec) + (r.ru_utime.tv_usec + r.ru_stime.tv_usec) / 1000.;
}

static void check(transcribe_status s) {
    if (s != TRANSCRIBE_OK) {
        fprintf(stderr, "failure: %s\n", transcribe_status_string(s));
        exit(1);
    }
}

static transcribe_session * create(transcribe_model * model) {
    transcribe_session_params p;
    transcribe_session_params_init(&p);
    p.n_threads            = 4;
    transcribe_session * s = nullptr;
    check(transcribe_session_init(model, &p, &s));
    return s;
}

static void begin(transcribe_session * s, transcribe_run_params & run) {
    transcribe_stream_params p;
    transcribe_stream_params_init(&p);
    check(transcribe_stream_begin(s, &run, &p));
}

static void lifecycle(transcribe_model *         m,
                      transcribe_session *       s,
                      transcribe_run_params &    run,
                      const std::vector<float> & pcm) {
    assert(pcm.size() > 35000);
    if (const char * path = std::getenv("VOICEPEN_SECOND_MODEL")) {
        transcribe_model_load_params load;
        transcribe_model_load_params_init(&load);
        load.backend              = TRANSCRIBE_BACKEND_METAL;
        transcribe_model * second = nullptr;
        begin(s, run);
        check(transcribe_stream_feed(s, pcm.data(), 5280, nullptr));
        check(transcribe_model_load_file(path, &load, &second));
        auto next = create(second);
        begin(next, run);
        check(transcribe_stream_feed(next, pcm.data(), pcm.size(), nullptr));
        check(transcribe_stream_finalize(next, nullptr));
        transcribe_session_free(next);
        transcribe_model_free(second);
        check(transcribe_stream_feed(s, pcm.data() + 5280, pcm.size() - 5280, nullptr));
        check(transcribe_stream_finalize(s, nullptr));
        std::string expected = transcribe_full_text(s);
        transcribe_stream_reset(s);
        begin(s, run);
        check(transcribe_stream_feed(s, pcm.data(), pcm.size(), nullptr));
        check(transcribe_stream_finalize(s, nullptr));
        assert(!expected.empty() && expected == transcribe_full_text(s));
        transcribe_stream_reset(s);
    }
    auto other = create(m);
    begin(s, run);
    begin(other, run);
    std::vector<float> quiet(16000);
    check(transcribe_stream_feed(s, pcm.data(), pcm.size(), nullptr));
    assert(transcribe_n_tokens(s) > 0);
    check(transcribe_stream_feed(other, quiet.data(), quiet.size(), nullptr));
    transcribe_set_abort_callback(s, [](void *) { return true; }, nullptr);
    assert(transcribe_stream_feed(s, pcm.data(), 320, nullptr) == TRANSCRIBE_ERR_ABORTED);
    assert(transcribe_stream_finalize(s, nullptr) == TRANSCRIBE_ERR_INVALID_ARG);
    transcribe_set_abort_callback(s, nullptr, nullptr);
    transcribe_stream_reset(s);
    check(transcribe_stream_finalize(other, nullptr));
    assert(!transcribe_n_tokens(other));
    transcribe_session_free(other);
    for (int n : { 319, 320, 321, 5279, 5280, 5281, 10399, 10400, 10401 }) {
        begin(s, run);
        transcribe_stream_update update;
        transcribe_stream_update_init(&update);
        check(transcribe_stream_feed(s, quiet.data(), n, &update));
        assert(update.input_received_ms == n / 16 && !update.is_final);
        assert(update.audio_committed_ms == (n < 5280 ? 0 : n < 10400 ? 320 : 640));
        auto status = transcribe_stream_finalize(s, nullptr);
        assert(status == (n < 320 ? TRANSCRIBE_ERR_INVALID_ARG : TRANSCRIBE_OK));
        assert(!transcribe_n_tokens(s));
        transcribe_stream_reset(s);
        if (n < 320) {
            continue;
        }
        begin(s, run);
        check(transcribe_stream_feed(s, pcm.data() + 24000, n, &update));
        check(transcribe_stream_finalize(s, &update));
        assert(update.is_final && update.buffered_ms == 0);
        std::string expected = transcribe_full_text(s);
        transcribe_stream_reset(s);
        begin(s, run);
        check(transcribe_stream_feed(s, pcm.data() + 24000, n - 1, nullptr));
        check(transcribe_stream_feed(s, pcm.data() + 24000 + n - 1, 1, nullptr));
        check(transcribe_stream_finalize(s, nullptr));
        assert(expected == transcribe_full_text(s));
        transcribe_stream_reset(s);
    }
}

int main(int argc, char ** argv) {
    if (argc < 4) {
        return 2;
    }
    std::ifstream f(argv[2], std::ios::binary | std::ios::ate);
    assert(f && f.tellg() > 0 && f.tellg() % 4 == 0);
    std::vector<float> pcm(f.tellg() / 4);
    assert(f.seekg(0).read(reinterpret_cast<char *>(pcm.data()), pcm.size() * 4));
    transcribe_model_load_params load;
    transcribe_model_load_params_init(&load);
    load.backend             = TRANSCRIBE_BACKEND_METAL;
    transcribe_model * model = nullptr;
    auto               t     = Clock::now();
    check(transcribe_model_load_file(argv[1], &load, &model));
    fprintf(stderr, "%s %s load %.2f ms\n", transcribe_model_variant_string(model), transcribe_model_backend(model),
            elapsed(t));
    transcribe_capabilities caps;
    transcribe_capabilities_init(&caps);
    check(transcribe_model_get_capabilities(model, &caps));
    assert(std::string(transcribe_model_backend(model)).find("MTL") == 0);
    auto                  s = create(model);
    transcribe_run_params run;
    transcribe_run_params_init(&run);
    run.timestamps = TRANSCRIBE_TIMESTAMPS_NONE;
    for (int arg = 3; arg < argc; arg++) {
        std::string mode = argv[arg];
        if (mode == "reject") {
            assert(!caps.supports_streaming);
            assert(transcribe_stream_begin(s, &run, nullptr) == TRANSCRIBE_ERR_NOT_IMPLEMENTED);
            continue;
        }
        if (mode != "batch") {
            assert(caps.supports_streaming);
        }
        if (mode == "test") {
            lifecycle(model, s, run, pcm);
            continue;
        }
        bool                paced  = mode == "paced";
        int                 packet = paced ? 1600 : atoi(argv[arg]);
        double              first = -1, audio = -1, lag = 0, finish = 0;
        std::vector<double> feeds;
        double              before = cpu();
        auto                start  = Clock::now();
        if (mode == "batch") {
            check(transcribe_run(s, pcm.data(), pcm.size(), &run));
        } else {
            begin(s, run);
            int irregular[] = { 1, 319, 997, 8400, 1600, 17 };
            for (int i = 0; i < int(pcm.size());) {
                int n = std::min(packet ? packet : irregular[feeds.size() % 6], int(pcm.size()) - i);
                assert(n > 0);
                if (paced) {
                    std::this_thread::sleep_until(start + Ms((i + n) / 16.));
                    lag = std::max(lag, elapsed(start) - (i + n) / 16.);
                }
                t = Clock::now();
                check(transcribe_stream_feed(s, pcm.data() + i, n, nullptr));
                feeds.push_back(elapsed(t));
                i += n;
                if (first < 0 && *transcribe_full_text(s)) {
                    first = elapsed(start);
                    audio = i / 16.;
                }
            }
            t = Clock::now();
            check(transcribe_stream_finalize(s, nullptr));
            finish = elapsed(t);
            assert(transcribe_stream_finalize(s, nullptr) == TRANSCRIBE_ERR_INVALID_ARG);
        }
        rusage r{};
        getrusage(RUSAGE_SELF, &r);
        printf("%s %.3f %.3f %.3f %.3f %.3f %.3f %ld\n", mode.c_str(), elapsed(start), first, audio, finish, lag,
               cpu() - before, r.ru_maxrss);
        for (auto v : feeds) {
            printf("%.3f ", v);
        }
        puts("");
        for (int i = 0; i < transcribe_n_tokens(s); i++) {
            struct transcribe_token token;
            transcribe_token_init(&token);
            check(transcribe_get_token(s, i, &token));
            printf("%d:%lld ", token.id, (long long) token.t0_ms / 40);
        }
        puts("");
        puts(transcribe_full_text(s));
        fflush(stdout);
        transcribe_stream_reset(s);
    }
    transcribe_session_free(s);
    transcribe_model_free(model);
}
