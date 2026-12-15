// Diagnostic for the pinned transcribe.cpp binary. No input audio needed.
#include <stdio.h>
#include <transcribe.h>

#define CHECK(call) do { \
    int code = (call); \
    if (code != 0) { fprintf(stderr, "%s: %s\n", #call, transcribe_status_string(code)); return 1; } \
} while (0)

int main(int argc, char **argv) {
    if (argc != 3) return 2;
    struct transcribe_model_load_params load;
    transcribe_model_load_params_init(&load);
    load.backend = TRANSCRIBE_BACKEND_METAL;
    struct transcribe_model *model = NULL;
    CHECK(transcribe_model_load_file(argv[1], &load, &model));
    struct transcribe_capabilities caps;
    transcribe_capabilities_init(&caps);
    CHECK(transcribe_model_get_capabilities(model, &caps));
    struct transcribe_session_params params;
    transcribe_session_params_init(&params);
    params.n_threads = 4;
    struct transcribe_session *session = NULL;
    CHECK(transcribe_session_init(model, &params, &session));
    struct transcribe_run_params run;
    transcribe_run_params_init(&run);
    run.timestamps = TRANSCRIBE_TIMESTAMPS_NONE;
    struct transcribe_stream_params stream;
    transcribe_stream_params_init(&stream);
    int status = transcribe_stream_begin(session, &run, &stream);
    printf("%s %s supports_streaming=%d begin=%d (%s)\n", transcribe_model_variant_string(model),
           transcribe_model_backend(model), caps.supports_streaming, status, transcribe_status_string(status));
    if (status == TRANSCRIBE_OK) {
        float silence[5280] = {0};
        struct transcribe_stream_update update;
        transcribe_stream_update_init(&update);
        CHECK(transcribe_stream_feed(session, silence, 5280, &update));
        if (update.audio_committed_ms != 320) return 1;
        CHECK(transcribe_stream_finalize(session, NULL));
        transcribe_stream_reset(session);
    }
    transcribe_session_free(session);
    transcribe_model_free(model);
    int expected = argv[2][0] == '1';
    int expected_status = expected ? TRANSCRIBE_OK : TRANSCRIBE_ERR_NOT_IMPLEMENTED;
    return caps.supports_streaming == expected && status == expected_status ? 0 : 1;
}
