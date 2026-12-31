export function awayPage() {
  return String.raw`<!doctype html><html lang="en"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1,viewport-fit=cover"><meta name="theme-color" content="#081322"><title>MissionX Away</title>
<style>
:root{color-scheme:dark;font-family:-apple-system,BlinkMacSystemFont,"Segoe UI",sans-serif;background:#081322;color:#edf5ff}*{box-sizing:border-box}body{margin:0;min-height:100svh;background:radial-gradient(ellipse at 90% 0%,#143453,transparent 55%);font-size:15px;line-height:1.5}button,input,select{font:inherit}button{cursor:pointer}button:disabled{cursor:default;opacity:.45}button:focus-visible,input:focus-visible,select:focus-visible{outline:3px solid #8fccff;outline-offset:3px}button{border:1px solid #31465e;color:#edf5ff;background:#182c40;border-radius:12px;padding:10px 16px;font-weight:600}button.primary{background:#91d1ff;color:#061b2f;border-color:transparent}button.quiet{background:transparent}button.danger{color:#ffb1b5}main{max-width:900px;margin:auto;padding:28px 24px 60px}header{display:flex;align-items:center;gap:12px;margin-bottom:36px}.brand{display:flex;align-items:center;gap:10px;font-size:18px;font-weight:750;letter-spacing:-.5px}.logo{width:34px;height:34px;background:#2472ff;border-radius:10px;padding:7px;display:grid;grid-template-columns:1fr 1fr;gap:3px}.logo i{background:#dbeeff;border-radius:2px}.logo i:first-child{grid-column:span 2}.sub{color:#9fb8d1;font-size:13px}header button{margin-left:auto;font-size:13px}h1{font-size:clamp(29px,5vw,42px);letter-spacing:-1.4px;line-height:1.15;margin:0 0 12px}h2{font-size:18px;letter-spacing:-.3px;margin:0}p{margin:8px 0;color:#b6cbe0}.statusline{display:flex;gap:8px;align-items:center;color:#a8dcbe;font-size:13px;font-weight:650}.dot{width:7px;height:7px;background:currentColor;border-radius:50%}.intro{display:flex;align-items:flex-start;justify-content:space-between;gap:20px;margin-bottom:22px}.statusline{border:1px solid #31523f;padding:6px 11px;border-radius:30px;white-space:nowrap}.statusline.warn{color:#ffd28a;border-color:#705a38}.statusline.off{color:#bac7da;border-color:#40536b}.card{border:1px solid #253c54;border-radius:20px;background:#101f31dd;padding:24px;margin-top:18px}.cardhead{display:flex;justify-content:space-between;align-items:center;gap:12px}.cardhead button{font-size:13px;padding:6px 10px}.metrics{display:grid;grid-template-columns:repeat(4,1fr);gap:15px;margin:24px 0 0}.metric{border-left:1px solid #294059;padding-left:16px}.metric:first-child{border:0;padding:0}.metric b{font-size:23px;letter-spacing:-.7px;display:block}.metric small{font-size:12px;color:#9fb8d1;display:block}.note{margin-top:18px;padding:12px 14px;background:#142a40;border-radius:10px;color:#bad4ed;font-size:13px}.command{display:flex;gap:10px;margin-top:20px}input,select{width:100%;min-width:0;background:#081727;color:#edf5ff;border:1px solid #3c5b79;border-radius:12px;padding:13px 14px}input::placeholder{color:#809bb5}label{display:block;color:#a8c0d9;font-size:13px;margin-bottom:6px}.examples{display:flex;flex-wrap:wrap;gap:8px;margin:12px 0}.examples button{font-size:12px;padding:6px 10px;border-radius:20px;background:transparent;font-weight:500}.help{font-size:12px;color:#8faac4}.preview{margin-top:16px;padding:16px;border-radius:12px;border:1px solid #385976;background:#112b42}.preview strong{display:block;overflow-wrap:anywhere;margin-bottom:4px}.actions{display:flex;gap:8px;margin-top:14px;flex-wrap:wrap}.request{border-top:1px solid #2b4058;padding:18px 0 0;margin-top:18px}.request strong{display:block;overflow-wrap:anywhere;font-size:16px}.request small{color:#97b3cf}.badge{display:inline-block;padding:3px 9px;border-radius:20px;background:#233e55;color:#bddfff;font-size:11px;margin-bottom:8px}.empty{padding:20px 0 8px;color:#91abc4}.footer{text-align:center;font-size:12px;color:#7e9bb6;margin-top:26px}#feedback{min-height:22px;font-size:13px;margin-top:12px;color:#c4ddf4}#feedback.error{color:#ffb5b8}#preview[hidden]{display:none}button svg{height:16px;width:16px;vertical-align:-3px;margin-right:4px}@media(max-width:600px){main{padding:22px 16px 40px}.intro{display:block}.statusline{display:inline-flex;margin-top:8px}.card{padding:19px}.metrics{grid-template-columns:1fr 1fr;row-gap:22px}.metric:nth-child(3){border:0;padding:0}.command{flex-wrap:wrap}.command button{width:100%}header{margin-bottom:28px}h1{letter-spacing:-1px}.sub{font-size:12px}}
</style>
<main><header><div class="brand"><span class="logo" aria-hidden="true"><i></i><i></i><i></i></span>MissionX <span class="sub">/ Away</span></div><button id="logout" class="quiet">Sign out</button></header>
<section class="intro"><div><h1>Your Mac, within reach.</h1><p>Check in. Leave a request. Pick up where you left off.</p></div><div id="state" class="statusline off"><span class="dot"></span><span id="stateText">Connecting</span></div></section>
<section class="card" aria-labelledby="healthTitle"><div class="cardhead"><h2 id="healthTitle">Mac health</h2><button id="refresh" class="quiet">Refresh</button></div><div class="metrics"><div class="metric"><b id="power">-</b><small id="powerHint">Power source</small></div><div class="metric"><b id="storage">-</b><small>Free storage</small></div><div class="metric"><b id="thermal">-</b><small>Thermal state</small></div><div class="metric"><b id="uptime">-</b><small>Uptime</small></div></div><div id="privacy" class="note">Waiting for your Mac. Window titles stay protected while it is locked.</div></section>
<section class="card" aria-labelledby="commandTitle"><h2 id="commandTitle">What would you like to do?</h2><p>Type a request, or use the microphone on your phone’s keyboard.</p><form id="commandForm"><label for="command">Your request</label><div class="command"><input id="command" maxlength="512" autocomplete="off" placeholder="Minimise all Safari windows" enterkeyhint="go"><button class="primary" id="prepare">Review request</button></div></form><div class="examples"><button type="button" data-example="How is my Mac?">Check Mac health</button><button type="button" data-example="Show Chrome">Show Chrome</button><button type="button" data-example="Resume Design">Resume a workspace</button></div><div id="preview" class="preview" hidden><strong id="previewTitle"></strong><div id="previewDetail" class="help"></div><div class="actions"><button id="submit" class="primary">Queue request</button><button id="dismiss" class="quiet">Cancel</button></div></div><div id="feedback" role="status" aria-live="polite"></div></section>
<section class="card" aria-labelledby="requestsTitle"><div class="cardhead"><h2 id="requestsTitle">Requests for your return</h2><span id="count" class="sub">-</span></div><p class="help">Review each request here. Approved requests still need your review on the Mac after you unlock it.</p><div id="requests"></div></section><div class="actions"><button id="readback" class="quiet">Read Mac status aloud</button></div><p class="footer">Private Google sign-in · Session expires after 24 hours<br>Keep MissionX and the tunnel running on your awake Mac.</p></main>
<script nonce="__NONCE__">
'use strict';
const $=id=>document.getElementById(id);
let snapshot=null,prepared=null,busy=false;
function feedback(text,error=false){$('feedback').textContent=text;$('feedback').classList.toggle('error',error)}
function state(text,kind){$('stateText').textContent=text;$('state').className='statusline '+kind}
async function api(payload,path='/away/api'){
 const controller=new AbortController();const timer=setTimeout(()=>controller.abort(),18000);
 try{
 const res=await fetch(path,{method:'POST',credentials:'same-origin',headers:{'Content-Type':'application/json','X-MissionX-Away':'1'},body:JSON.stringify(payload),signal:controller.signal});
 if(res.status===401){location.replace('/away');throw Error('Sign in again to continue.')}
 let data;try{data=await res.json()}catch{throw Error('Your Mac could not be reached. Try again in a moment.')}
 if(!res.ok||data.error)throw Error(data.error||'The request could not be completed.');return data;
 }finally{clearTimeout(timer)}
}
function textNode(tag,text,cls){const el=document.createElement(tag);el.textContent=text;if(cls)el.className=cls;return el}
function formatExpiry(seconds){if(!Number.isFinite(seconds))return '';const mins=Math.max(0,Math.ceil((seconds-Date.now()/1000)/60));return mins<60?mins+' min remaining':Math.ceil(mins/60)+' hours remaining'}
const verbs={show:'Show windows for',minimize:'Minimise all listed windows for',maximize:'Maximise all listed windows for',close:'Review closing all listed windows for',workspace:'Review workspace'};
function renderRequests(items){
 const root=$('requests');root.replaceChildren();
 if(!Array.isArray(items)||!items.length){root.append(textNode('div','Nothing queued. Your next request will appear here.','empty'));return}
 for(const item of items){
 if(!item||typeof item.id!=='string'||typeof item.target!=='string'||!verbs[item.action])continue;
 const row=textNode('div','','request');row.append(textNode('span',item.approved?'Approved for Mac review':'Waiting for review','badge'),textNode('strong',verbs[item.action]+' '+item.target),textNode('small',formatExpiry(item.expiresAt)));
 const buttons=textNode('div','','actions');
 if(!item.approved){const approve=textNode('button','Approve for Mac review','primary');approve.type='button';approve.addEventListener('click',()=>changeRequest('approve',item.id));buttons.append(approve)}
 const cancel=textNode('button','Discard','quiet danger');cancel.type='button';cancel.addEventListener('click',()=>changeRequest('cancel',item.id));buttons.append(cancel);row.append(buttons);root.append(row);
 }
}
function render(data){
 snapshot=data;const h=data.health||{};
 state(!data.awayEnabled?'Away Mode off':data.locked?'Mac locked':'Mac unlocked',!data.awayEnabled?'off':data.locked?'warn':'');
 $('privacy').textContent=!data.awayEnabled?'Enable Away Mode from the MissionX menu on your Mac to check health and queue requests.':data.locked?'Your Mac is locked. You can check health and queue requests. Window actions wait for your review after unlocking.':'Your Mac is unlocked. Queued requests still wait for your review on the Mac.';
 const battery=Number.isFinite(h.batteryPercent)?h.batteryPercent+'%':null;
 $('power').textContent=battery||({ac:'Plugged in',ups:'UPS',battery:'Battery'}[h.powerSource]||'Unknown');
 $('powerHint').textContent=battery?(h.charging?'Charging':h.powerSource==='ac'?'Connected to power':'On battery'):'Power source';
 $('storage').textContent=Number.isFinite(h.freeGB)?h.freeGB+' GB':'-';
 $('thermal').textContent=typeof h.thermalState==='string'?h.thermalState.charAt(0).toUpperCase()+h.thermalState.slice(1):'-';
 const minutes=h.uptimeMinutes;$('uptime').textContent=Number.isFinite(minutes)?minutes>=1440?Math.floor(minutes/1440)+'d '+Math.floor(minutes%1440/60)+'h':minutes>=60?Math.floor(minutes/60)+'h '+minutes%60+'m':minutes+'m':'-';
 $('count').textContent=Number.isFinite(data.pending)?String(data.pending):'';renderRequests(data.requests);
 $('submit').disabled=!data.awayEnabled||!data.queueEnabled;
 if(!data.healthEnabled){$('power').textContent='Private';$('powerHint').textContent='Health sharing off'}
 if(!data.queueEnabled)$('requests').replaceChildren(textNode('p','The inbox is disabled or unavailable. Check Away Mode on the Mac.'));
}
async function refresh(clear=false){
 $('refresh').disabled=true;
 try{render(await api({action:'status'}));if(clear)feedback('Mac status updated.')}
 catch(e){snapshot=null;state('Mac unavailable','off');for(const id of ['power','storage','thermal','uptime'])$(id).textContent='-';$('privacy').textContent='Check that your Mac is awake, MissionX is running and the tunnel is connected. Refresh to try again.';$('requests').replaceChildren(textNode('p','Requests could not be loaded.'));$('submit').disabled=true;feedback(e.message,true)}
 finally{$('refresh').disabled=false}
}
function parse(value){
 const text=value.trim().replace(/[.!?]+$/,'').trim().replace(/^queue (?:my )?/i,'').replace(/^(.+) workspace$/i,(_,name)=>/^(resume|restore) /i.test(name)?name:'resume '+name).replace(/[.!?]+$/,'').trim();
 if(/^(how is my mac|how[’']s my mac|check( my)? mac( health)?|mac status|status|health)$/i.test(text))return {status:true};
 let m=text.match(/^(?:please )?(show|switch to|minimi[sz]e|maximi[sz]e|close)\s+(?:all\s+)?(.+?)(?:\s+windows?)?(?:\s+please)?$/i);
 if(m){let verb=m[1].toLowerCase();const target=m[2].trim();if(target)return {operation:verb==='switch to'?'show':verb.replace('minimise','minimize').replace('maximise','maximize'),target}}
 m=text.match(/^(?:resume|restore)(?:\s+workspace)?\s+(.+)$/i);if(m)return {operation:'workspace',target:m[1].trim()};return null;
}
$('commandForm').addEventListener('submit',async event=>{
 event.preventDefault();if(busy)return;prepared=parse($('command').value);$('preview').hidden=true;
 if(!prepared){feedback('Try “Show Chrome”, “Minimise all Safari windows”, “Close all Chrome windows” or “Resume Design”.',true);return}
 if(prepared.status){prepared=null;await refresh(true);return}
 $('previewTitle').textContent=verbs[prepared.operation]+' '+prepared.target;
 $('previewDetail').textContent='This queues a request. You can approve it here, then review on your Mac after unlocking. No window changes happen from this button.';
 $('preview').hidden=false;$('submit').disabled=(!snapshot?.awayEnabled||!snapshot?.queueEnabled);feedback('Check the app or workspace name before queuing.');
});
$('command').addEventListener('input',()=>{prepared=null;$('preview').hidden=true});
for(const button of document.querySelectorAll('[data-example]'))button.addEventListener('click',()=>{$('command').value=button.dataset.example;$('command').focus();$('commandForm').requestSubmit()});
$('dismiss').addEventListener('click',()=>{prepared=null;$('preview').hidden=true;feedback('Request cancelled.')});
$('submit').addEventListener('click',async()=>{
 if(busy||!prepared||(!snapshot?.awayEnabled||!snapshot?.queueEnabled))return;busy=true;$('submit').disabled=true;
 try{await api({action:'queue',...prepared});prepared=null;$('preview').hidden=true;$('command').value='';await refresh();if(snapshot)feedback('Queued. Approve the request below when you are ready.')}
 catch(e){feedback(e.message,true)}finally{busy=false;$('submit').disabled=(!snapshot?.awayEnabled||!snapshot?.queueEnabled)}
});
async function changeRequest(action,id){if(busy)return;busy=true;for(const b of $('requests').querySelectorAll('button'))b.disabled=true;try{await api({action,id});await refresh();if(snapshot)feedback(action==='approve'?'Approved for review on your Mac after unlocking.':'Request discarded.')}catch(e){feedback(e.message,true);for(const b of $('requests').querySelectorAll('button'))b.disabled=false}finally{busy=false}}
$('refresh').addEventListener('click',()=>refresh(true));
$('logout').addEventListener('click',async()=>{try{await api({},'/away/logout');location.replace('/away')}catch(e){feedback(e.message,true)}});
$('readback').addEventListener('click',()=>{
 if(!snapshot?.awayEnabled){feedback('Refresh your Mac status before reading it aloud.',true);return}
 if(!('speechSynthesis' in window)){feedback('Voice readback is unavailable in this browser.');return}
 const voice=speechSynthesis.getVoices().find(v=>v.localService&&/^en(?:-|_)/i.test(v.lang)&&!/karen/i.test(v.name));
 if(!voice){feedback('No local English voice is available. Your status is shown above.');return}
 const words='Your Mac is '+(snapshot.locked?'locked':'unlocked')+'. Away Mode is '+(snapshot.awayEnabled?'on':'off')+'. '+$('storage').textContent+' free storage. '+(snapshot.pending||0)+' requests waiting.';
 speechSynthesis.cancel();const utterance=new SpeechSynthesisUtterance(words);utterance.voice=voice;utterance.lang=voice.lang;utterance.rate=1;speechSynthesis.speak(utterance);
});
refresh();
</script></html>`;
}
