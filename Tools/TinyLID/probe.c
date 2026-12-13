#include <tinylid.h>
#include <mach/mach.h>
#include <sys/resource.h>
#include <stdio.h>
#include <stdlib.h>
#include <time.h>
#include <zlib.h>

static double ms(void) { return clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW) / 1e6; }
static double rss(void) {
    mach_task_basic_info_data_t info;
    mach_msg_type_number_t count = MACH_TASK_BASIC_INFO_COUNT;
    if (task_info(mach_task_self(), MACH_TASK_BASIC_INFO, (task_info_t)&info, &count)) exit(2);
    return info.resident_size / 1048576.;
}

int main(int argc, char **argv) {
    if (argc != 2) return 1;
    double baseline = rss(), start = ms();
    gzFile file = gzopen(argv[1], "rb");
    unsigned char *data = malloc(8000000);
    if (!file || !data) return 1;
    int n = gzread(file, data, 8000000);
    if (n <= 0 || !gzeof(file) || gzclose(file)) return 1;
    double unpacked = ms();
    TinylidModel *model = tinylid_load(data, n);
    if (!model) return 1;
    double loaded = ms();
    free(data);
    printf("%.2f %.2f %.2f %.2f ", unpacked-start, loaded-unpacked, baseline, rss());
    float *audio = calloc(480000, sizeof(float));
    float probs[tinylid_num_languages(model)];
    for (int i=0;i<480000;i++) audio[i] = (float)rand()/(float)RAND_MAX - .5f;
    int seconds[] = {1,1,2,5,10,30};
    for (int i=0;i<6;i++) {
        start = ms();
        if (tinylid_predict(model,audio,seconds[i]*16000,16000,0,probs)) return 1;
        printf("%.2f ", ms()-start);
    }
    free(audio);
    struct rusage usage;
    getrusage(RUSAGE_SELF,&usage);
    printf("%.2f %.2f\n",rss(),usage.ru_maxrss/1048576.);
    tinylid_free(model);
}
