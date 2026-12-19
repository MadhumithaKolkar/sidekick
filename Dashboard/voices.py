"""Render fixed offline prompts and synthetic callers on the development Mac."""
import json, os, subprocess
from pathlib import Path
import numpy as np
import soundfile as sf
import onnxruntime as ort
from kokoro_onnx import Kokoro
root = Path(__file__).resolve().parents[1]
build = root / 'build' / 'tts'
prompts = root / 'Prompts'
calls = root / 'build' / 'Conversation'
calls.mkdir(exist_ok=True)
lines = {
 'danger': ["I'm right here with you. Are you in immediate danger?", "मैं आपके साथ हूँ। क्या अभी आपको खतरा है?", "मैं साथ हूँ। अभी कोई खतरा है?"],
'follow': ["I'm with you. Move toward other people if you can. Are you in immediate danger?", "मैं आपके साथ हूँ। हो सके तो लोगों के पास जाएँ। क्या अभी खतरा है?", "मैं साथ हूँ। हो सके तो किसी बिज़ी जगह पर जाओ। अभी खतरा है?"],
'location': ["We'll take this one step at a time. What landmark can you see?", "एक एक कदम चलेंगे। आस पास कौन सी जगह दिख रही है?", "एक स्टेप एक टाइम पर। पास कोई लैंडमार्क दिख रहा है?"],
'ground': ["I'm here. If it feels comfortable, breathe out gently. What's around you?", "मैं यहीं हूँ। आराम से धीरे साँस छोड़ें। पास क्या दिख रहा है?", "मैं यहीं हूँ। आराम से साँस छोड़ो। पास में क्या दिख रहा है?"],
'panic': ["That sounds frightening. I'm here. Let your breath out gently. Are you in immediate danger?", "घबराना स्वाभाविक है। मैं साथ हूँ। धीरे से साँस छोड़ें। क्या अभी खतरा है?", "घबराना ठीक है। मैं साथ हूँ। आराम से साँस छोड़ो। अभी कोई खतरा है?"],
'panicLocation': ["I'm with you. Take a gentle breath. Can you tell me where you are?", "मैं आपके साथ हूँ। धीरे से साँस लें। अभी आप कहाँ हैं?", "मैं साथ हूँ। आराम से साँस लो। अभी कहाँ हो?"],
'threat': ["You can use just a few words. Who or what is making you feel unsafe?", "बस दो शब्द भी काफ़ी हैं। किससे खतरा लग रहा है?", "बस थोड़ा सा बताओ। किससे डर लग रहा है?"],
'scene': ["I have your landmark. Can you see a guard or an open shop?", "जगह नोट कर ली है। क्या कोई गार्ड या खुली दुकान दिख रही है?", "लोकेशन नोट कर ली। पास कोई गार्ड या खुली शॉप दिख रही है?"],
'nearby': ["Stay aware of your surroundings. Can you see someone who could help?", "आस पास ध्यान रखें। क्या कोई मदद करने वाला दिख रहा है?", "आस पास ध्यान रखो। कोई हेल्प करने वाला दिख रहा है?"],
'feeling': ["I'm listening. How are you feeling right now?", "मैं सुन रही हूँ। अभी कैसा लग रहा है?", "मैं सुन रही हूँ। अभी कैसा लग रहा है?"],
'review': ["I'm still here. Has anything changed around you?", "मैं साथ हूँ। आस पास कुछ बदला है?", "मैं यहीं हूँ। कुछ चेंज हुआ?"],
'urgent': ["If you can, call one one two now. You can stop answering me.", "हो सके तो अभी एक एक दो पर कॉल करें। पहले मदद लें।", "हो सके तो अभी एक एक दो पर कॉल करो। पहले हेल्प लो।"],
'ready': ["I've prepared your alert. It hasn't been sent yet. Stay near other people if you can.", "संदेश तैयार है। अभी भेजा नहीं है। हो सके तो लोगों के पास रहें।", "अलर्ट रेडी है। अभी भेजा नहीं है। लोगों के पास रहो।"],
'guard': ["If it's safe, go to the guard. Tell them you're being followed. I've prepared your alert.", "अगर सुरक्षित हो तो गार्ड के पास जाएँ। उन्हें बताएं कि कोई पीछा कर रहा है। संदेश तैयार है।", "सेफ लगे तो गार्ड को बताओ कि कोई फॉलो कर रहा है। अलर्ट रेडी है।"],
'sent': ["I've sent the alert to your emergency contact. I'm still here. Can you stay with someone nearby?", "आपके आपात संपर्क को संदेश भेज दिया है। मैं साथ हूँ। क्या पास किसी के साथ रह सकती हैं?", "आपके इमरजेंसी कॉन्टैक्ट को मैसेज भेज दिया है। मैं साथ हूँ। पास कोई है?"],
'waiting': ["I'm here with you. We haven't heard back yet. Can you see someone who can help?", "मैं यहीं हूँ। अभी जवाब नहीं आया है। क्या कोई मदद कर सकता है?", "मैं यहीं हूँ। अभी रिप्लाई नहीं आया। पास कोई हेल्प कर सकता है?"],
'failed': ["The alert didn't go through. If you're in danger in India, try calling one one two.", "संदेश नहीं गया। भारत में खतरा हो तो एक एक दो पर कॉल करें।", "मैसेज नहीं गया। इंडिया में खतरा हो तो एक एक दो पर कॉल करो।"],
'saved': ["Got it.", "याद रख लिया।", "याद रख लिया।"],
}
people = {
'start':("I feel unsafe. Someone is following me.",'en-us'),
'where':("I'm at the metro station near gate number two.",'en-us'),
'hindi':("मुझे डर लग रहा है। कोई मेरा पीछा कर रहा है।",'hi'),
'mixed':("मुझे अनसेफ लग रहा है। कोई मुझे फॉलो कर रहा है।",'hi'),
'worry':("No, but I'm panicking.",'en-us'),
'scene':("I see a security guard.",'en-us'),
'memory':("Remember that my friend Priya works at Razor Pay.",'en-us'),
'recall':("Who is Priya?",'en-us'),
}
opt=ort.SessionOptions()
opt.intra_op_num_threads=4
session=ort.InferenceSession(str(build/'kokoro-v1.0.onnx'),sess_options=opt,providers=['CPUExecutionProvider'])
engine=Kokoro.from_session(session,str(build/'voices-v1.0.bin'))
def render(text,lang,path,caller=False):
    if lang=='hi':
        voice='hm_omega' if caller else 'hf_alpha'
    else:
        voice='am_michael' if caller else 'af_heart'
    audio, rate=engine.create(text,voice=voice,lang=lang,speed=1.04 if caller else 1.12)
    if not np.isfinite(audio).all() or len(audio)<rate*.28: raise ValueError(text)
    audio=audio*min(2.0,0.88/max(1e-3,float(np.max(abs(audio)))))
    temp=build/'utterance.wav'
    sf.write(str(temp),audio,rate)
    args=['-f','WAVE','-d','LEI16@16000'] if caller else ['-f','m4af','-d','aac','-b','64000']
    path.unlink(missing_ok=True)
    subprocess.run(['afconvert',*args,str(temp),str(path)], check=True)
    print(path.name,round(len(audio)/rate,2),flush=True)
for key,values in ([] if os.getenv("CALLERS_ONLY") else lines.items()):
    for i,value in enumerate(values):
        render(value,'en-us' if i==0 else 'hi',prompts/(key+str(i)+'.m4a'))
for key,(value,lang) in people.items():
    target = calls / ('new-'+key+'.wav')
    if not target.exists(): render(value,lang,target,True)
if not os.getenv('CALLERS_ONLY'): (prompts/'lines.json').write_text(json.dumps(lines,ensure_ascii=False,indent=2))
