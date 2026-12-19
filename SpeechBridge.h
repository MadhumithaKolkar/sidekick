#include <stdint.h>
void *sk_speech_cpu(const char *path);
void *sk_speech_init(const char *path);
int sk_speech_decode(void *context,const float *audio,int count,const char *language,char *out,int capacity,int retry);

int sk_speech_language(void *context,const float *audio,int count);
