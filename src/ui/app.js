'use strict';
const $ = id => document.getElementById(id);
const pages = ['system','dashboard','apple','diagnostics'];
const fragment = location.hash.slice(1);
let session = '';
try { if (/^[0-9a-f]{64}$/.test(fragment)) { session = fragment; sessionStorage.setItem('welcome-session',session); history.replaceState(null,'','/'); } else { session = sessionStorage.getItem('welcome-session')||sessionStorage.getItem('welcome-preview-session') || ''; } } catch { session = fragment; }
let state = {cameras:[],running:false,installed:false};
let selected = null, busy = false, pairingFailed = false;
let activePlayback = null;
const audioPreferences = new Map();

let discovered = [], discoveryStatus = "pending";
let recovery = null, recoveryTimer = null;
function pairingStatus(c){return c.pairingStatus==="ready"&&c.available===true?"ready":c.pairingStatus==="paired"&&c.available===false?"paired":"unknown";}
function stopRecovery(){clearTimeout(recoveryTimer);recoveryTimer=null;recovery=null;$("recovery-card").hidden=true;}
function startRecovery(c){
  if(busy||!c.deviceId)return notice("Camera identity unavailable. Find cameras again.",true);
  cancelPair();stopRecovery();recovery={id:c.deviceId.toLowerCase(),deadline:Date.now()+300000};
  makeGuide("reset-guide",resetSteps);$("recovery-name").textContent=c.name;$("recovery-card").hidden=false;$("recovery-status").textContent="Waiting for the camera to become ready…";
  $("recovery-card").scrollIntoView({block:"nearest"});pollRecovery();
}
async function pollRecovery(){
  const target=recovery;if(!target)return;
  if(Date.now()>=target.deadline){$("recovery-status").textContent="Recovery timed out. Check power and network, then start recovery again.";recovery=null;return;}
  if(!busy){try{const r=await api("/api/discover",{});if(recovery!==target)return;
    if(busy){recoveryTimer=setTimeout(pollRecovery,4000);return;}
    const matches=r.cameras.filter(c=>c.deviceId?.toLowerCase()===target.id);
    const c=matches.length===1?matches[0]:null;
    if(c&&pairingStatus(c)==="ready"&&!c.configured){stopRecovery();discovered=r.cameras;renderCameras();selectDiscovered(c);return;}
    $("recovery-status").textContent=c?"Camera found; waiting for pairing to be released.":"Waiting for camera to reconnect. Connect Ethernet if needed.";
  }catch{if(recovery!==target)return;$("recovery-status").textContent="Discovery unavailable; retrying.";}}
  if(recovery===target)recoveryTimer=setTimeout(pollRecovery,4000);
}
$("recovery-cancel").addEventListener("click",stopRecovery);
const log = (message) => {const e=$('log'); const lines=e.textContent.split('\n').slice(-59);lines.push(new Date().toLocaleTimeString()+'  '+message);e.textContent=lines.join('\n');e.scrollTop=e.scrollHeight;};
function notice(message,isError=false){const e=$('notice');e.hidden=!message;e.textContent=message;e.classList.toggle('error',isError);}
function show(page){if(!pages.includes(page))return;for(const p of pages)$(p).hidden=p!==page;for(const el of document.querySelectorAll('.nav')){el.classList.toggle('active',el.dataset.page===page);if(el.dataset.page===page)el.setAttribute('aria-current','page');else el.removeAttribute('aria-current');}if(page!=='dashboard')stopPlayer(true);if(page!=='apple')hideQr();if(page!=='dashboard'){stopRecovery();cancelPair();}window.scrollTo(0,0);}
for(const el of document.querySelectorAll('[data-page]'))el.addEventListener('click',()=>navigate(el.dataset.page));
$('theme').addEventListener('click',()=>{const current=document.documentElement.dataset.theme||(matchMedia('(prefers-color-scheme: dark)').matches?'dark':'light');document.documentElement.dataset.theme=current==='dark'?'light':'dark';});
async function api(path,body){if(!/^[0-9a-f]{64}$/.test(session))throw new Error('Open the private setup interface using its launcher.');const headers={'X-Netatmo-Session':session};let options={headers,cache:'no-store',credentials:'omit',redirect:'error'};if(body!==undefined){options.method='POST';headers['Content-Type']='application/json';options.body=JSON.stringify(body);}const r=await fetch(path,options);const j=await r.json();if(!r.ok)throw new Error(j.error||'Local operation failed');return j;}
function setBusy(on){busy=on;for(const el of document.querySelectorAll('[data-page]'))el.disabled=on;for(const id of ['refresh','install','discover','pair','restart','stop-service','apple-prepare','apple-qr','versions','watch-all','onboard-existing','onboard-ethernet'])$(id).disabled=on;for(const el of document.querySelectorAll('.select-camera'))el.disabled=on||!state.running;if(!on){$('install').disabled=!state.running&&(state.native?!state.image:(!state.docker||(!state.image&&!state.installed)));$('discover').disabled=!state.running;$('watch-all').disabled=!state.running||!state.cameras.length;$('restart').disabled=!state.running;$('stop-service').disabled=!state.running;$('pair').disabled=!state.running||!selected||pairingFailed||!!state.pendingPairings;$('apple-prepare').disabled=!state.running||!$('apple-camera').value;$('apple-qr').disabled=!state.appleRunning||!$('apple-camera').value;}p008Sync();}
async function action(label,fn){if(busy)return;setBusy(true);notice(label+'…');log(label+' — started');try{await fn();notice('');log(label+' — completed');}catch(e){const message=e instanceof Error?e.message:'Local operation failed';notice(message,true);log(label+' — failed: '+message);}finally{setBusy(false);}}
function setCheck(id,text,ok){const e=$(id);e.textContent=text;e.classList.toggle('ok',ok);}
function text(tag,value,cls){const e=document.createElement(tag);e.textContent=value;if(cls)e.className=cls;return e;}
function button(label,fn,primary=false){const e=text('button',label,primary?'primary':'secondary');e.type='button';e.addEventListener('click',fn);return e;}
function cameraDisplay(name){return name.replaceAll('_',' ').replace(/\b[a-z]/g,c=>c.toUpperCase());}
function renderState(next){state=next;$('system-title').textContent=next.running?'Computer and service':'Prepare your computer';renderCapabilities();setCheck('arch',(next.native||next.architecture==='x86_64')?'Compatible':'Not supported',next.native||next.architecture==='x86_64');setCheck('docker',next.native?(next.onboarding?.installation==='container'?'Container installation':'Native installation'):next.docker?'Ready':'Docker not available',next.native||next.docker);setCheck('image',next.image?(next.native?'Found':'Ready'):'Software not found',next.image);setCheck('running',next.running?'Ready':next.installed?'Stopped':'Not set up',next.running);$('service-status').textContent=next.pendingPairings?'Unfinished pairing — restart service to recover':next.running?'Camera service ready':'Setup not completed';$('service-dot').classList.toggle('online',next.running);$('install').textContent=next.running?'Continue to cameras':next.installed?'Resume setup':'Install and continue';document.querySelector('[data-page=apple]').hidden=!!next.native; renderCameras();}
let methodsOpen=false;
function setMethodsOpen(open){const m=$('onboard-methods'),b=$('add-camera');if(!m)return;m.hidden=!open;b.setAttribute('aria-expanded',String(open));b.hidden=open&&!state.cameras.length;b.textContent=open?'Hide options':'Add a camera';}
$('add-camera').addEventListener('click',()=>{methodsOpen=!methodsOpen;setMethodsOpen(methodsOpen);});
function cameraArt(){const d=document.createElement('div');d.className='camera-art';d.setAttribute('aria-hidden','true');d.innerHTML='<svg viewBox="0 0 36 36" width="40" height="40"><rect x="12" y="5" width="12" height="26" rx="5" fill="none" stroke="currentColor" stroke-width="1.6"/><circle cx="18" cy="13" r="3" fill="none" stroke="currentColor" stroke-width="1.6"/><circle cx="18" cy="24" r="1.2" fill="currentColor"/></svg>';return d;}
let p011Migrated=false;
async function refresh(){let next=await api('/api/state');if(next.running&&!next.native&&!p011Migrated){await api('/api/upgrade-buffering',{});p011Migrated=true;next=await api('/api/state');}renderState(next);if(state.ports)log('Local connection ports: '+Object.entries(state.ports).map(([k,v])=>k+'='+v).join(', '));}
$('refresh').addEventListener('click',()=>action('Checking local system',refresh));
async function findCameras(){
  stopRecovery(); cancelPair(); discoveryStatus='searching'; discovered=[]; $('discover-list').replaceChildren(); renderCameras();
  try { const r=await api('/api/discover',{}); discovered=r.cameras; discoveryStatus='complete'; renderCameras(); log(`${discovered.length} compatible camera(s) found.`); }
  catch(e){discoveryStatus='failed';renderCameras();throw e;}
}
function navigate(page){if(busy)return;if(['dashboard','apple'].includes(page)&&!state.running){show('system');notice('Complete the computer setup first.');return;}show(page);if(page==='dashboard')action('Finding cameras',async()=>{
    await findCameras();
    if(activePlayback?.all)watchAll();
    else if(activePlayback)play(activePlayback.name,activePlayback.enhanced);
});if(page==='diagnostics')p010Sample();}
$('install').addEventListener('click',()=>action('Preparing your cameras',async()=>{if(!state.running)renderState(await api('/api/install',{}));if(!state.running)throw new Error('The camera service is not ready. Try setup again.');if(state.ports)log('Local connection ports: '+Object.entries(state.ports).map(([k,v])=>k+'='+v).join(', '));show('dashboard');await findCameras();}));
function cancelPair(){selected=null;pairingFailed=false; $('pair-failure').hidden=true; $('pin').type='password'; $('toggle-pin').textContent='Show PIN'; $('toggle-pin').setAttribute('aria-pressed','false');$('pair-card').hidden=true;$('pin').value='';$('vault-pass').value='';$('vault-status').textContent='';}
$('cancel-pair').addEventListener('click',cancelPair);
$('toggle-pin').addEventListener('click',()=>{const show=$('pin').type==='password';$('pin').type=show?'text':'password';$('toggle-pin').textContent=show?'Hide PIN':'Show PIN';$('toggle-pin').setAttribute('aria-pressed',String(show));});
// Browser-local encrypted PIN vault. No plaintext or key is persisted.
function vaultId(){if(!selected?.deviceId)throw new Error('A stable camera identity is required.');return 'welcome-pin-v1:'+selected.deviceId.toLowerCase();}
async function vaultKey(pass,salt){if(!crypto.subtle)throw new Error('A secure browser context is required.');if(pass.length<12)throw new Error('Use a vault passphrase of at least 12 characters.');const base=await crypto.subtle.importKey('raw',new TextEncoder().encode(pass),'PBKDF2',false,['deriveKey']);return crypto.subtle.deriveKey({name:'PBKDF2',salt,iterations:600000,hash:'SHA-256'},base,{name:'AES-GCM',length:256},false,['encrypt','decrypt']);}
const vaultEncode=b=>Array.from(new Uint8Array(b));
async function vaultOperation(mode){const status=$('vault-status');try{const id=vaultId();const pass=$('vault-pass').value;const pin=$('pin').value;$('vault-pass').value='';if(mode==='forget'){localStorage.removeItem(id);status.textContent='Saved PIN removed.';return;}if(mode==='save'){if(!/^\d{8}$|^\d{3}-\d{2}-\d{3}$/.test(pin))throw new Error('Enter a valid physical camera PIN first.');const salt=crypto.getRandomValues(new Uint8Array(16)),iv=crypto.getRandomValues(new Uint8Array(12));const key=await vaultKey(pass,salt);const cipher=await crypto.subtle.encrypt({name:'AES-GCM',iv,additionalData:new TextEncoder().encode(id)},key,new TextEncoder().encode(pin));if(vaultId()!==id)return;localStorage.setItem(id,JSON.stringify({salt:vaultEncode(salt),iv:vaultEncode(iv),cipher:vaultEncode(cipher)}));status.textContent='PIN encrypted and saved in this browser.';}else{const raw=localStorage.getItem(id);if(!raw)throw new Error('No saved PIN for this camera.');const v=JSON.parse(raw);const key=await vaultKey(pass,new Uint8Array(v.salt));const plain=await crypto.subtle.decrypt({name:'AES-GCM',iv:new Uint8Array(v.iv),additionalData:new TextEncoder().encode(id)},key,new Uint8Array(v.cipher));if(vaultId()!==id)return;$('pin').type='password';$('toggle-pin').textContent='Show PIN';$('toggle-pin').setAttribute('aria-pressed','false');$('pin').value=new TextDecoder().decode(plain);status.textContent='PIN unlocked. Use Show PIN to view it.';}}catch(e){status.textContent=mode==='load'?'Unable to unlock saved PIN. Check passphrase and camera identity.': 'PIN vault operation failed. Check passphrase, PIN and browser storage.';}finally{$('vault-pass').value='';}}
for(const mode of ['save','load','forget'])$('vault-'+mode).addEventListener('click',()=>vaultOperation(mode));
function suggestedName(c){
  let base=c.name.toLowerCase().replace(/[^a-z0-9]+/g,'_').replace(/^_+|_+$/g,'');
  if(!/^[a-z]/.test(base))base='camera_'+base;
  base=base.slice(0,32).replace(/_+$/,'');
  if(/_(local|enhanced)$/.test(base))base+='_camera';
  let name=base, n=2;while(state.cameras.some(x=>x.name===name))name=base+'_'+n++;
  return name;
}
function selectDiscovered(c){
  if(busy||!state.running||pairingStatus(c)!=="ready")return;
  stopRecovery();
  cancelPair();selected=c;$('selected-camera').textContent=c.name+' · '+c.ip;
  $('pair-card').hidden=false;
  $('pin').focus();$('pair-card').scrollIntoView({block:'nearest'});setBusy(false);
}
function watchConfigured(name){
  const camera=state.cameras.find(c=>c.name===name);
  if(!camera)throw new Error('The saved camera is missing.');
  show('dashboard');
  play(name,audioPreferences.get(name)??camera.enhanced);
}
function connectExisting(c){
  if(c.configured){
    return action('Verifying camera authorization',async()=>{
      renderState(await api('/api/reconnect',{name:c.configured}));
      watchConfigured(c.configured);
    });
  }
  if(c.existing&&state.native){
    return action('Importing authorized camera stream',async()=>{
      renderState(await api('/api/catalog-import',{name:c.existing}));
      watchConfigured(c.existing);
    });
  }
  notice('This camera is already paired in HomeKit. Connect using existing authorization or ask the current HomeKit administrator about adding access.',true);
}
function pendingCard(c){
  const card=document.createElement('article');card.className='camera-card';
  card.append(cameraArt(),text('h2',c.name),text('small',c.ip),text('span',pairingStatus(c)==='ready'?'Ready to set up':pairingStatus(c)==='paired'?'Needs recovery':'Status unknown','chip '+(pairingStatus(c)==='ready'?'ok':'warn')));
  const status=pairingStatus(c);
  card.append(text('p',status==='ready'?'Ready to connect · enter setup PIN':status==='paired'?'Previously paired · recovery required':'Pairing status unknown · find cameras again','subtle'));
  const b=button(status==='ready'?'Enter setup PIN':status==='paired'?'Guide me through recovery':'Find cameras again',()=>status==='ready'?selectDiscovered(c):status==='paired'?startRecovery(c):action('Finding cameras',findCameras),true);
  b.classList.add('select-camera');b.disabled=busy||!state.running;card.append(b);
  if(c.existing&&state.native){const advanced=document.createElement('details');advanced.append(text('summary','Advanced: restore existing authorization'),button('Restore authorized connection',()=>connectExisting(c)));card.append(advanced);}
  return card;
}
$('discover').addEventListener('click',()=>action('Finding cameras',findCameras));
$('pair').addEventListener('click',()=>{if(!selected)return;const name=suggestedName(selected),pin=$('pin').value,confirmed=true;const {ip,deviceId:device_id,port}=selected;if(!/^\d{8}$|^\d{3}-\d{2}-\d{3}$/.test(pin))return notice('Enter the eight-digit physical PIN.',true);action('Connecting camera',async()=>{let next;try{next=await api('/api/pair',{name,ip,pin,confirmed,...(device_id?{device_id,port,from_discovery:true}:{})});}catch(e){pairingFailed=true;$('pin').type='password';$('toggle-pin').textContent='Show PIN';$('toggle-pin').setAttribute('aria-pressed','false');$('pair-failure').hidden=false;$('pin').value='';$('pair-failure').textContent='Setup code cleared. Check camera status before another attempt. Restart the service to recover an unfinished pairing.';try{renderState(await api('/api/state'));const r=await api('/api/discover',{});discovered=r.cameras;renderCameras();}catch{}throw e;}discovered=discovered.filter(c=>c.ip!==ip);renderState(next);cancelPair();watchConfigured(name);});});
function stopPlayer(preserve=false){
    for(const f of document.querySelectorAll('.p007-feed'))f.remove();
    $('player').removeAttribute('src');
    $('player-card').hidden=true;
    if(preserve!==true)activePlayback=null;
}
$('stop-player').addEventListener('click',()=>stopPlayer());

function play(name,enhanced){
    if(!state.running||!state.ports||
       !Number.isInteger(state.ports.api)||
       !Number.isInteger(state.ports.rtsp))
        return notice('The camera service is not ready.',true);

    stopPlayer();
    audioPreferences.set(name,enhanced);
    activePlayback={name,enhanced};

    const stream=name+(enhanced?'_enhanced':'_local');
    $('player-name').textContent=cameraDisplay(name)+
        (state.cameras.some(c=>c.name===name&&c.imported)?
        ' · Existing stream':enhanced?' · Enhanced audio':' · Original audio');

    $('player').src='http://127.0.0.1:'+state.ports.api+
        '/stream.html?src='+encodeURIComponent(stream)+'&mode=webrtc';

    $('stream-link').textContent='Local RTSP: rtsp://127.0.0.1:'+
        state.ports.rtsp+'/'+stream;

    $('player-card').hidden=false;
    renderCameras();
}
function renderCameras(){
 const grid=$('camera-grid'),select=$('apple-camera'),previous=select.value;
 grid.replaceChildren();select.replaceChildren();
 const pending=discovered.filter(c=>!c.configured||!state.cameras.some(x=>x.name===c.configured));
 {const n=state.cameras.length,p=pending.length;$('camera-summary').textContent=(discoveryStatus==='searching'?'Looking for cameras…':discoveryStatus==='failed'?'Camera discovery is unavailable right now.':n?n+(n===1?' camera connected':' cameras connected')+(p?' · '+p+' ready to set up':''):p?p+(p===1?' camera is':' cameras are')+' ready to set up.':'No cameras yet. Add your first camera to get started.');setMethodsOpen(!n||methodsOpen);}
 $('watch-all').disabled=busy||!state.running||!state.cameras.length;
 for(const c of state.cameras){const card=document.createElement('article');card.className='camera-card';card.dataset.camera=c.name;const chip=text('span','Connected','chip ok');card.append(cameraArt(),text('h2',cameraDisplay(c.name)),chip);const row=document.createElement('div');row.className='actions';const enhanced=audioPreferences.get(c.name)??c.enhanced;
const live=button('Watch live',()=>play(c.name,enhanced),true);
live.disabled=!state.running;
row.append(live);
if(c.enhanced){
    const mode=document.createElement('select');
    mode.setAttribute('aria-label','Audio source for '+cameraDisplay(c.name));
    mode.append(new Option('Enhanced audio','enhanced'));
    mode.append(new Option('Original audio','original'));
    mode.value=enhanced?'enhanced':'original';
    mode.disabled=!state.running;
    mode.addEventListener('change',()=>play(c.name,mode.value==='enhanced'));
    row.append(mode);
}select.append(new Option(cameraDisplay(c.name),c.name));card.append(row);const settings=document.createElement('details');settings.append(text('summary','Camera settings'));settings.append(p010Light(c));card.append(settings);grid.append(card);}
 for(const c of pending)grid.append(pendingCard(c));
 if(!state.cameras.length&&!pending.length)grid.append(text('div',discoveryStatus==='searching'||discoveryStatus==='pending'?'Looking for cameras…':discoveryStatus==='failed'?'Discovery failed. Try Find cameras again.':'No cameras found. Check power and network, then try Find cameras again.','empty'));
 if(!select.options.length)select.append(new Option('No configured cameras',''));
 if(Array.from(select.options).some(o=>o.value===previous))select.value=previous;
}
$('restart').addEventListener('click',()=>action('Restarting camera service',async()=>{stopPlayer();renderState(await api('/api/restart',{}));}));
$('stop-service').addEventListener('click',()=>action('Stopping camera service',async()=>{stopPlayer();hideQr();renderState(await api('/api/stop',{}));show('system');}));
function hideQr(){if($('p008-codes')){$('p008-codes').replaceChildren();$('p008-codes').hidden=true;$('p008-publish-card').hidden=true;$('p008-confirm').checked=false;}$('qr-result').hidden=true;$('qr-pin').textContent='';const c=$('qr');c.getContext('2d').clearRect(0,0,c.width,c.height);}
$('hide-qr').addEventListener('click',hideQr);$('apple-camera').addEventListener('change',()=>{hideQr();setBusy(busy);});
$('apple-prepare').addEventListener('click',()=>action('Preparing Apple Home setup code',async()=>{hideQr();await api('/api/apple/prepare',{name:$('apple-camera').value});await refresh();}));
$('apple-qr').addEventListener('click',()=>action('Generating setup code',async()=>{hideQr();const r=await api('/api/apple/qr',{name:$('apple-camera').value});const n=r.width;if(!Number.isInteger(n)||n<21||n>177||!Array.isArray(r.pixels)||r.pixels.length!==n*n)throw new Error('Invalid QR data');const c=$('qr'),scale=Math.max(2,Math.floor(240/(n+8)));c.width=c.height=(n+8)*scale;const ctx=c.getContext('2d');ctx.fillStyle='#fff';ctx.fillRect(0,0,c.width,c.height);ctx.fillStyle='#111';r.pixels.forEach((v,i)=>{if(v===true)ctx.fillRect((i%n+4)*scale,(Math.floor(i/n)+4)*scale,scale,scale);});$('qr-pin').textContent=r.pin;$('qr-result').hidden=false;}));
$('versions').addEventListener('click',()=>action('Reading pinned versions',async()=>{const r=await api('/api/versions');log(r.versions);$('technical').open=true;}));
$('clear-log').addEventListener('click',()=>{$('log').textContent='Safe operation log cleared.';});
function startSession(){
  return action('Checking local system',async()=>{
    try{await refresh();}catch(e){if(e.message.includes('Private setup session required')) lockSession();throw e;}
    $('session-card').hidden=true;
    document.querySelector('nav').hidden=false;
    if(state.running){show('dashboard');await findCameras();if(state.cameras.length)watchAll();}else show('system');
  });
}
function lockSession(){
  session='';
  try{sessionStorage.removeItem('welcome-session');sessionStorage.removeItem('welcome-preview-session');}catch{}
  for(const page of pages)$(page).hidden=true;
  document.querySelector('nav').hidden=true;
  $('session-card').hidden=false;
  $('session-key').focus();
}
$('session-open').addEventListener('click',()=>{
  if(busy)return;
  const entered=$('session-key').value.trim();
  $('session-key').value='';
  if(!/^[0-9a-f]{64}$/.test(entered))return notice('Enter the session key from the private browser link.',true);
  session=entered;
  try{sessionStorage.setItem('welcome-session',session);}catch{}
  startSession();
});
$('session-key').addEventListener('keydown',e=>{if(e.key==='Enter')$('session-open').click();});
if(/^[0-9a-f]{64}$/.test(session)) startSession(); else lockSession();

function findForOnboarding(existing){
  if(!state.running)return;
  $('onboard-help').textContent=existing
    ? 'Select a discovered camera to connect or recover access.'
    : 'Connect Ethernet to your local network. Select a camera below and enter its setup code if it is ready to pair.';
  action('Finding cameras',async()=>{
    await findCameras();
    if(!state.native)return;
    const saved=discovered.filter(c=>c.configured&&state.cameras.some(x=>x.name===c.configured));
    for(const c of saved){
      const name=c.configured;
      const b=button('Verify and watch '+cameraDisplay(name),()=>connectExisting(c),true);
      $('discover-list').append(b);
    }
    const candidates=discovered.filter(c=>!c.configured&&c.existing&&!c.available);
    if(existing&&saved.length===1&&candidates.length===0){
      renderState(await api('/api/reconnect',{name:saved[0].configured}));
      watchConfigured(saved[0].configured);
    }
  });
}
$('onboard-existing').addEventListener('click',()=>findForOnboarding(true));
$('onboard-ethernet').addEventListener('click',()=>findForOnboarding(false));
function renderCapabilities(){
 const c=state.onboarding||{};
 const kind=c.installation==='container'?'Container':c.installation==='native'?'Native Linux':'Installation unknown';
 const adapter=c.adapter==='present'?'Bluetooth adapter visible':c.adapter==='absent'?'No Bluetooth adapter detected':'Host Bluetooth availability unknown';
 $('capability-status').textContent=kind+' · '+adapter+' · '+(c.helper?'Bluetooth helper detected · disposable-network acceptance only':'Bluetooth helper not connected');
}
const cameraSvg='<svg viewBox="0 0 280 180" role="img" aria-label="Illustration of camera turning upside down"><defs><linearGradient id="guide-gold"><stop stop-color="#957b4e"/><stop offset=".45" stop-color="#e5d1a7"/><stop offset="1" stop-color="#a58b5e"/></linearGradient></defs><path d="M65 90 A75 75 0 0 1 215 90" fill="none" stroke="currentColor" stroke-dasharray="5 5" opacity=".45"/><path d="M207 80 L215 94 L224 80" fill="none" stroke="currentColor" stroke-width="2"/><g class="guide-camera"><rect x="110" y="23" width="60" height="134" rx="12" fill="url(#guide-gold)"/><rect x="127" y="31" width="26" height="118" rx="12" fill="#23272a"/><circle cx="140" cy="55" r="10" fill="#101820" stroke="#65717a"/><circle cx="140" cy="77" r="4" class="guide-led"/></g></svg>';
function makeGuide(target,steps){
 let i=0; const root=$(target);
 function draw(){const s=steps[i];root.replaceChildren();const frame=document.createElement('div');frame.className='guide-visual '+s[2]+(s[0].startsWith('Invert')||s[0].startsWith('Turn the camera')?' animate-invert':'');frame.innerHTML=cameraSvg.replaceAll('guide-gold','guide-gold-'+target);root.append(frame,text('small',`Step ${i+1} of ${steps.length}`,'subtle'),text('h2',s[0]),text('p',s[1]));const controls=document.createElement('div');controls.className='actions';const back=button('Back',()=>{i--;draw();});back.disabled=i===0;const next=button('Next',()=>{i++;draw();},true);next.disabled=i===steps.length-1;controls.append(back,next);root.append(controls);if(target==='wireless-guide'&&i===steps.length-1)root.append(button('Scan Bluetooth cameras',()=>wirelessScan(root),true));}
 draw();
}
const resetSteps=[['Invert the powered camera','Wait for the green indicator to flash.','invert green'],['Remove the microSD card','Wait for red flashing.','invert red'],['Reinsert the microSD card','Expect two groups of five rapid red flashes.','invert red'],['Keep power connected','Allow up to two minutes for the indicator to become green. Keep inverted for wireless setup.','invert green']];
const wirelessSteps=[['Disconnect Ethernet and start upright','Connect power. Wait for solid green to extinguish.','green'],['Turn the camera upside down','Wait for flashing green. Keep the camera inverted until provisioning completes.','invert green blink'],['Discover camera','Keep inverted. Scan for the Netatmo Bluetooth Classic service.','invert green blink']];
function wirelessScan(root){action('Scanning Bluetooth',async()=>{
 const result=await api('/api/bluetooth',{op:'scan'});
 root.replaceChildren();const frame=document.createElement('div');frame.className='guide-visual invert green blink';frame.innerHTML=cameraSvg.replaceAll('guide-gold','guide-gold-wireless');root.append(frame,text('h2','Select your inverted camera'));
 if(!result.cameras.length)root.append(text('p','No live camera found. Keep inverted or power cycle upright, wait for the light to go out, then invert.'));
 for(const c of result.cameras)root.append(button('Netatmo Welcome · '+c.address,()=>wirelessJoin(root,c.address),true));
 root.append(button('Scan again',()=>wirelessScan(root)));
 });}
function wirelessJoin(root,address){root.replaceChildren();const frame=document.createElement('div');frame.className='guide-visual invert green blink';frame.innerHTML=cameraSvg.replaceAll('guide-gold','guide-gold-wireless');root.append(frame,text('h2','Connect to a disposable Wi-Fi network'),text('p','Keep inverted. Confirm any Bluetooth authentication request on the host. Permanent Wi-Fi credentials are not supported in this acceptance build.'));
 const ssid=document.createElement('input');ssid.placeholder='Disposable test SSID';ssid.setAttribute('aria-label','Disposable test SSID');const password=document.createElement('input');password.type='password';password.autocomplete='off';password.placeholder='Disposable test password';password.setAttribute('aria-label','Disposable test password');const confirm=document.createElement('input');confirm.type='checkbox';const label=text('label','I confirm this is an isolated disposable test network.');label.prepend(confirm);
 root.append(ssid,password,label,button('Connect securely',()=>action('Provisioning camera',async()=>{if(!confirm.checked)throw new Error('Confirm disposable network first');const value=password.value;password.value='';await api('/api/bluetooth',{op:'join',address,ssid:ssid.value,password:value,disposable:true});root.replaceChildren(text('h2','Wi-Fi configured'),text('p','Return the camera upright. Finding cameras on the network…'));await findCameras();root.append(button('Find camera again',()=>action('Finding cameras',findCameras)));}),true),button('Back to scan',()=>wirelessScan(root)));}
$('onboard-bluetooth').addEventListener('click',()=>{const c=state.onboarding||{};const root=$('wireless-guide');root.hidden=false;makeGuide('wireless-guide',wirelessSteps);$('onboard-help').textContent=c.helper?'Bluetooth host helper detected.':'Start the restricted host Bluetooth helper before scanning. Ethernet remains optional.';});
$('onboard-usb').addEventListener('click',()=>{$('onboard-help').textContent='USB provisioning is not available in this build. The USB provisioning protocol has not been verified. No credentials will be requested.';});


function watchAll(){if(!state.running||!state.ports)return;stopPlayer();activePlayback={all:true};const cards=Array.from($('camera-grid').querySelectorAll('article[data-camera]'));state.cameras.forEach(cam=>{const card=cards.find(el=>el.dataset.camera===cam.name);if(!card)return;const f=document.createElement('iframe');f.className='p007-feed';f.title=cameraDisplay(cam.name);f.allow='autoplay; fullscreen';f.src='http://127.0.0.1:'+state.ports.api+'/stream.html?src='+encodeURIComponent(cam.name+((audioPreferences.get(cam.name)??cam.enhanced)?'_enhanced':'_local'))+'&mode=webrtc';card.append(f);});}
function offerBulk(items){if(state.native)return;const list=$('discover-list');const matches=items.filter(c=>c.existing&&!c.configured);if(!matches.length)return;const b=button('Connect and watch '+matches.length+' existing camera(s)',()=>action('Connecting existing cameras',async()=>{renderState(await api('/api/bulk-existing',{}));show('dashboard');try{await findCameras();}catch{log('Camera saved; automatic rediscovery failed.');}watchAll();}),true);list.prepend(b);}
$('watch-all').addEventListener('click',()=>{if(!busy)watchAll();});

function p008Sync(){
  const published=!!state.applePublished && !!state.appleRunning;
  $('p008-prepare').disabled=busy||!state.running||!state.cameras.length;
  $('p008-prepare').textContent=published?'Show camera setup codes':'Prepare all setup codes';
  $('p008-local').hidden=!state.applePublished;
  $('p008-local').disabled=busy||!state.appleRunning;
  $('p008-publish').disabled=busy||!state.appleRunning||!$('p008-confirm').checked||published;
  $('p008-confirm').disabled=busy;
  $('p008-publish-card').hidden=published||$('p008-codes').hidden;
  $('p008-scan-help').hidden=!published;
  $('p008-apple-status').textContent=published?'Apple Home pairing enabled on your network.':state.applePublished?'Apple Home accessory service is stopped.':'Prepare a private setup code for each camera.';
}
function p008Draw(codes){
  if(!Array.isArray(codes)||!codes.length)throw new Error('No setup codes returned');
  const grid=$('p008-codes');grid.replaceChildren();
  for(const item of codes){
    if(item.paired===true){const card=document.createElement('article');card.className='camera-card';card.append(text('h2',cameraDisplay(item.name)),text('p','Added to Apple Home'));grid.append(card);continue;}
    const n=item.width;if(!Number.isInteger(n)||n<21||n>177||!Array.isArray(item.pixels)||item.pixels.length!==n*n)throw new Error('Invalid QR data');
    const card=document.createElement('article');card.className='camera-card';
    const c=document.createElement('canvas'),scale=Math.max(2,Math.floor(240/(n+8)));c.width=c.height=(n+8)*scale;c.setAttribute('aria-label','Private Apple Home setup code');
    const ctx=c.getContext('2d');ctx.fillStyle='#fff';ctx.fillRect(0,0,c.width,c.height);ctx.fillStyle='#111';item.pixels.forEach((v,i)=>{if(v===true)ctx.fillRect((i%n+4)*scale,(Math.floor(i/n)+4)*scale,scale,scale);});
    const panel=document.createElement('details');panel.className='p009-qr';const summary=document.createElement('summary');summary.textContent='Show setup code';panel.append(summary,c,text('p',item.pin,'qr-pin'),text('small','Keep this setup code private.'));panel.addEventListener('toggle',()=>{if(panel.open)p009SingleQr(panel);summary.textContent=panel.open?'Hide setup code':'Show setup code';});card.append(text('h2',cameraDisplay(item.name)),panel);grid.append(card);
  }
  grid.hidden=false;p008Sync();
}
$('p008-confirm').addEventListener('change',p008Sync);
$('p008-prepare').addEventListener('click',()=>action('Preparing camera setup codes',async()=>{hideQr();const result=await api('/api/apple/all',{});await refresh();p008Draw(result.codes);}));
$('p008-publish').addEventListener('click',()=>action('Enabling Apple Home pairing',async()=>{if(!$('p008-confirm').checked)return;await api('/api/apple/publish',{});await refresh();p008Sync();}));
$('p008-local').addEventListener('click',()=>action('Returning Apple Home to local setup',async()=>{await api('/api/apple/local',{});hideQr();await refresh();p008Sync();}));

function p009SingleQr(active){for(const panel of document.querySelectorAll('#p008-codes details.p009-qr')){if(panel!==active)panel.open=false;}}

// P010: bounded browser-session diagnostics, only server allowlisted fields.
const p010History=[], p010Events=[];
let p010Sampling=false;
function p010Event(name, result){p010Events.push({time:new Date().toISOString(),camera:name,monitoringLight:result});if(p010Events.length>60)p010Events.shift();}
function p010Light(cam){
  const box=document.createElement('div'), label=document.createElement('label'), toggle=document.createElement('input'), hint=document.createElement('small');
  toggle.type='checkbox';toggle.setAttribute('role','switch');label.className='consent p011-switch';label.append(document.createTextNode('Monitoring light'),toggle);hint.setAttribute('aria-live','polite');box.append(label,hint);
  let working=false, known=null;
  // Never leave the switch permanently disabled: a failed read leaves it usable and retryable.
  async function load(enabled){
    if(working)return;working=true;toggle.disabled=true;hint.textContent=enabled===undefined?'Reading camera…':'Waiting for camera…';
    try{
      const r=await api('/api/light',{name:cam.name,...(enabled===undefined?{}:{enabled})});
      if(typeof r.enabled!=='boolean')throw new Error('Camera state unavailable');
      known=r.enabled;toggle.checked=known;hint.textContent=known?'On (confirmed by camera)':'Off (confirmed by camera)';p010Event(cam.name,known?'on':'off');
    }catch(e){
      if(known!==null)toggle.checked=known;
      hint.textContent='Camera did not answer. Tap again to retry.';p010Event(cam.name,'unavailable');
    }finally{working=false;toggle.disabled=false;}
  }
  toggle.addEventListener('change',()=>load(toggle.checked));
  // Read the real state once the card is on screen, independent of the details element.
  setTimeout(()=>load(),400);
  return box;
}
function p010Report(){return JSON.stringify({samples:p010History,monitoringLightEvents:p010Events},null,2);}
async function p010Sample(){if(p010Sampling||busy||!/^[0-9a-f]{64}$/.test(session))return;p010Sampling=true;try{const sample=await api('/api/diagnostics');p010History.push({time:new Date().toISOString(),...sample});}catch{p010History.push({time:new Date().toISOString(),error:'Local diagnostics unavailable'});}finally{if(p010History.length>120)p010History.shift();$('diagnostics-output').textContent=p010Report();p010Sampling=false;}}
$('refresh-diagnostics').addEventListener('click',p010Sample);
$('copy-diagnostics').addEventListener('click',async()=>{try{await navigator.clipboard.writeText(p010Report());notice('Diagnostics copied.');}catch{const range=document.createRange();range.selectNodeContents($('diagnostics-output'));const selection=window.getSelection();selection.removeAllRanges();selection.addRange(range);notice('Diagnostics selected. Press Ctrl+C to copy.');}});
$('copy-log').addEventListener('click',async()=>{const safe=$('log').textContent.replace(/(?:[a-z][a-z0-9+.-]*:\/\/)[^\s]+/gi,'[redacted URL]').replace(/\b[0-9a-f]{32,}\b/gi,'[redacted key]');try{await navigator.clipboard.writeText(safe);notice('Log copied.');}catch{notice('Clipboard unavailable.',true);}});
setInterval(p010Sample,30000);
