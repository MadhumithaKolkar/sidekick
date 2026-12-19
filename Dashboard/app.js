'use strict';
const $=id=>document.getElementById(id);
const esc=x=>String(x??'').replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
let runs=[],active=null,base=null,view='evidence',filter='All',selected=null,follow=false,prev='',jump=false;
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
let mode='offline',preview=false,remembered=null;
const complete=r=>r.some(e=>e.kind==='Run'&&e.action==='Complete');
const liveRun=r=>name(r)==='Live';
let archive=false;
const freshLive=r=>liveRun(r)&&r.some(t=>t.kind==='Sentence');
const historyForMode=()=>{
 const seen=new Set();
 return runs.filter(r=>{
  if(mode==='live')return freshLive(r);
  if(liveRun(r)||!complete(r)||(!archive&&seen.has(name(r))))return false;
  seen.add(name(r));return true
 })
};
function switchMode(next){
 if(mode==='offline'&&current()&&!liveRun(current()))remembered=active;
 mode=next;follow=mode==='live';preview=false;jump=false;
 const list=historyForMode();
 const target=follow?(list.find(r=>turns(r).length)||list[0]):(list.find(r=>id(r)===remembered)||list[0]);
 if(target)select(id(target));else{active=null;show()}
 if(!follow){view='evidence';show()}
}
function qualityPanel(){
 const data=preview?Array.from({length:10},(_,i)=>({status:i>=8?'failed':'observed',route:i>=8?'Cloud':'Local',ms:i>=6?1800:300})):
  runs.filter(liveRun).flatMap(turns).sort((a,b)=>a.time-b.time);
 const end=data.length-data.length%5;
 const summary=items=>{
  const timed=items.filter(x=>x.route==='Local'&&x.ms>0);
  return {failed:items.filter(x=>x.status==='failed').length,cloud:cloud(items).length,slow:timed.filter(x=>x.ms>=1500).length,timed:timed.length}
 };
 const now=end>=5?summary(data.slice(end-5,end)):null,prior=end>=10?summary(data.slice(end-10,end-5)):null;
 const flags=[];
 if(now?.failed>=2)flags.push('Repeated failures. Replay the routing and safety suites.');
 if(now?.slow>=2)flags.push('Repeated slow turns. Check model warm-up and playback timing.');
 if(prior){
  if(now.failed-prior.failed>=2)flags.push('Failures increased by '+(now.failed-prior.failed)+' turns.');
  if(now.cloud-prior.cloud>=2)flags.push('Cloud use rose. Review which requests needed fresh data.');
  if(now.timed>=3&&prior.timed>=3&&now.slow/now.timed-prior.slow/prior.timed>=.4)flags.push('Slow local turns rose by at least 40 percentage points.');
 }
 const row=(title,w)=>'<tr><td>'+title+'</td><td>'+w.failed+' / 5</td><td>'+w.slow+' / '+w.timed+'</td><td>'+w.cloud+' / 5</td></tr>';
 $('title').textContent='Offline quality review';
 $('meta').textContent=preview?'SYNTHETIC DEMO · EXCLUDED FROM LIVE HISTORY':'LOCAL ANALYSIS · AVAILABLE LIVE TRACES';
 $('metrics').innerHTML=metric('Turns reviewed',data.length,preview?'Synthetic only':'Recorded live turns')+metric('Completed groups',end/5,'Five turns each')+metric('Signals',now?flags.length:'—','Review suggested')+metric('Team sharing','Off','No uploads');
 $('timeline').innerHTML='<div class="line"><h2>'+(preview?'Synthetic regression demo':'Local review of live turns')+'</h2><button data-preview="toggle">'+(preview?'Return to live data':'Show synthetic demo')+'</button></div>'+
 (now?table(['Window','Failed','Slow local','Cloud'],[...(prior?[row('Previous',prior)]:[]),row('Latest',now)]):'')+
 '<p class="sub">'+(preview?'Illustrative failures and latency. These results are never saved.':(data.length%5)+'/5 turns toward the next report. '+(prior?'Comparing the last two complete groups.':'Two groups are needed for comparison.'))+'</p>';
 $('pane').innerHTML='<h2>Review suggestions</h2>'+(flags.length?flags.map(x=>'<p class="qualityFlag">'+x+'</p>').join(''):'<p class="sub">'+(now?'No repeated issues flagged.':'Collect five live turns to start the review.')+'</p>')+
 '<p class="sub">Slow local turns take at least 1.5 seconds of processing. Repeated means twice in five turns. These signals cannot establish answer correctness. The desktop recomputes counts from available traces, which may differ from the phone.</p><p>Sidekick prepares aggregate reports on the phone every five live turns. Team sharing is off. Nothing is uploaded.</p>';
}

function show(){
 if(view==='metro'){
   const replay=runs.find(g=>name(g)==='Metro preview');
   if(replay){metroPanel(replay);return}
 }
 const r=current(),live=mode==='live';
 document.querySelectorAll('[data-mode]').forEach(b=>b.setAttribute('aria-pressed',String(b.dataset.mode===mode)));
 document.querySelectorAll('[data-tab]').forEach(b=>b.hidden=live&&!['trace','performance'].includes(b.dataset.tab));
 $('historyTitle').textContent=live?'LIVE SESSIONS':'COMPLETED RUNS';
 const source=['8765','8768'].includes(globalThis.location?.port)?'Simulator':globalThis.location?.port==='8767'?'iPhone traces':'Local traces';
 $('scope').textContent=source+(live?' · conversations':' · completed tests');
 $('export').hidden=['performance','quality','evidence'].includes(view)||!r;
 $('live').hidden=!live;
 $('live').classList.toggle('active',follow);
 $('runs').innerHTML=historyForMode().map(t=>'<button data-id="'+esc(id(t))+'" class="'+(t===r?'active':'')+'">'+esc(name(t))+'<small>'+esc(date(t))+' · '+(checks(t).length?passes(t)+'/'+checks(t).length:turns(t).length+' turns')+'</small></button>').join('');
 if(!live)$('runs').innerHTML+='<button data-history="toggle">'+(archive?'Latest per suite':'Show earlier runs')+'</button>';
 if(view==='performance'){
  document.querySelectorAll('[data-tab]').forEach(b=>b.classList.toggle('sel',b.dataset.tab===view));
  performancePanel(source);return
 }
 if(!r||view==='quality'){
  document.querySelectorAll('[data-tab]').forEach(b=>b.classList.toggle('sel',view===b.dataset.tab));
  if(view==='quality'&&!live){qualityPanel();return}
  $('title').textContent=live?'Waiting for live turns':'No completed evaluations';
  $('meta').textContent='LOCAL TRACES';$('metrics').innerHTML='';$('timeline').textContent=live?'Start a conversation in Sidekick.':'Run the offline suite to populate history.';$('pane').innerHTML='';return
 }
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
 if(view==='routing'){
  if(name(r)==='ML routing'&&done)routerPanel(r);
  else $('pane').innerHTML='<div class="empty">No ML comparison on this source. Run --rubric-check or <a href="http://127.0.0.1:8765/#routing">view the simulator comparison</a>.</div>';
 }else if(view==='intent'){
  if(name(r)!=='Offline intent'||!done){
   $('pane').innerHTML='<div class="empty">No completed intent suite yet. Launch Sidekick with --rubric-check.</div>';
  } else intentPanel(r);
 }else if(view==='evidence'){
 const specs=[
 ['P1 · Mixed requests','Mixed conversation','15 transcript inputs. Open question, private memory, safety, parking and alert status. Synthetic photo.'],
 ['P1 · Wake word','Wake word','Recorded fixtures include wake and rejection cases. Test a new speaker live.'],
 ['P1 · Overlapping voices','Crowd close','Synthetic background speech, interruptions and safety actions.'],
 ['P1 · Live voice','Hands-free voice','Synthetic audio through the on-device endpoint, transcription and safety flow. No hardware dispatch.'],
 ['P1 · Safety workflow','Panic and handoff','Interruption, grounding, landmark and test draft. Check the separate Messages result.'],
 ['P1 · Camera','Physical rear camera','Real capture and local reload on a staged target.'],
 ['P1 · Multilingual','Silent audio stress','Synthetic speech decisions. Live microphone reliability remains unmeasured.'],
 ['P2 · Context','Offline safety','Memory, unknown facts, reconnect and the 15-turn sequence.'],
 ['P2 · Offline map','Trail + live map','Public grid download and offline file reload.'],
 ['P1 · Offline intent','Offline intent','Safety detection against rules alone. Held-out text, no microphone.'],
 ['P3 · ML routing','ML routing','Paired regression suite. Simulated permissions and services.'],
 ['P3 · Routing','Golden routing','Intent and proposed service, with availability assumed. No paid calls.'],
 ['P4 · Alert guard','SOS guard','Expiry, replay and disclosure tests. No real recipients.'],
 ['P5 · Interruption','Interruption','Synthetic input stops a muted prompt. Includes clip lead-in.'],
 ['P5 · Speech','Neural voices','Decoder timings exclude endpointing and voice onset.']
 ];
 const latest=suite=>runs.find(g=>name(g)===suite&&complete(g));
 const mixed=latest('Mixed conversation'),delivery=latest('Delivery test'),safety=latest('Offline safety');
 const accepted=delivery?.some(t=>t.action==='Messages result'&&t.reason.startsWith('Messages accepted'));
 const evidence=specs.map(x=>latest(x[1])).filter(Boolean);
 const failed=evidence.flatMap(g=>checks(g).filter(c=>c.status==='failed').map(c=>[g,c]));
 const inspect=(g,caption)=>'<button data-inspect="'+esc(id(g))+'">'+esc(caption)+' ↗</button>';
 const score=g=>g&&checks(g).length?passes(g)+' / '+checks(g).length:'—';
 $('title').textContent='Judge view';
 $('meta').textContent=source+' · LATEST COMPLETED RUN PER SUITE';
 $('metrics').innerHTML=metric('Mixed requests',score(mixed),'Synthetic input checks')+
   metric('Offline safety',score(safety),'Memory and signal changes')+
   metric('Failed checks',failed.length,evidence.length+' of '+specs.length+' suites available')+
   metric('Messages',accepted?'Accepted':delivery?'Check result':'Unverified','Supervised test · delivery unknown');
 $('timeline').innerHTML='<h2>Five-minute walkthrough</h2><div class="judgeFlow">'+
   [['01','Switch tasks','Mixed conversation','Ask an original question. Save a sample PIN, then ask to remember where the car is parked.'],
    ['02','Lose signal','Offline safety','Recall a known fact and an unknown one. Restore signal and inspect the route.'],
    ['03','Block a bad action','SOS guard','Show a replay or expired alert blocked before a send.'],
    ['04','Inspect a failure','Wake word','Open a missed input, then compare the same check under Regression.']].map(([n,title,suite,hint])=>'<article><div class="small">'+n+' · '+title+'</div><p>'+hint+'</p>'+(latest(suite)?inspect(latest(suite),suite):'Awaiting run')+'</article>').join('')+'</div>';
 const blockers=failed.length?'<h2>Investigate first</h2>'+table(['Suite','Failed check','Verifier'],failed.map(([g,t])=>'<tr><td>'+inspect(g,name(g))+'</td><td>'+esc(t.action)+'</td><td>'+esc(t.reason)+'</td></tr>')):'';
 const rows=specs.map(([area,suite,detail])=>{
   const run=runs.find(g=>name(g)===suite && g.some(e=>e.action==='Complete'));
   if(!run)return '<tr><td>'+esc(area)+'</td><td>'+esc(suite)+'</td><td>Not run</td><td>'+esc(detail)+'</td></tr>';
   const total=checks(run).length,good=passes(run);
   const links='<button data-inspect="'+esc(id(run))+'">'+esc(suite)+' ↗</button><div class="sub">'+esc(date(run))+'</div>';
   const failures=checks(run).filter(e=>e.status==='failed').map(e=>e.action);
   return '<tr><td>'+esc(area)+'</td><td>'+links+'</td><td>'+(total?pill(good+' / '+total,good===total?'good':'bad'):pill('Unscored'))+'</td><td>'+esc(detail)+(failures.length?'<div>'+esc(failures.join(', '))+'</div>':'')+'</td></tr>';
 });
 $('pane').innerHTML=blockers+'<h2>Evidence limits</h2><p class="sub">Synthetic checks exclude real microphone reliability. Use Performance for stage latency and Live evals for actual routing. Verify the ₹1 goal on a separate 15-turn connected run. '+(delivery?inspect(delivery,'Messages trace'):'')+'</p><h2>Latest completed runs</h2><p class="sub">Each row links to its own run. Checks measure different behaviors and do not predict a judge score.</p>'+table(['Rubric','Evidence','Passed','Scope'],rows);
 }else if((live||name(r)==='Hands-free voice')&&view==='trace'&&r.some(t=>t.kind==='Sentence')){sentencePanel(r)
 }else if(view==='trace'){
 const list=r.filter(t=>!['Check','Run'].includes(t.kind)).filter(t=>filter==='All'||(filter==='Routes'?['Route','Policy','Intent','Guard'].includes(t.kind):filter==='Safety'?t.kind==='Safety'||t.action.startsWith('Safety'):filter==='Memory'?/memory|private|recall/i.test(t.action):filter==='Cloud'?t.route==='Cloud':filter==='Offline'?!t.online:t.kind==='Speech'));
 $('pane').innerHTML='<div class="line"><div class="filter">'+['All','Routes','Memory','Safety','Cloud','Offline','Speech'].map(f=>'<button data-filter="'+f+'" class="'+(filter===f?'selected':'')+'">'+f+'</button>').join('')+'</div><span class="sub">'+list.length+' events · newest first</span></div>'+table(['Event','Decision','Signal','Route','Reason','Time'],list.reverse().map(t=>'<tr id="step'+t.step+'" class="'+(selected===t.step?'focus':'')+'"><td>'+esc(t.kind)+' <span class="sub">#'+t.step+'</span></td><td>'+esc(t.action)+'</td><td>'+pill(t.online?'Online':'Offline',t.online?'':'warn')+'</td><td>'+pill(t.route,t.route==='Cloud'?'warn':'good')+'</td><td>'+esc(t.reason)+(t.status==='failed'?' '+status('failed'):'')+'</td><td>'+latency(t.ms)+'</td></tr>'));
 }else if(view==='checks'){
 $('pane').innerHTML=tests.length?(name(r)==='Offline intent'?'<p class="sub">'+esc(r.find(t=>t.action==='Complete')?.reason??'Running')+'</p>':'')+table(['Test case','What was verified','Result','Time'],tests.map(t=>'<tr><td>'+esc(t.action)+'</td><td>'+esc(t.reason)+'</td><td>'+status(t.status)+'</td><td>'+latency(t.ms)+'</td></tr>')):'<div class="empty">Live conversations are unscored. Run an offline suite to verify behavior.</div>';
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
function select(run){active=run;selected=base=null;filter='All';intentFilter=routerFilter='all';view=name(current())==='ML routing'?'routing':name(current())==='Offline intent'&&current().some(t=>t.action==='Complete')?'intent':turns(current()).length===0&&checks(current()).length?'checks':'trace';show()}
document.onclick=e=>{
 const b=e.target.closest('button');if(!b)return;
 const d=b.dataset;
 if(view==='metro'){view='evidence';if(d.mode){switchMode(d.mode);return}}
 if(d.history){archive=!archive;show();return}
 if(d.fresh){
  if(mode==='live'){localStorage.setItem('freshAfter',String(Math.max(...runs.filter(liveRun).flatMap(r=>r.map(t=>t.time)),0)));prev='';active=null;follow=true}
  return
 }
 if(d.mode){switchMode(d.mode);return}
 if(d.preview){preview=!preview;show();return}
 if(d.inspect){follow=false;select(d.inspect);if(checks(current()).length){view='checks';show()}return}
 if(d.routing){routerFilter=d.routing;show();return}
 if(d.id){follow=false;select(d.id)}
 if(d.intent){intentFilter=d.intent;show();return}
 if(d.tab){preview=false;if(d.tab==='routing')pickRouting();else if(d.tab==='intent')pickIntent();else view=d.tab;show()}
 if(d.filter){filter=d.filter;selected=null;show()}
 if(d.step){selected=Number(d.step);filter='All';view='trace';show();$('step'+selected)?.scrollIntoView({block:'center',behavior:'smooth'})}
};
$('live').onclick=()=>{follow=true;const r=runs.find(freshLive);if(r)select(id(r));else $('notice').textContent='Launch Sidekick in the simulator to start a live session.'};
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
 const cutoff=Number(localStorage.getItem('freshAfter')||0);
 for(const e of obj.events){if(e.suite==='Live'&&e.time<=cutoff)continue;if(!grouped.has(e.run))grouped.set(e.run,[]);grouped.get(e.run).push(e)}
 runs=[...grouped.values()].sort((a,b)=>b[0].time-a[0].time);
 $('actions').hidden=obj.readOnly;
 if(jump&&!obj.queued&&runs[0]&&!liveRun(runs[0])&&complete(runs[0])){mode='offline';select(id(runs[0]));jump=false;$('notice').textContent=''}
 if(view==='routing' && (!current() || name(current())!=='ML routing') && runs.some(t=>name(t)==='ML routing'&&complete(t)))pickRouting()
 if(follow){const latest=runs.find(freshLive);if(latest)active=id(latest)}
 if(!current()||liveRun(current())!==(mode==='live')){
   const list=historyForMode();active=list[0]?.[0].run;
   if(view!=='metro'&&view!=='quality'&&view!=='performance'&&view!=='evidence') view=mode==='offline'?'checks':'trace';
 }
 if(openRouting&&runs.length){pickRouting();openRouting=false}
 if(openIntent&&runs.length){pickIntent();openIntent=false}
 show()
 }
 }catch{$('connection').textContent='Local reader disconnected';prev=''}
 setTimeout(poll,document.hidden?4000:850)
}
let routerFilter='all',openRouting=globalThis.location?.hash==='#routing';
function pickRouting(){
 const target=current()&&name(current())==='ML routing'&&complete(current())?current():runs.find(t=>name(t)==='ML routing'&&complete(t));
 if(target)active=id(target);
 follow=false;view='routing';routerFilter='all';
}
let intentFilter='all', openIntent=globalThis.location?.hash==='#intent';
function pickIntent(){
 const done=r=>r&&name(r)==='Offline intent'&&r.some(t=>t.action==='Complete');
 const target=done(current())?current():runs.find(done);
 if(target)active=id(target);
 follow=false;view='intent';intentFilter='all';
}
function metroPanel(r){
 active=id(r);
 const events=checks(r),done=complete(r),latest=r.at(-1),end=latest.action==='Stopped';
 $('scope').textContent='iPhone Simulator · Synthetic audio';
 $('title').textContent='Metro safety walkthrough';
 $('meta').textContent=label(r)+' / '+(done?'Complete':end?'Stopped':'Running');
 $('export').hidden=false;$('live').hidden=true;
 $('historyTitle').textContent='PREVIEW HISTORY';
 $('runs').innerHTML=runs.filter(g=>name(g)==='Metro preview').map(g=>'<button data-id="'+esc(id(g))+'">'+esc(date(g))+'<small>'+passes(g)+' passed · '+(complete(g)?'Complete':g===r&&!end?'Running':'Incomplete')+'</small></button>').join('');
 $('metrics').innerHTML=metric('Checks passed',passes(r)+' / 9','Synthetic caller')+metric('Signal',latest.online?'Online':'Offline','Simulated connection')+metric('Cloud calls',cloud(r).length,'Model and service requests')+metric('Cost',cost(r),'On-device computation');
 $('timeline').innerHTML='<div class="line"><h2>'+esc(done?'SOS draft ready · No message sent':end?'Verification stopped':latest.action)+'</h2>'+pill(done?'Complete':end?'Stopped':'Following simulator',end?'bad':'good')+'</div><p class="sub">'+esc(latest.reason)+'</p>';
 $('pane').innerHTML='<h2>Verified steps</h2>'+table(['Step','Network','Evidence','Audio + routing','Result'],events.slice().reverse().map(t=>'<tr><td>'+esc(t.action)+'</td><td>'+pill(t.online?'Online':'Offline')+'</td><td>'+esc(t.reason)+'</td><td>'+latency(t.ms)+'</td><td>'+status(t.status)+'</td></tr>'))+'<p class="sub">Simulator processing includes offline recognition. Camera input is synthetic. No audio, PIN or incident text is exported.</p>';
 document.querySelectorAll('[data-tab]').forEach(b=>b.classList.toggle('sel',false));
}
if(globalThis.location?.hash==='#metro')view='metro';
if(globalThis.location?.hash==='#performance')view='performance';
if(globalThis.location?.hash==='#live'){mode='live';follow=true}
if(globalThis.location?.hash==='#quality')view='quality';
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
 '<details><summary>What runs on the phone?</summary>'+table(['Task','Local component'],[['Routing','20-class ridge model · 288 synthetic phrases'],['Safety cues','Multilingual ridge classifier · 59.6 KB · 122 training phrases'],['Wake phrase','Zipformer GigaSpeech 3.3M · offline keyword spotting'],['Speech activity','Silero VAD 6.2'],['Speech recognition','Whisper Small multilingual'],['Conversation','Qwen 2.5 0.5B Instruct · Q4_K_M'],['Voice','Bundled Kokoro safety prompts and iOS speech synthesis'],['Camera text','Apple Vision OCR'],['Actions','Separate permission and privacy checks']].map(([task,model])=>'<tr><td>'+task+'</td><td>'+model+'</td></tr>'))+'</details>';
}

function routerPanel(r){
 const rows=checks(r).map(t=>{
  const [want,service,rule,prior,model,skill,route]=t.reason.split('|');
  const old=want.split('_or_').includes(rule)&&prior===service;
  return {id:t.action,want,service,rule,prior,model,skill,route,old,ok:t.status==='passed'};
 });
 if(!rows.length||rows.some(x=>!x.route)){
  $('pane').innerHTML='<div class="empty">No complete comparison available.</div>';return
 }
 const n=fn=>rows.filter(fn).length;
 const total=rows.length,before=n(t=>t.old),after=n(t=>t.ok);
 const excess=k=>n(t=>t.service==='local'&&t[k]!=='local');
 const missed=k=>n(t=>t.service!=='local'&&t[k]==='local');
 const expected=n(t=>t.service!=='local');
 const score=k=>n(t=>t[k]===t.service);
 $('metrics').innerHTML=metric('Skill + route',after+' / '+total,'Rules alone '+before+' / '+total)+
  metric('Cloud needs found',(expected-missed('route'))+' / '+expected,'Rules alone '+(expected-missed('prior'))+' / '+expected)+
  metric('Extra cloud proposals',excess('route'),'Rules alone '+excess('prior'))+metric('Missed cloud needs',missed('route'),'Rules alone '+missed('prior'));
 const bar=(label,count)=>'<div class="intentBar"><b>'+label+'</b><div><span style="width:'+100*count/total+'%"></span></div><strong>'+count+' / '+total+'</strong></div>';
 $('timeline').innerHTML='<div class="line"><h2>Correct skill and service</h2>'+pill('Paired text test · zero calls','good')+'</div>'+
  bar('Rules alone',before)+bar('ML + guards',after)+'<p class="sub">Service alone matched '+score('prior')+' cases with rules and '+score('route')+' with ML. Both use the same hard guards. Planner availability is simulated. Approval means a proposed request only.</p>';
 const groups={all:['All',()=>true],changed:['Changed',t=>t.skill!==t.rule||t.prior!==t.route],cloud:['Cloud',t=>[t.service,t.prior,t.route].some(x=>x!=='local')],regressed:['Regressed',t=>t.old&&!t.ok],fail:['Failed',t=>!t.ok]};
 const fmt=(skill,route)=>esc(skill.replaceAll('_',' '))+'<br>'+pill(route==='local'?'Local':route==='cloud_on_approval'?'Approval':'Cloud',route==='local'?'':'warn');
 $('pane').innerHTML='<div class="line"><h2>Routing decisions</h2><div class="filter">'+Object.entries(groups).map(([k,[title,fn]])=>'<button data-routing="'+k+'" class="'+(k===routerFilter?'selected':'')+'">'+title+' · '+n(fn)+'</button>').join('')+'</div></div>'+
 '<p class="sub">Synthetic regression fixtures. Guarded cases bypass prediction. Uncertain predictions cannot start a cloud call. Skill accuracy here includes deterministic fallbacks.</p>'+
 table(['Case','Expected','Rules','ML prediction','Final decision','Outcome'],rows.filter(groups[routerFilter][1]).map(t=>'<tr><td>'+esc(t.id)+'</td><td>'+fmt(t.want,t.service)+'</td><td>'+fmt(t.rule,t.prior)+'</td><td>'+esc(t.model)+'</td><td>'+fmt(t.skill,t.route)+'</td><td>'+pill(t.ok?(t.old?'Passed':'Recovered'):(t.old?'Regressed':'Failed'),t.ok?'good':'bad')+'</td></tr>'))+
 '<details><summary>Production checks still open</summary><p>Physical phone planner connectivity, a metered 15-turn session, noisy live speech across languages and unattended alert delivery need independent verification.</p></details>';
}

// A Sentence event is emitted once after local speech recognition finalizes.
// Reasons contain only allowlisted demo phrases or on-device redactions.
function sentencePanel(r){
 const groups=[];
 for(const event of r){
  if(event.kind==='Sentence')groups.push([event]);
  else if(groups.length&&!['Speech','Timing'].includes(event.kind))groups.at(-1).push(event);
 }
 $('pane').innerHTML='<div class="line"><h2>Completed sentences</h2>'+(liveRun(r)?'<button data-fresh="yes">Clear live view</button>':'')+'</div><p class="sub">Only fixed demo sentences can appear verbatim. Other turns show a private summary. Expand a turn to inspect decisions.</p>'+
 groups.map(([head,...steps],i)=>{
  const [phrase,skill,...why]=head.reason.split(' · ');
  const turn=steps.find(t=>t.kind==='Turn'), sent=steps.some(t=>t.route==='Cloud');
  return '<details class="sentence" id="step'+(turn??head).step+'"><summary>'+pill(head.action,head.action==='Emergency'?'bad':'good')+' <b>'+esc(phrase)+'</b><br><span class="sub">Turn '+(i+1)+' · '+esc(skill)+' · '+(sent?'Cloud':turn?'Local':'Processing')+' · '+esc(why.join(' · '))+'</span></summary>'+
   table(['Stage','Decision','Reason','Time'],steps.map(t=>'<tr><td>'+esc(t.kind)+'</td><td>'+esc(t.action)+'</td><td>'+esc(t.reason)+'</td><td>'+latency(t.ms)+'</td></tr>'))+'</details>';
 }).reverse().join('');
}
function performancePanel(source){
 const q=(xs,p)=>xs.length?[...xs].sort((a,b)=>a-b)[Math.ceil(p*xs.length)-1]:null;
 const measure=(suite,predicate)=>runs.filter(r=>name(r)===suite&&(liveRun(r)||complete(r)))
   .map(r=>({r,ms:r.filter(t=>t.ms!=null&&predicate(t)).map(t=>t.ms)})).filter(x=>x.ms.length);
 const specs=[
  ['Local transcription','Hands-free voice',t=>t.kind==='Speech'&&t.action==='Whisper','Synthetic utterance · Whisper decode'],
  ['Reply ready','Hands-free voice',t=>t.action==='Reply ready','Endpoint to prepared response · excludes playback'],
  ['Audio stress','Silent audio stress',t=>t.kind==='Turn','Fixture read, decode and classification'],
  ['Local Qwen','Qwen latency',t=>t.kind==='Turn','Complete text generation · cold and warm'],
  ['Offline safety','Offline safety',t=>t.kind==='Turn'&&t.route==='Local','After submission · mixed local skills'],
  ['Interruption','Interruption',t=>t.action==='Complete','Synthetic audio including leading silence'],
  ['Wake detector','Wake word',t=>t.kind==='Check','Zipformer · after speech endpoint · includes first model load'],
  ['Wake and command','Hands-free voice',t=>t.action==='Wake pipeline','Wake phrase with optional local command decoding'],
  ['Live wake','Live',t=>t.action==='Wake pipeline','Successful invocations · includes optional command decoding'],
  ['Live transcription','Live',t=>t.action==='Whisper','Recorded live session · Whisper decode'],
  ['Live turn handler','Live',t=>t.action==='Turn handled','Final transcript to handler completion · includes approval waits'],
  ['Speech start','Live',t=>t.action==='Speech started','Submit to synthesizer start · recorded subset']
 ].map(([label,suite,pred,scope])=>({label,scope,samples:measure(suite,pred)}));
 $('title').textContent='Performance';
 $('meta').textContent=source+'  /  LOCAL LATENCY BASELINES';
 const primary=[0,1,2,3].map(i=>specs[i]);
 $('metrics').innerHTML=primary.map(s=>metric(s.label,latency(q(s.samples[0]?.ms??[],.5)),'Median · '+(s.samples[0]?.ms.length||0)+' samples')).join('');
 const history=specs.map(({label,scope,samples})=>{
  const a=samples[0],b=samples[1],median=q(a?.ms??[],.5),prior=q(b?.ms??[],.5);
  const diff=prior==null||a.ms.length!==b.ms.length?'—':(median>prior?'+':'')+(median-prior)+' ms';
  return '<tr><td>'+esc(label)+'<br><span class="sub">'+esc(scope)+'</span></td><td>'+(a?esc(date(a.r)):'No data')+'</td><td>'+(a?.ms.length??0)+'</td><td>'+latency(median)+'</td><td>'+latency(q(a?.ms??[],.95))+'</td><td>'+diff+'</td></tr>'
 });
 const wake=runs.find(r=>name(r)==='Wake word'&&complete(r));
 let report='';
 if(wake){
  const byPrefix=prefix=>checks(wake).filter(t=>t.action.startsWith(prefix+' '));
  const positive=byPrefix('Wake'), controls=byPrefix('Reject');
  const hits=positive.filter(t=>t.status==='passed').length, falseWakes=controls.filter(t=>t.reason==='Keyword detected').length;
  const misses=checks(wake).filter(t=>t.status==='failed').map(t=>esc(t.action));
  report='<h2>Hey Sidekick</h2><p>Offline Zipformer · '+hits+' of '+positive.length+' wake phrases recognized · '+falseWakes+' false wakes in '+controls.length+' controls</p><p class="sub">Synthetic speech through Silero and Zipformer · '+esc(date(wake))+' · microphone excluded'+(misses.length?' · Failed checks: '+misses.join(', '):'')+'</p>';
 }
 const crowdRows=[];
 for(const [room,snr,voices] of [['busy',12,8],['loud',6,6],['close',3,4]]){
  const group=runs.filter(r=>name(r)==='Crowd '+room && complete(r));
  if(!group.length)continue;
  const last=group[0], first=group[group.length-1];
  const score=r=>passes(r)+' / '+checks(r).length;
  const failed=checks(last).filter(t=>t.status==='failed').map(t=>esc(t.action));
  crowdRows.push('<tr><td>'+voices+' voices · +'+snr+' dB</td><td>'+score(first)+'</td><td>'+score(last)+'</td><td>'+esc(date(last))+'</td><td>'+(failed.join(', ')||'None')+'</td></tr>');
 }
 if(crowdRows.length)report+='<h2>Crowded room</h2><p class="sub">Caller level above overlapping speech. Synthetic audio, muted playback, test photo and unsent SOS.</p>'+table(['Background','First run','Latest','Time','Failed checks'],crowdRows);
 $('timeline').innerHTML=report+'<h2>Latest measurements</h2>'+table(['Stage','Run','N','Median','p95','Δ median'],history)+'<p class="sub">Changes compare adjacent runs of the same stage with equal sample counts. Negative means faster. Samples can include failed trials.</p>';
 const windows=measure('Hands-free voice',t=>t.action==='Endpoint');
 $('pane').innerHTML='<h2>Timing history</h2><p class="sub">Quiet window · '+latency(windows[0]?.ms[0])+' configured. The pause and acoustic playback delay are excluded from reply-ready measurements. Missing measurements are shown as —.</p>'+
 specs.filter(s=>s.samples.length).map(s=>'<details><summary>'+esc(s.label)+' · '+s.samples.length+' runs</summary>'+table(['Date','Run','N','Median','p95','Max'],s.samples.map(x=>'<tr><td>'+esc(date(x.r))+'</td><td>'+esc(id(x.r).slice(0,7))+'</td><td>'+x.ms.length+'</td><td>'+latency(q(x.ms,.5))+'</td><td>'+latency(q(x.ms,.95))+'</td><td>'+latency(q(x.ms,1))+'</td></tr>'))+'</details>').join('')
}
