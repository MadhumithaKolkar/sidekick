#include "SpeechBridge.h"
#include <TargetConditionals.h>
#include <whisper/whisper.h>
#include <string.h>
void *sk_speech_cpu(const char *path) {
    struct whisper_context_params p = whisper_context_default_params();
    p.use_gpu = false;
    return whisper_init_from_file_with_params(path,p);
}
void *sk_speech_init(const char *path) {
    struct whisper_context_params p = whisper_context_default_params();
#if TARGET_OS_SIMULATOR
    p.use_gpu = false;
#endif
    return whisper_init_from_file_with_params(path,p);
}
int sk_speech_decode(void *context,const float *audio,int count,const char *language,char *out,int capacity,int retry) {
    struct whisper_full_params p = whisper_full_default_params(retry ? WHISPER_SAMPLING_BEAM_SEARCH : WHISPER_SAMPLING_GREEDY);
    p.beam_search.beam_size=3;
    p.n_threads=4;
    p.no_context=true;
    p.no_timestamps=true;
    p.single_segment=true;
    p.translate=false;
    p.print_progress=p.print_realtime=p.print_timestamps=p.print_special=false;
    p.temperature_inc=0;
    p.greedy.best_of=1;
    p.language=language;
    if (retry && strcmp(language,"en")==0) p.initial_prompt="Saved places, landmarks, parking and directions.";
    if (retry == 2) p.initial_prompt="यात्रा के दौरान गाड़ी और रास्ते की जानकारी।";
    if (!retry && strcmp(language,"hi")==0) p.initial_prompt="नमस्कार, आप कैसे हैं? मैं ठीक हूँ। आज का दिन अच्छा है।";
    if (retry == 3) p.initial_prompt="Hey Sidekick, are you there?";
    if(whisper_full(context,p,audio,count)!=0 || whisper_full_n_segments(context)<1)return -1;
    const char *text=whisper_full_get_segment_text(context,0);
    if(!text || strlen(text)>=capacity)return -1;
    strlcpy(out,text,capacity);
    return 0;
}

// Compare the supported speech families. Code switching is refined on the transcript.
int sk_speech_language(void *context,const float *audio,int count) {
    if (whisper_pcm_to_mel(context,audio,count,4) != 0) return -1;
    float probs[256] = {0};
    if (whisper_lang_max_id() >= 256 || whisper_lang_auto_detect(context,0,4,probs)<0) return -1;
    float hindi = probs[whisper_lang_id("hi")] + probs[whisper_lang_id("ur")];
    return hindi > probs[whisper_lang_id("en")] ? 1 : 0;
}

void *sk_vad_init(const char *path) {
    struct whisper_vad_context_params p = whisper_vad_default_context_params();
    p.use_gpu = false;
    p.n_threads = 1;
    return whisper_vad_init_from_file_with_params(path, p);
}
float sk_vad_frame(void *ctx, const float *samples) {
    if (!whisper_vad_detect_speech_no_reset(ctx, samples, 512) || whisper_vad_n_probs(ctx) != 1) return -1;
    return whisper_vad_probs(ctx)[0];
}
void sk_vad_free(void *ctx) { whisper_vad_free(ctx); }
