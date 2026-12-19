"""Render to files only. No playback, microphone access or user audio."""
from pathlib import Path
import subprocess,sys
out=Path(__file__).resolve().parents[1]/'build'/'WakeAudio'
out.mkdir(exist_ok=True,parents=True)
voices=['Aman','Samantha','Daniel','Karen','Moira','Tessa','Rishi','Flo','Fred','Eddy','Sandy','Shelley','Reed','Grandma','Tara','Rocko','Kathy','Grandpa']
controls=['Hey Simon','Hey Siri','a sidekick','Who is like it','Peace out kids','Hey psychic','Hey cyclist','Hey Sandeep','Please sit here','Hello there','I feel unsafe','What time is it','Please call home','Tell me about the sidekick','Hey sky','Hey Sydney','Hey side door','The cyclist passed me']
for i,v in enumerate(voices):
    for prefix,text in [('', 'Hey Sidekick.'),('reject',controls[i])]:
        p=out/(prefix+str(i)+'.wav')
        if not p.exists():
            subprocess.run(['say','-v',v,'-r',str(147+11*(i%5)),'-o',str(p),'--file-format=WAVE','--data-format=LEI16@16000',text],check=True)
if len(sys.argv)==2:
    subprocess.run(['xcrun','devicectl','device','copy','to','--device',sys.argv[1],'--domain-type','appDataContainer','--domain-identifier','in.sidekick.voicehack','--source',str(out),'--destination','Documents/WakeLab'],check=True)
