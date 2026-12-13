#include <rnnoise.h>
#include <soxr.h>
#include <stdlib.h>

int denoise(const float *input, int n, float *output, const char *path) {
    static RNNModel *model;
    if (!model) model = rnnoise_model_from_filename(path);
    if (!model) return 1;
    DenoiseState *state = rnnoise_create(model);
    int padded = (3*n+479)/480*480+960;
    float *buffer = calloc(padded, sizeof(float));
    size_t count;
    int error = 1;
    if (!state || !buffer) goto done;
    if (soxr_oneshot(16000,48000,1,input,n,NULL,buffer,padded,&count,NULL,NULL,NULL) || count != 3*n) goto done;
    for (int i=0;i<padded;i++) buffer[i] *= 32768;
    for (int i=0;i<padded;i+=480) rnnoise_process_frame(state,buffer+i,buffer+i);
    for (int i=0;i<n*3;i++) buffer[i+960] /= 32768;
    if (!soxr_oneshot(48000,16000,1,buffer+960,n*3,NULL,output,n,&count,NULL,NULL,NULL) && count == n) error = 0;
done:
    if (state) rnnoise_destroy(state);
    free(buffer);
    return error;
}
