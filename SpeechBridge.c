#include "SpeechBridge.h"
#include <TargetConditionals.h>
#include <whisper/whisper.h>
#include <string.h>
void *sk_speech_init(const char *path) {
    struct whisper_context_params p = whisper_context_default_params();
#if TARGET_OS_SIMULATOR
    p.use_gpu = false;
#endif
    return whisper_init_from_file_with_params(path,p);
}
int sk_speech_decode(void *context,const float *audio,int count,const char *language,char *out,int capacity) {
    struct whisper_full_params p = whisper_full_default_params(WHISPER_SAMPLING_GREEDY);
    p.n_threads=4;
    p.no_context=true;
    p.no_timestamps=true;
    p.single_segment=true;
    p.translate=false;
    p.print_progress=p.print_realtime=p.print_timestamps=p.print_special=false;
    p.temperature_inc=0;
    p.greedy.best_of=1;
    p.language=language;
    if (strcmp(language,"hi")==0) p.initial_prompt="नमस्कार, आप कैसे हैं? मैं ठीक हूँ। आज का दिन अच्छा है।";
    if(whisper_full(context,p,audio,count)!=0 || whisper_full_n_segments(context)<1)return -1;
    const char *text=whisper_full_get_segment_text(context,0);
    if(!text || strlen(text)>=capacity)return -1;
    strlcpy(out,text,capacity);
    return 0;
}
