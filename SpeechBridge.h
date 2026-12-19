#include <stdint.h>
void *sk_speech_cpu(const char *path);
void *sk_speech_init(const char *path);
int sk_speech_decode(void *context,const float *audio,int count,const char *language,char *out,int capacity,int retry);

int sk_speech_language(void *context,const float *audio,int count);
void *sk_vad_init(const char *path);
float sk_vad_frame(void *ctx, const float *samples);
int sk_periodic_voice(const float *samples);
void sk_vad_free(void *ctx);
const void *sk_keyword_init(const char *folder);
float sk_keyword_end(const void *model, const float *samples, int count);
int sk_reduce_babble(const float *audio, int count, const float *ambient, int length, float *out);
