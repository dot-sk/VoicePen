#include "transcribe.h"
#include <assert.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static bool cancel(void *ctx) { return ++*(int *)ctx >= 2; }

int main(int argc, char **argv) {
    assert(argc == 3);
    struct transcribe_model_load_params load;
    transcribe_model_load_params_init(&load);
    load.backend = TRANSCRIBE_BACKEND_METAL;
    struct transcribe_model *model = NULL;
    assert(transcribe_model_load_file(argv[1], &load, &model) == TRANSCRIBE_OK);
    assert(strncmp(transcribe_model_backend(model), "MTL", 3) == 0);
    assert(strcmp(transcribe_model_variant_string(model), "gigaam-v4-e2e-rnnt") == 0);
    struct transcribe_capabilities caps;
    transcribe_capabilities_init(&caps);
    assert(transcribe_model_get_capabilities(model, &caps) == TRANSCRIBE_OK);
    assert(caps.n_languages == 2 && caps.max_timestamp_kind == TRANSCRIBE_TIMESTAMPS_TOKEN);
    struct transcribe_session_params params;
    transcribe_session_params_init(&params);
    params.n_threads = 4;
    struct transcribe_session *s = NULL;
    assert(transcribe_session_init(model, &params, &s) == TRANSCRIBE_OK);
    float silence[16000] = {0};
    assert(transcribe_run(s, silence, 16000, NULL) == TRANSCRIBE_OK);
    assert(!*transcribe_full_text(s));
    assert(transcribe_run(s, silence, 0, NULL) != TRANSCRIBE_OK);
    assert(transcribe_run(s, silence, 100, NULL) != TRANSCRIBE_OK);
    silence[100] = NAN;
    assert(transcribe_run(s, silence, 16000, NULL) != TRANSCRIBE_OK);
    FILE *f = fopen(argv[2], "rb");
    assert(f && !fseek(f, 0, SEEK_END));
    int n = (int)(ftell(f) / sizeof(float));
    rewind(f);
    float *pcm = malloc(n * sizeof(float));
    assert(pcm && fread(pcm, sizeof(float), n, f) == (size_t)n);
    fclose(f);
    struct transcribe_run_params run;
    transcribe_run_params_init(&run);
    run.task = TRANSCRIBE_TASK_TRANSLATE;
    assert(transcribe_run(s, pcm, n, &run) != TRANSCRIBE_OK);
    int polls = 0;
    transcribe_set_abort_callback(s, cancel, &polls);
    assert(transcribe_run(s, pcm, n, NULL) == TRANSCRIBE_ERR_ABORTED);
    transcribe_set_abort_callback(s, NULL, NULL);
    transcribe_run_params_init(&run);
    run.timestamps = TRANSCRIBE_TIMESTAMPS_TOKEN;
    assert(transcribe_run(s, pcm, n, &run) == TRANSCRIBE_OK);
    assert(transcribe_n_tokens(s) > 0);
    int64_t last = 0;
    for (int i = 0; i < transcribe_n_tokens(s); ++i) {
        struct transcribe_token token;
        transcribe_token_init(&token);
        assert(transcribe_get_token(s, i, &token) == TRANSCRIBE_OK);
        assert(token.t0_ms >= last && token.t1_ms > token.t0_ms);
        assert(isfinite(token.p) && token.p > 0 && token.p <= 1);
        last = token.t0_ms;
    }
    puts(transcribe_full_text(s));
    free(pcm);
    transcribe_session_free(s);
    transcribe_model_free(model);
}
