#include <whisper/whisper.h>
#include <VoicePenGigaAM/transcribe.h>
#include <string>
#include <algorithm>

static whisper_vad_context *vad;
static whisper_context *whisper;
static transcribe_model *native;
static std::string text;

extern "C" int load_vad(const char *file) {
    auto params = whisper_vad_default_context_params();
    params.use_gpu = false;
    params.n_threads = 1;
    vad = whisper_vad_init_from_file_with_params(file, params);
    return vad != nullptr;
}

extern "C" int score(const float *pcm, int n, float *out, int capacity) {
    if (!whisper_vad_detect_speech(vad, pcm, n)) return -1;
    int count = whisper_vad_n_probs(vad);
    if (count < 1 || count > capacity) return -1;
    std::copy_n(whisper_vad_probs(vad), count, out);
    auto segments = whisper_vad_segments_from_probs(vad, whisper_vad_default_params());
    int detected = segments ? whisper_vad_segments_n_segments(segments) : 0;
    if (segments) whisper_vad_free_segments(segments);
    return detected;
}

extern "C" int load_asr(const char *file, int is_whisper) {
    if (is_whisper) {
        auto cfg = whisper_context_default_params();
        cfg.use_gpu = true;
        cfg.flash_attn = true;
        whisper = whisper_init_from_file_with_params(file, cfg);
        return whisper != nullptr;
    }
    transcribe_model_load_params cfg;
    transcribe_model_load_params_init(&cfg);
    cfg.backend = TRANSCRIBE_BACKEND_METAL;
    return transcribe_model_load_file(file, &cfg, &native) == TRANSCRIBE_OK;
}

extern "C" const char *asr(const float *pcm, int n, int kind) {
    text.clear();
    if (whisper) {
        auto p = whisper_full_default_params(WHISPER_SAMPLING_GREEDY);
        p.print_progress = p.print_special = p.print_timestamps = p.print_realtime = false;
        p.no_context = p.no_timestamps = p.suppress_nst = true;
        p.single_segment = n <= 160000;
        p.n_threads = 4;
        p.language = kind == 1 ? "ru" : nullptr;
        p.temperature = 0;
        if (whisper_full(whisper, p, pcm, n)) return nullptr;
        for (int i=0; i<whisper_full_n_segments(whisper); ++i)
            text += whisper_full_get_segment_text(whisper, i);
    } else {
        transcribe_session_params cfg;
        transcribe_session_params_init(&cfg);
        cfg.n_threads = 4;
        transcribe_session *s = nullptr;
        if (transcribe_session_init(native, &cfg, &s) != TRANSCRIBE_OK) return nullptr;
        transcribe_run_params p;
        transcribe_run_params_init(&p);
        p.timestamps = TRANSCRIBE_TIMESTAMPS_NONE;
        auto status = transcribe_run(s, pcm, n, &p);
        if (status == TRANSCRIBE_OK && transcribe_full_text(s)) text = transcribe_full_text(s);
        transcribe_session_free(s);
        if (status != TRANSCRIBE_OK) return nullptr;
    }
    return text.c_str();
}

extern "C" void close_models() {
    if (native) transcribe_model_free(native);
    if (whisper) whisper_free(whisper);
    if (vad) whisper_vad_free(vad);
    native = nullptr;
    whisper = nullptr;
    vad = nullptr;
}
