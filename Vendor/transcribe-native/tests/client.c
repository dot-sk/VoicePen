#include "transcribe.h"
#include <assert.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <sys/resource.h>

static double now(void) { struct timespec t; clock_gettime(CLOCK_MONOTONIC,&t); return t.tv_sec+t.tv_nsec/1e9; }
static void json_string(const char *s) {
    putchar('"');
    for (const unsigned char *p=(const unsigned char *)s;*p;p++) {
        if (*p=='"'||*p=='\\') {putchar('\\');putchar(*p);}
        else if (*p<32) printf("\\u%04x",*p);
        else putchar(*p);
    }
    putchar('"');
}
static float *read_pcm(const char *path,int *count) {
    FILE *f=fopen(path,"rb"); if (!f) return NULL;
    fseek(f,0,SEEK_END); long size=ftell(f); rewind(f);
    if (size<=0||size%4||size/4>2147483647) {fclose(f);return NULL;}
    float *pcm=malloc((size_t)size);
    if (!pcm||fread(pcm,1,(size_t)size,f)!=(size_t)size) {free(pcm);fclose(f);return NULL;}
    fclose(f); *count=(int)(size/4);return pcm;
}
int main(int argc,char **argv) {
    if(argc<3) return 64;
    assert(transcribe_init_backends_default()==TRANSCRIBE_OK);
    struct transcribe_model_load_params lp;transcribe_model_load_params_init(&lp);
    lp.backend=TRANSCRIBE_BACKEND_METAL;
    if(argc>4 && strcmp(argv[4],"CPU")==0) lp.backend=TRANSCRIBE_BACKEND_CPU;
    struct transcribe_model *m=NULL;
    double start=now();int status=transcribe_model_load_file(argv[1],&lp,&m);double load=now()-start;
    if (status!=TRANSCRIBE_OK) return status;
    printf("{\"actual_backend\":");json_string(transcribe_model_backend(m));puts("}");
    struct transcribe_session_params sp;transcribe_session_params_init(&sp);sp.n_threads=4;
    struct transcribe_session *s=NULL;assert(transcribe_session_init(m,&sp,&s)==TRANSCRIBE_OK);
    int n=0;float *pcm=read_pcm(argv[2],&n);assert(pcm);
    {
        int repeats=argc>3?atoi(argv[3]):3;
        assert(repeats>0);
        assert(transcribe_run(s,pcm,n,NULL)==TRANSCRIBE_OK);
        for(int i=0;i<repeats;i++) {
            start=now();status=transcribe_run(s,pcm,n,NULL);double wall=now()-start;
            struct transcribe_timings tm;transcribe_timings_init(&tm);assert(transcribe_get_timings(s,&tm)==TRANSCRIBE_OK);
            struct rusage usage;getrusage(RUSAGE_SELF,&usage);
            printf("{\"repeat\":%d,\"status\":%d,\"native_wall_s\":%.9f,\"model_load_s\":%.9f,\"mel_ms\":%.6f,\"encode_ms\":%.6f,\"decode_ms\":%.6f,\"peak_rss_bytes\":%ld,\"sample_count\":%d,\"text\":",i,status,wall,load,tm.mel_ms,tm.encode_ms,tm.decode_ms,usage.ru_maxrss,n);
            json_string(transcribe_full_text(s));printf(",\"token_ids\":[");
            for(int token_index=0;token_index<transcribe_n_tokens(s);token_index++) {
                struct transcribe_token token;transcribe_token_init(&token);
                assert(transcribe_get_token(s,token_index,&token)==TRANSCRIBE_OK);
                printf("%s%d",token_index?",":"",token.id);
            }
            puts("]}");fflush(stdout);
            if(status!=TRANSCRIBE_OK) break;
        }
    }
    free(pcm);transcribe_session_free(s);transcribe_model_free(m);return status;
}
