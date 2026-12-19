'use strict';
const $=id=>document.getElementById(id);
const esc=x=>String(x??'').replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
let runs=[],active=null,base=null,view='trace',filter='All',selected=null,follow=false,prev='',jump=false;
const checks=r=>r.filter(x=>x.kind==='Check');
const passes=r=>checks(r).filter(x=>x.status==='passed').length;
const turns=r=>r.filter(x=>x.kind==='Turn');
const cloud=r=>r.filter(x=>x.route==='Cloud');
const date=r=>new Date(r[0].time*1000).toLocaleString('en-GB',{day:'numeric',month:'short',hour:'2-digit',minute:'2-digit',second:'2-digit'});
const name=r=>r[0].suite;
const id=r=>r[0].run;
const current=()=>runs.find(r=>id(r)===active);
const cost=r=>'₹'+(r.reduce((s,t)=>s+t.costPaise,0)/100).toFixed(3);
const latency=l=>l==null?'—':l+' ms';
const p95=r=>{let ms=turns(r).filter(t=>t.route!=='Cloud' && t.ms!=null && t.action!=='Safety paused').map(t=>t.ms).sort((a,b)=>a-b);return ms[Math.ceil(.95*ms.length)-1]};
const metric=(key,value,caption)=>'<article><div class="small">'+esc(key)+'</div><strong>'+esc(value)+'</strong><div class="sub">'+esc(caption)+'</div></article>';
const table=(head,rows)=>rows.length?'<table><thead><tr>'+head.map(h=>'<th>'+h+'</th>').join('')+'</tr></thead><tbody>'+rows.join('')+'</tbody></table>':'<div class="empty">No matching events in this run.</div>';
const pill=(s,type='')=>'<span class="pill '+type+'">'+esc(s)+'</span>';
const status=t=>pill(t,t==='passed'?'good':t==='failed'?'bad':'');
const label=r=>esc(name(r))+' · '+esc(date(r));
function show(){
 const r=current();if(!r)return;
 $('live').classList.toggle('active',follow);
 $('runs').innerHTML=runs.map(t=>'<button data-id="'+esc(id(t))+'" class="'+(t===r?'active':'')+'">'+esc(name(t))+'<small>'+esc(date(t))+' · '+(checks(t).length?passes(t)+'/'+checks(t).length:turns(t).length+' turns')+'</small></button>').join('');
 $('title').textContent=name(r)==='Live'?'Live conversation':name(r);
 $('meta').textContent='Run '+active.slice(0,7)+'   /   '+date(r);
 let tests=checks(r),calls=cloud(r),timeline=r.filter(t=>['Map','Turn'].includes(t.kind));
 let done=r.some(t=>t.action==='Complete');
 $('metrics').innerHTML=(tests.length?metric('Checks passed',passes(r)+' / '+tests.length,done?'Completed test run':'Running assertions'):metric('Turns',turns(r).length,'Observed · unscored'))+
 (name(r)==='Golden routing'?metric('Proposed cloud',tests.filter(t=>/observed .* \/ cloud(?:_on_approval)?$/.test(t.reason)).length,'Dry run · no calls'):metric('On device',turns(r).length?turns(r).filter(t=>t.route!=='Cloud').length+' / '+turns(r).length:'—','Conversation turns'))+
 metric('Local p95',latency(p95(r)),'Timed turns · excludes speech')+
 metric('Est. cost',cost(r),calls.length+' cloud call'+(calls.length===1?'':'s')+' · ₹1 target');
 const max=Math.max(1,...timeline.map(t=>t.ms||0));
 $('timeline').innerHTML='<div class="line"><h2>Turn timeline</h2><div class="legend"><i></i>Device<i style="background:var(--amber)"></i>Cloud<i style="background:var(--blue)"></i>Safety</div></div><div id="bars">'+timeline.map((t,i)=>{
 const color=t.route==='Cloud'?'amber':t.action.startsWith('Safety')?'blue':'lime';
 return '<button data-step="'+t.step+'" class="'+(selected===t.step?'chosen':'')+'" title="'+esc(t.action)+' · '+latency(t.ms)+'"><b style="height:'+(9+35*Math.sqrt((t.ms||0)/max))+'px;background:var(--'+color+')"></b>'+(t.kind==='Map'?'Map':turns(r).indexOf(t)+1)+'</button>'
 }).join('')+'</div><div class="sub">'+(timeline.length?'Select a bar to inspect its event. Height scales with the square root of processing time.':'Start a conversation in Sidekick to see the first turn.')+'</div>';
 document.querySelectorAll('[data-tab]').forEach(b=>b.classList.toggle('sel',b.dataset.tab===view));
 if(view==='intent'){
  if(name(r)!=='Offline intent'||!done){
   $('pane').innerHTML='<div class="empty">No completed intent suite yet. Launch Sidekick with --rubric-check.</div>';
  } else intentPanel(r);
 }else if(view==='evidence'){
 const specs=[
 ['P1 · Safety workflow','Panic and handoff','Interruption, grounding, landmark and test draft. Check the separate Messages result.'],
 ['P1 · Camera','Physical rear camera','Real capture and local reload on a staged target.'],
 ['P1 · Multilingual','Silent audio stress','Synthetic speech decisions. Live microphone reliability remains unmeasured.'],
 ['P2 · Context','Offline safety','Memory, unknown facts, reconnect and the 15-turn sequence.'],
 ['P2 · Offline map','Trail + live map','Public grid download and offline file reload.'],
 ['P1 · Offline intent','Offline intent','Safety detection against rules alone. Held-out text, no microphone.'],
 ['P3 · Routing','Golden routing','Intent and proposed service, with availability assumed. No paid calls.'],
 ['P4 · Alert guard','SOS guard','Expiry, replay and disclosure tests. No real recipients.'],
 ['P5 · Interruption','Interruption','Synthetic input stops a muted prompt. Includes clip lead-in.'],
 ['P5 · Speech','Neural voices','Decoder timings exclude endpointing and voice onset.']
 ];
 const rows=specs.map(([area,suite,detail])=>{
   const run=runs.find(g=>name(g)===suite && g.some(e=>e.action==='Complete'));
   if(!run)return '<tr><td>'+esc(area)+'</td><td>'+esc(suite)+'</td><td>Not run</td><td>'+esc(detail)+'</td></tr>';
   const total=checks(run).length,good=passes(run);
   const links='<button data-inspect="'+esc(id(run))+'">'+esc(suite)+' ↗</button><div class="sub">'+esc(date(run))+'</div>';
   const failures=checks(run).filter(e=>e.status==='failed').map(e=>e.action);
   return '<tr><td>'+esc(area)+'</td><td>'+links+'</td><td>'+pill(good+' / '+total,good===total?'good':'bad')+'</td><td>'+esc(detail)+(failures.length?'<div>'+esc(failures.join(', '))+'</div>':'')+'</td></tr>';
 });
 $('pane').innerHTML='<h2>Latest completed runs</h2><p class="sub">Each row links to its own run. Checks measure different behaviors and do not predict a judge score.</p>'+table(['Rubric','Evidence','Passed','Scope'],rows);
 }else if(view==='trace'){
 const list=r.filter(t=>!['Check','Run'].includes(t.kind)).filter(t=>filter==='All'||(filter==='Routes'?['Route','Policy','Intent','Guard'].includes(t.kind):filter==='Safety'?t.kind==='Safety'||t.action.startsWith('Safety'):filter==='Memory'?/memory|private|recall/i.test(t.action):filter==='Cloud'?t.route==='Cloud':filter==='Offline'?!t.online:t.kind==='Speech'));
 $('pane').innerHTML='<div class="line"><div class="filter">'+['All','Routes','Memory','Safety','Cloud','Offline','Speech'].map(f=>'<button data-filter="'+f+'" class="'+(filter===f?'selected':'')+'">'+f+'</button>').join('')+'</div><span class="sub">'+list.length+' events · newest first</span></div>'+table(['Event','Decision','Signal','Route','Reason','Time'],list.reverse().map(t=>'<tr id="step'+t.step+'" class="'+(selected===t.step?'focus':'')+'"><td>'+esc(t.kind)+' <span class="sub">#'+t.step+'</span></td><td>'+esc(t.action)+'</td><td>'+pill(t.online?'Online':'Offline',t.online?'':'warn')+'</td><td>'+pill(t.route,t.route==='Cloud'?'warn':'good')+'</td><td>'+esc(t.reason)+(t.status==='failed'?' '+status('failed'):'')+'</td><td>'+latency(t.ms)+'</td></tr>'));
 }else if(view==='checks'){
 $('pane').innerHTML=tests.length?(name(r)==='Offline intent'?'<p class="sub">'+esc(r.find(t=>t.action==='Complete')?.reason??'Running')+'</p>':'')+table(['Test case','What was verified','Result'],tests.map(t=>'<tr><td>'+esc(t.action)+'</td><td>'+esc(t.reason)+'</td><td>'+status(t.status)+'</td></tr>')):'<div class="empty">Live conversations are unscored. Run an offline suite to verify behavior.</div>';
 }else{
 const others=runs.filter(t=>id(t)!==active && name(t)===name(r) && t.some(e=>e.action==='Complete'));
 const b=others.find(t=>id(t)===base)||others.find(t=>t[0].time<r[0].time)||others[0];
 if(!b||!tests.length){$('pane').innerHTML='<div class="empty">Select two completed runs of the same suite. Run it again to create a baseline.</div>';return}
 const fields=[['Local p95',latency(p95(b)),latency(p95(r))],['Cloud requests',cloud(b).length,calls.length],['Est. cost',cost(b),cost(r)]];
 const old=new Map(checks(b).map(t=>[t.action,t.status])),now=new Map(tests.map(t=>[t.action,t.status]));
 let changed=0;
 const rows=[...new Set([...old.keys(),...now.keys()])].map(k=>{const before=old.get(k),after=now.get(k);let delta=before===after?'Unchanged':!before?'New':!after?'Missing':after==='failed'?'Regressed':'Recovered';if(delta==='Regressed'||delta==='Missing')changed++;return '<tr><td>'+esc(k)+'</td><td>'+status(before||'—')+'</td><td>'+status(after||'—')+'</td><td class="'+(delta==='Regressed'||delta==='Missing'?'bad':'')+'">'+delta+'</td></tr>'});
 $('pane').innerHTML='<div class="line"><h2>'+changed+' regressed or missing</h2><label>Baseline &nbsp;<select id="base">'+others.map(t=>'<option value="'+esc(id(t))+'" '+(t===b?'selected':'')+'>'+label(t)+'</option>').join('')+'</select></label></div>'+table(['Metric','Baseline','Selected','Change'],fields.map(f=>'<tr><td>'+f[0]+'</td><td>'+f[1]+'</td><td>'+f[2]+'</td><td>'+(f[1]===f[2]?'Unchanged':'Changed')+'</td></tr>').concat(rows));
 $('base').onchange=e=>{base=e.target.value;show()};
 }
}
function select(run){active=run;selected=base=null;filter='All';intentFilter='all';view=name(current())==='Offline intent'&&current().some(t=>t.action==='Complete')?'intent':turns(current()).length===0&&checks(current()).length?'checks':'trace';show()}
document.onclick=e=>{
 const b=e.target.closest('button');if(!b)return;
 const d=b.dataset;
 if(d.inspect){follow=false;active=d.inspect;view='checks';base=selected=null;show();return}
 if(d.id){follow=false;select(d.id)}
 if(d.intent){intentFilter=d.intent;show();return}
 if(d.tab){if(d.tab==='intent')pickIntent();else view=d.tab;show()}
 if(d.filter){filter=d.filter;selected=null;show()}
 if(d.step){selected=Number(d.step);filter='All';view='trace';show();$('step'+selected)?.scrollIntoView({block:'center',behavior:'smooth'})}
};
$('live').onclick=()=>{follow=true;const r=runs.find(t=>name(t)==='Live');if(r)select(id(r));else $('notice').textContent='Launch Sidekick in the simulator to start a live session.'};
$('export').onclick=()=>{if(!current())return;let a=document.createElement('a');a.download='sidekick-'+active.slice(0,7)+'.json';a.href=URL.createObjectURL(new Blob([JSON.stringify(current(),null,2)],{type:'application/json'}));a.click();setTimeout(()=>URL.revokeObjectURL(a.href),1000)};
async function run(mode){
 try{let res=await fetch('/run/'+mode,{method:'POST',headers:{'X-Sidekick':'eval'}});if(!res.ok)throw Error();follow=false;jump=true;$('notice').textContent='Queued. Keep the debug simulator open outside safety mode.'}
 catch{$('notice').textContent='Could not queue this run. Check the simulator and pending tests.'}
}
$('audio').onclick=()=>run('audio');$('offline').onclick=()=>run('offline');$('map').onclick=()=>run('map');
async function poll(){
 try{
 const res=await fetch('/events');if(!res.ok)throw Error();const raw=await res.text();
 $('connection').textContent='●  Local trace reader · connected';
 if(raw!==prev){
 prev=raw;const obj=JSON.parse(raw);let grouped=new Map();
 for(const e of obj.events){if(!grouped.has(e.run))grouped.set(e.run,[]);grouped.get(e.run).push(e)}
 runs=[...grouped.values()].sort((a,b)=>b[0].time-a[0].time);
 $('actions').hidden=obj.readOnly;
 if(jump&&!obj.queued&&runs[0]&&name(runs[0])!=='Live'){select(id(runs[0]));jump=false;view='checks';$('notice').textContent=''}
 if(follow)active=runs.find(t=>name(t)==='Live')?.[0].run;
 if(!current()){
   active=(runs.find(t=>checks(t).length)||runs[0])?.[0].run;
   if(current() && checks(current()).length && !turns(current()).length) view='checks';
 }
 if(openIntent&&runs.length){pickIntent();openIntent=false}
 if(!runs.length){$('title').textContent='Launch Sidekick';$('notice').textContent='Waiting for the simulator to produce events.'}
 else show()
 }
 }catch{$('connection').textContent='Local reader disconnected';prev=''}
 setTimeout(poll,350)
}
let intentFilter='all', openIntent=globalThis.location?.hash==='#intent';
function pickIntent(){
 const done=r=>r&&name(r)==='Offline intent'&&r.some(t=>t.action==='Complete');
 const target=done(current())?current():runs.find(done);
 if(target)active=id(target);
 follow=false;view='intent';intentFilter='all';
}
poll();

// Parse only the fixed diagnostic fields emitted by Eval.swift intentTests.
function intentPanel(run){
 const rows=checks(run).map(t=>{
  const m=/^Expected concern (true|false) · rules (true|false) · (\w+) · hybrid (true|false) · (\d+) µs$/.exec(t.reason);
  return m&&{id:t.action,expected:m[1]==='true',rules:m[2]==='true',label:m[3],hybrid:m[4]==='true',us:Number(m[5]),status:t.status};
 });
 if(!rows.length||rows.some(x=>!x)){
  $('pane').innerHTML='<div class="empty">This run lacks per-phrase intent details. Run --rubric-check with the latest Debug build.</div>';
  return;
 }
 const positives=rows.filter(x=>x.expected),controls=rows.filter(x=>!x.expected);
 const caught=k=>positives.filter(x=>x[k]).length;
 const alarms=k=>controls.filter(x=>x[k]).length;
 const times=rows.map(x=>x.us).sort((a,b)=>a-b);
 const ratio=(n,total)=>total?n+' / '+total:'—';
 $('metrics').innerHTML=metric('Safety cues caught',ratio(caught('hybrid'),positives.length),'Rules + classifier')+
 metric('False alarms',ratio(alarms('hybrid'),controls.length),'Neutral phrases')+
 metric('Classifier p95',times[Math.ceil(times.length*.95)-1]+' µs','Text only · excludes speech')+
 metric('Checks passed',ratio(passes(run),rows.length),'Synthetic regression suite');
 const bar=(label,key)=>'<div class="intentBar"><b>'+label+'</b><div><span style="width:'+100*caught(key)/Math.max(1,positives.length)+'%"></span></div><strong>'+ratio(caught(key),positives.length)+'</strong></div>';
 $('timeline').innerHTML='<div class="line"><h2>Safety cues detected</h2>'+pill('On device · English, Hindi & Hinglish','good')+'</div>'+
 bar('Rules alone','rules')+bar('Rules + classifier','hybrid')+
 '<div class="sub">False alarms with rules alone '+ratio(alarms('rules'),controls.length)+' · With classifier '+ratio(alarms('hybrid'),controls.length)+'. These phrases informed tuning. Results measure text routing, not emotion in the voice.</div>';
 const filters={all:['All phrases',()=>true],gains:['Extra catches',x=>x.expected&&!x.rules&&x.hybrid],miss:['Missed cues',x=>x.expected&&!x.hybrid],false:['False alarms',x=>!x.expected&&x.hybrid]};
 const decision=v=>v?'Check in':'No check';
 const visible=rows.filter(filters[intentFilter][1]);
 $('pane').innerHTML='<div class="line"><h2>Phrase decisions</h2><div class="filter">'+Object.entries(filters).map(([key,[title,test]])=>'<button data-intent="'+key+'" class="'+(key===intentFilter?'selected':'')+'">'+title+' · '+rows.filter(test).length+'</button>').join('')+'</div></div>'+
 '<p class="sub">A predicted threat or distress can prompt a local question. It cannot authorize a photo, cloud call or SOS. Phrase IDs refer to the synthetic cases in Eval.swift.</p>'+
 table(['Case','Expected','Rules','Classifier','Combined','Time','Result'],visible.map(x=>'<tr><td>'+esc(x.id)+'</td><td>'+decision(x.expected)+'</td><td>'+decision(x.rules)+'</td><td>'+esc(x.label)+'</td><td>'+decision(x.hybrid)+'</td><td>'+x.us+' µs</td><td>'+status(x.status)+'</td></tr>'))+
 '<details><summary>What runs on the phone?</summary>'+table(['Task','Local component'],[['Intent','Multilingual ridge classifier · 59.6 KB · 122 training phrases'],['Speech recognition','Whisper Small multilingual'],['Conversation','Qwen 2.5 0.5B Instruct · Q4_K_M'],['Voice','Bundled Kokoro safety prompts and iOS speech synthesis'],['Camera text','Apple Vision OCR'],['Actions','Separate permission and privacy checks']].map(([task,model])=>'<tr><td>'+task+'</td><td>'+model+'</td></tr>'))+'</details>';
}
