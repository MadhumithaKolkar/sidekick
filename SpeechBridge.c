#include "SpeechBridge.h"
#include <TargetConditionals.h>
#include <whisper/whisper.h>
#include <string.h>
// Normalized autocorrelation on a 32 ms frame at 16 kHz. A coherent
// fundamental (73–400 Hz) is evidence against treating immediate speech
// as stationary room noise. This never triggers a command or replaces VAD.
int sk_periodic_voice(const float *s) {
    double energy[513] = {0};
    for (int i=0;i<512;i++) energy[i+1]=energy[i]+s[i]*s[i];
    if (energy[512] < 0.0012) return 0;
    for (int lag=40;lag<=220;lag++) {
        double dot=0;
        for (int i=lag;i<512;i++) dot+=s[i]*s[i-lag];
        if (dot>0 && dot*dot>0.94*0.94*energy[512-lag]*(energy[512]-energy[lag])) return 1;
    }
    return 0;
}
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

// One CPU spotter per OfflineSpeech actor. Each VAD utterance gets a new
// stream so a keyword cannot span two unrelated turns.
#include <SherpaOnnxC/sherpa-onnx/c-api/c-api.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
const void *sk_keyword_init(const char *folder) {
    char paths[5][4096];
    const char *files[]={"encoder.onnx","decoder.onnx","joiner.onnx","tokens.txt","keywords.txt"};
    for (int i=0;i<5;i++) {
        if (snprintf(paths[i],sizeof paths[i],"%s/%s",folder,files[i]) >= sizeof paths[i]) return NULL;
        FILE *fp=fopen(paths[i],"r");
        if (!fp) return NULL;
        fclose(fp);
    }
    SherpaOnnxKeywordSpotterConfig config={0};
    config.feat_config.sample_rate=16000;
    config.feat_config.feature_dim=80;
    config.model_config.transducer.encoder=paths[0];
    config.model_config.transducer.decoder=paths[1];
    config.model_config.transducer.joiner=paths[2];
    config.model_config.tokens=paths[3];
    config.model_config.provider="cpu";
    config.model_config.num_threads=1;
    config.keywords_file=paths[4];
    config.max_active_paths=4;
    config.keywords_score=4;
    config.keywords_threshold=0.05f;
    config.num_trailing_blanks=1;
    return SherpaOnnxCreateKeywordSpotter(&config);
}
float sk_keyword_end(const void *model,const float *samples,int count) {
    if (!model || !samples || count<3200) return -1;
    // Stay near the beginning of a turn. Padding supplies encoder context
    // without making the speaker wait for additional room silence.
    const int lead=8000;
    if(count>40000) count=40000;
    float peak=0;
    for(int i=0;i<count;i++) peak=fmaxf(peak,fabsf(samples[i]));
    if(peak<0.003f) return -1;
    int length=lead+count+16000;
    float *audio=calloc(length,sizeof(float));
    if(!audio) return -1;
    for(int i=0;i<count;i++) audio[lead+i]=samples[i]*(0.92f/peak);
    const SherpaOnnxOnlineStream *s=SherpaOnnxCreateKeywordStream(model);
    if(!s){free(audio);return -1;}
    SherpaOnnxOnlineStreamAcceptWaveform(s,16000,audio,length);
    free(audio);
    float end=-1;
    while(SherpaOnnxIsKeywordStreamReady(model,s)){
        SherpaOnnxDecodeKeywordStream(model,s);
        const SherpaOnnxKeywordResult *r=SherpaOnnxGetKeywordResult(model,s);
        if(!r) break;
        if(r->keyword && r->keyword[0] && r->count>0 && r->timestamps && r->timestamps[0]<1.25f)
            end=fmaxf(0,r->timestamps[r->count-1]-lead/16000.f);
        SherpaOnnxDestroyKeywordResult(r);
        if(end>=0) break;
    }
    SherpaOnnxDestroyOnlineStream(s);
    return end;
}

#include <Accelerate/Accelerate.h>
// Overlap-add spectral subtraction for the keyword detector only. Estimate
// the room spectrum from pre-speech audio, never from an external recording.
int sk_reduce_babble(const float *audio,int count,const float *ambient,int length,float *out) {
    enum { N=512, hop=256 };
    if(length<N || count<N) return 0;
    vDSP_DFT_Setup forward=vDSP_DFT_zop_CreateSetup(NULL,N,vDSP_DFT_FORWARD);
    vDSP_DFT_Setup inverse=vDSP_DFT_zop_CreateSetup(NULL,N,vDSP_DFT_INVERSE);
    if(!forward || !inverse) {
        if(forward) vDSP_DFT_DestroySetup(forward);
        if(inverse) vDSP_DFT_DestroySetup(inverse);
        return 0;
    }
    float w[N],x[N],zero[N]={0},real[N],imag[N],noise[N]={0},unused[N];
    for(int j=0;j<N;j++) w[j]=sinf(M_PI*j/(N-1));
    int frames=0;
    for(int offset=0;offset+N<=length;offset+=hop){
        for(int j=0;j<N;j++) x[j]=ambient[offset+j]*w[j];
        vDSP_DFT_Execute(forward,x,zero,real,imag);
        for(int j=0;j<N;j++) noise[j]+=real[j]*real[j]+imag[j]*imag[j];
        frames++;
    }
    memset(out,0,sizeof(float)*count);
    for(int offset=0;offset+N<=count;offset+=hop){
        for(int j=0;j<N;j++) x[j]=audio[offset+j]*w[j];
        vDSP_DFT_Execute(forward,x,zero,real,imag);
        for(int j=0;j<N;j++){
            float power=real[j]*real[j]+imag[j]*imag[j];
            float gain=fmaxf(.04f,1-3*noise[j]/(frames*(power+1e-9f)));
            real[j]*=gain;
            imag[j]*=gain;
        }
        vDSP_DFT_Execute(inverse,real,imag,x,unused);
        for(int j=0;j<N;j++) out[offset+j]+=w[j]*x[j]/N;
    }
    vDSP_DFT_DestroySetup(forward);
    vDSP_DFT_DestroySetup(inverse);
    return 1;
}
