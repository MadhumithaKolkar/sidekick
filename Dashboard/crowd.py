"""Repeatable local, file-only babble test. No recording or playback."""
from pathlib import Path
import subprocess,sys,wave
import numpy as np
root=Path(__file__).resolve().parents[1]/'build'
out=root/'Crowd'
src=root/'CrowdSource'
for d in [out,src]:d.mkdir(exist_ok=True,parents=True)
rate=16000
def render(v,t):
    import hashlib
    p=src/(hashlib.sha256((v+t).encode()).hexdigest()+'.wav')
    if not p.exists():
        subprocess.run(['say','-v',v,'-o',str(p),'--file-format=WAVE','--data-format=LEI16@16000',t],check=True)
    with wave.open(str(p)) as f:
        assert f.getnchannels()==1 and f.getframerate()==rate
        x=np.frombuffer(f.readframes(f.getnframes()),np.int16).astype(float)
    return x/np.sqrt(np.mean(x*x))
people=['Daniel','Karen','Moira','Rishi','Tessa','Aman','Tara','Eddy']
chatter=['Can you find us a table near the window? I will order some lunch.',
         'The next train is due in ten minutes. We might have time to get tea.',
         'Have you seen my blue umbrella? It was here on the chair earlier.',
         'There are three more people coming to the workshop this afternoon.',
         'I need the tickets for Saturday evening. Is there a queue over there?',
         'We can walk to the office or take the bus. Which do you prefer?',
         'The shop is on the left, just past the coffee stand and the bookstore.',
         'Please put the bags down by the door. I have the receipts here.']
voices=[render(*p) for p in zip(people,chatter)]
caller={'wake':'Hey Sidekick.', 'report':'I feel unsafe. Someone is following me.',
        'panic':"No, but I'm panicking.", 'place':"I'm at the metro station near gate number two.",
        'scene':'I can see a security guard and a ticket counter.', 'pause':'Pause conversation.'}
for case,level,seed,n in [('busy',12,79,8),('loud',6,108,6),('close',3,257,4)]:
    rng=np.random.default_rng(seed)
    for name,text in [('babble',''),*caller.items(),('again',caller['wake'])]:
        y=render('Samantha',text) if text else np.zeros(rate*2)
        start=int(rate*rng.uniform(.65,.98))
        target=np.pad(y,(start,rate*2))
        mix=np.zeros_like(target)
        for idx in rng.choice(len(voices),n,replace=False):
            x=voices[idx]
            mix+=x[(np.arange(len(mix))+rng.integers(len(x)))%len(x)]
        mix*=10**(-level/20)/np.sqrt(np.mean(mix[start:start+len(y)]**2))
        combined=(target+mix)
        with wave.open(str(out/(case+'-'+name+'.wav')),'wb') as f:
            f.setparams((1,2,rate,0,'NONE',''))
            f.writeframes((combined*26000/np.max(abs(combined))).astype('<i2').tobytes())
if len(sys.argv)==2:
    subprocess.run(['xcrun','devicectl','device','copy','to','--device',sys.argv[1],'--domain-type','appDataContainer','--domain-identifier','in.sidekick.voicehack','--source',str(out),'--destination','Documents/Crowd'],check=True)
