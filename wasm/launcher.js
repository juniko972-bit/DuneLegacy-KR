'use strict';
const $=id=>document.getElementById(id), canvas=$('canvas'), files=new Map();
const required=['LEGACY.PAK','OPENSD2.PAK','GFXHD.PAK','DUNE.PAK','SCENARIO.PAK','MENTAT.PAK','VOC.PAK','MERC.PAK','FINALE.PAK','INTRO.PAK','INTROVOC.PAK','SOUND.PAK','ENGLISH.PAK','HARK.PAK','ATRE.PAK','ORDOS.PAK'];
let moduleInstance, running=false, logLines=[];
const SAVE_ROOT='/persistent/dunelegacy';
let dbPromise, saveInFlight=false, lastSaveSignature='', saveTimer, selecting=false, selectedOnce=false, restoreAssetsDone=false, savesReady=false, saveToast;
function database(){
  if(!dbPromise)dbPromise=new Promise((resolve,reject)=>{
    if(!window.indexedDB){reject(new Error('이 브라우저는 로컬 저장소를 지원하지 않습니다.'));return}
    const request=indexedDB.open('dunelegacy-kr-local-v1',1);
    request.onupgradeneeded=()=>request.result.createObjectStore('data');
    request.onsuccess=()=>resolve(request.result);request.onerror=()=>reject(request.error);
    request.onblocked=()=>reject(new Error('저장소가 다른 창에서 사용 중입니다.'));
  });
  return dbPromise;
}
async function readLocal(key){
  const db=await database();
  return new Promise((resolve,reject)=>{const tx=db.transaction('data','readonly'),req=tx.objectStore('data').get(key);req.onsuccess=()=>resolve(req.result);req.onerror=()=>reject(req.error)});
}
async function writeLocal(key,value){
  const db=await database();
  return new Promise((resolve,reject)=>{const tx=db.transaction('data','readwrite');tx.objectStore('data').put(value,key);tx.oncomplete=resolve;tx.onerror=tx.onabort=()=>reject(tx.error||new Error('저장 취소'))});
}
function storageStatus(s){$('storageStatus').textContent=s;$('saveStatus').textContent=s;clearTimeout(saveToast);saveToast=setTimeout(()=>$('saveStatus').textContent='',3000)}
function showReady(){
  const missing=required.filter(n=>!files.has(n));
  if(!files.has('locale/Korean.ko.po'))missing.push('Korean.ko.po');
  if(!files.has('DesertKR.otf'))missing.push('DesertKR.otf');
  $('status').textContent=missing.length?'누락: '+missing.join(', '):files.size+'개 파일 확인 · 실행 가능';
  $('start').disabled=missing.length>0||!restoreAssetsDone;
}
(async()=>{
  try{
    const saved=await readLocal('assets');
    if(!selectedOnce&&saved&&Array.isArray(saved.entries)){
      for(const [name,bytes] of saved.entries)accept(name,bytes);
      $('remember').checked=true;
      storageStatus('기기에 저장된 게임 파일을 불러왔습니다.');
    }
  }catch(e){storageStatus('기기 저장소 접근 불가');log(e.message)}
  finally{restoreAssetsDone=true;if(!selecting&&files.size)showReady();}
})();
function walkSave(FS,path,out=[]){
  for(const name of FS.readdir(path).sort()){
    if(name==='.'||name==='..')continue;
    const full=path+'/'+name, st=FS.stat(full);
    if(FS.isDir(st.mode))walkSave(FS,full,out);
    else if(FS.isFile(st.mode))out.push({path:full.slice(SAVE_ROOT.length+1),size:st.size,mtime:+st.mtime});
  }
  return out;
}
function safeSavePath(path){
  return typeof path==='string'&&path.length>0&&!path.startsWith('/')&&!path.includes('\\')&&path.split('/').every(p=>p&&p!=='.'&&p!=='..');
}
async function restoreSaves(FS){
  try{
    const saved=await readLocal('saves');
    if(saved&&Array.isArray(saved.entries)){
      for(const [path,bytes] of saved.entries){
        if(!safeSavePath(path))continue;
        const full=SAVE_ROOT+'/'+path;FS.mkdirTree(full.slice(0,full.lastIndexOf('/')));FS.writeFile(full,bytes);
      }
      storageStatus('기존 저장 파일 불러오기 완료');
      log('Restored local files: '+saved.entries.length);
    }
    savesReady=true;
  }catch(e){storageStatus('기존 저장 파일 읽기 실패 · 덮어쓰기 방지');log('Save restore: '+e.message)}
}
async function persistSaves(force=false){
  if(!moduleInstance||!running||saveInFlight||!savesReady)return;
  saveInFlight=true;
  try{
    const FS=moduleInstance.FS, listing=walkSave(FS,SAVE_ROOT);
    const signature=JSON.stringify(listing);
    if(!force&&signature===lastSaveSignature)return;
    if(listing.reduce((n,item)=>n+item.size,0)>64*1024*1024)throw new Error('저장 파일이 64MB를 초과했습니다.');
    const entries=listing.map(item=>[item.path,FS.readFile(SAVE_ROOT+'/'+item.path)]);
    await writeLocal('saves',{entries,updated:Date.now()});
    lastSaveSignature=signature;
    storageStatus('기기 저장 완료 · '+new Date().toLocaleTimeString('ko-KR',{hour:'2-digit',minute:'2-digit',second:'2-digit'}));
  }catch(e){storageStatus('기기 저장 실패 · 로그 확인');log('Save persist: '+e.message)}
  finally{saveInFlight=false}
}

function log(s){logLines.push(String(s));if(logLines.length>250)logLines.shift();$('log').textContent=logLines.join('\n');if(!$('playError').hidden)$('playError').textContent=logLines.slice(-12).join('\n')}
function accept(name, bytes){
  name=name.replace(/\\/g,'/'); const base=name.split('/').pop(), low=base.toLowerCase();
  if(low.endsWith('.pak')&&safeSavePath(base)) files.set(base.toUpperCase(),bytes);
  else if(low==='korean.ko.po') files.set('locale/Korean.ko.po',bytes);
  else if(/^[-a-z.]+\.(po)$/i.test(base)) files.set('locale/'+base,bytes);
  else if(low==='desertkr.otf') files.set('DesertKR.otf',bytes);
  else if(low==='philosopher-bold.ttf') files.set('Philosopher-Bold.ttf',bytes);
  else if(/\/maps\//i.test('/'+name)&&low.endsWith('.ini')){
    const rel=name.match(/(?:^|\/)maps\/(.*)$/i)[1];
    if(safeSavePath(rel))files.set('maps/'+rel,bytes);
  }
}
$('files').addEventListener('change',async e=>{
  selectedOnce=true;selecting=true;$('start').disabled=true; files.clear();$('status').textContent='파일을 읽는 중…';
  try {
    for(const f of e.target.files){
      if(f.size>150*1024*1024)throw new Error('150MB보다 작은 게임 데이터 ZIP을 선택하세요.');
      const bytes=new Uint8Array(await f.arrayBuffer());
      if(f.name.toLowerCase().endsWith('.zip')){
        const archive=fflate.unzipSync(bytes,{filter:f=>/\.(pak|po|otf|ttf|ini)$/i.test(f.name)&&f.originalSize<32*1024*1024});
        for(const [name,data] of Object.entries(archive))accept(name,data);
      }else accept(f.name,bytes);
    }
    showReady();
  }catch(err){files.clear();$('status').textContent=err.message;log(err.stack||err)}
  finally{selecting=false;if(restoreAssetsDone&&files.size)showReady()}
});
const encoder=new TextEncoder();
$('start').onclick=async()=>{
  if(running||$('start').disabled||selecting)return;running=true;$('start').disabled=true;$('status').textContent='게임 엔진을 로딩하는 중…';
  try{
    if($('remember').checked){
      try{await writeLocal('assets',{entries:[...files],updated:Date.now()});storageStatus('게임 파일을 기기에 보관했습니다.')}
      catch(e){storageStatus('게임 파일 보관 실패 · 계속 실행합니다.');log(e.message)}
    }else{
      try{await writeLocal('assets',null)}catch(e){log(e.message)}
    }
    moduleInstance=await createDuneModule({canvas,noInitialRun:true,print:log,printErr:log,onAbort:s=>{log('엔진 종료: '+s);$('playError').hidden=false;$('playError').textContent=logLines.slice(-12).join('\n')}});
    const FS=moduleInstance.FS;
    FS.mkdirTree('/game/locale');FS.mkdirTree('/game/maps');FS.mkdirTree('/persistent/dunelegacy/data');
    await restoreSaves(FS);
    for(const [name,data] of files){
      const dest='/game/'+name;FS.mkdirTree(dest.slice(0,dest.lastIndexOf('/')));FS.writeFile(dest,data);
    }
    const configPath=SAVE_ROOT+'/Dune Legacy.ini';
    const defaultIni='[General]\nLanguage = ko\nPlay Intro = '+($('intro').checked?'true':'false')+'\nPlayer Name = Player\nScroll Speed = 50\nShow Tutorial Hints = true\n[Video]\nWidth = 640\nHeight = 480\nPhysical Width = 640\nPhysical Height = 480\nFullscreen = false\nFrameLimit = true\nRenderer = default\nTypeface = DesertKR.otf\nPreferred Zoom Level = 0\nScaler = ScaleNN\n[Audio]\nMusic Type = adl\nPlay Music = true\nPlay SFX = true\n[Game Options]\nGame Speed = 16\n';
    let ini=defaultIni;
    try{ini=FS.readFile(configPath,{encoding:'utf8'});if(!ini.includes('[General]'))ini=defaultIni}catch{}
    if(/^Play Intro\s*=/mi.test(ini))ini=ini.replace(/^Play Intro\s*=.*$/mi,'Play Intro = '+($('intro').checked?'true':'false'));
    else ini=ini.replace('[General]','[General]\nPlay Intro = '+($('intro').checked?'true':'false'));
    if(/^Language\s*=/mi.test(ini))ini=ini.replace(/^Language\s*=.*$/mi,'Language = ko');
    FS.writeFile(configPath,encoder.encode(ini));
    saveTimer=setInterval(()=>persistSaves(),2000);
    document.body.classList.add('playing');fitViewport();canvas.focus();
    moduleInstance.callMain(['--showlog','--window']);
    files.clear();
  }catch(err){log(err.stack||err);$('status').textContent='실행 오류: '+err.message;$('playError').hidden=false;$('playError').textContent=logLines.slice(-12).join('\n');clearInterval(saveTimer);running=false;document.body.classList.remove('playing');$('start').disabled=false}
};
let ctrl=false,right=false;
$('saveNow').onclick=()=>persistSaves(true);
window.addEventListener('pagehide',()=>persistSaves(true));
document.addEventListener('visibilitychange',()=>{if(document.hidden)persistSaves(true)});
function sendKey(key,code=key,kc=0){
  canvas.focus();
  const opts={key,code,bubbles:true,cancelable:true,ctrlKey:ctrl,keyCode:kc,which:kc};
  canvas.dispatchEvent(new KeyboardEvent('keydown',opts));
  setTimeout(()=>canvas.dispatchEvent(new KeyboardEvent('keyup',opts)),75);
}
const keys={Escape:27,Enter:13,F7:118,F8:119,F9:120};
for(const btn of document.querySelectorAll('[data-key]'))btn.onclick=()=>sendKey(btn.dataset.key,btn.dataset.key,keys[btn.dataset.key]);
for(let n=1;n<=9;n++){const b=document.createElement('button');b.textContent=n;b.onclick=()=>sendKey(String(n),'Digit'+n,48+n);$('groups').append(b)}
$('ctrl').onclick=()=>{ctrl=!ctrl;$('ctrl').setAttribute('aria-pressed',String(ctrl));canvas.dispatchEvent(new KeyboardEvent(ctrl?'keydown':'keyup',{key:'Control',code:'ControlLeft',keyCode:17,which:17,ctrlKey:ctrl,bubbles:true}))};
$('right').onclick=()=>{right=!right;$('right').setAttribute('aria-pressed',String(right))};
// Delay a single touch briefly to distinguish a tap/drag from a two-finger pinch.
let activeTouch=null,touchButton=0,lastTouch=null,firstTouch=null,touchTimer=0,mousePressed=false;
let pinch=false,pinchDistance=0,pinchChangedAt=0;
function mouseTouch(type,t,button,buttons){
  const r=canvas.getBoundingClientRect();
  const x=Math.max(r.left,Math.min(r.right-1,t.clientX)),y=Math.max(r.top,Math.min(r.bottom-1,t.clientY));
  canvas.dispatchEvent(new MouseEvent(type,{clientX:x,clientY:y,button,buttons,bubbles:true,cancelable:true}));
}
function startPress(){
  clearTimeout(touchTimer);
  if(activeTouch===null||mousePressed||pinch||!firstTouch)return;
  mouseTouch('mousemove',firstTouch,0,0);
  mouseTouch('mousedown',firstTouch,touchButton,touchButton===2?2:1);
  mousePressed=true;
}
function resetTouch(){
  clearTimeout(touchTimer);
  activeTouch=null;lastTouch=null;firstTouch=null;mousePressed=false;
}
function cancelTouch(){
  if(mousePressed&&lastTouch)mouseTouch('mouseup',lastTouch,touchButton,0);
  resetTouch();pinch=false;pinchDistance=0;
}
function stopTouch(e){e.preventDefault();e.stopImmediatePropagation();}
function distance(touches){return Math.hypot(touches[0].clientX-touches[1].clientX,touches[0].clientY-touches[1].clientY)}
function zoomMap(delta){const key=delta>0?'F9':'F8';sendKey(key,key,keys[key])}
canvas.addEventListener('touchstart',e=>{
  stopTouch(e);
  if(pinch)return;
  if(e.touches.length>=2&&!mousePressed){
    resetTouch();pinch=true;pinchDistance=distance(e.touches);pinchChangedAt=0;return;
  }
  if(activeTouch!==null)return;
  const t=e.changedTouches[0];activeTouch=t.identifier;firstTouch=lastTouch=t;
  touchButton=right?2:0;canvas.focus();
  touchTimer=setTimeout(startPress,120);
},{capture:true,passive:false});
canvas.addEventListener('touchmove',e=>{
  stopTouch(e);
  if(pinch){
    if(e.touches.length<2)return;
    const d=distance(e.touches);
    if(d>0&&pinchDistance>0&&performance.now()-pinchChangedAt>=140){
      const ratio=d/pinchDistance;
      if(ratio>=1.22||ratio<=1/1.22){zoomMap(ratio>1?1:-1);pinchDistance=d;pinchChangedAt=performance.now()}
    }
    return;
  }
  const t=Array.from(e.changedTouches).find(t=>t.identifier===activeTouch);
  if(!t)return;lastTouch=t;
  if(!mousePressed&&Math.hypot(t.clientX-firstTouch.clientX,t.clientY-firstTouch.clientY)>5)startPress();
  if(mousePressed)mouseTouch('mousemove',t,0,touchButton===2?2:1);
},{capture:true,passive:false});
for(const type of ['touchend','touchcancel'])canvas.addEventListener(type,e=>{
  stopTouch(e);
  if(pinch){if(!e.touches.length){pinch=false;pinchDistance=0}return}
  const t=Array.from(e.changedTouches).find(t=>t.identifier===activeTouch);
  if(!t)return;lastTouch=t;
  if(type==='touchend'&&!mousePressed)startPress();
  if(mousePressed)mouseTouch('mouseup',t,touchButton,0);
  resetTouch();
  if(touchButton===2){right=false;$('right').setAttribute('aria-pressed','false')}
},{capture:true,passive:false});
// Ordinary wheel is handled by the engine: battlefield zoom, sidebar scroll.
// Ctrl+wheel remains a zoom shortcut. Suppress browser middle-click autoscroll.
canvas.addEventListener('mousedown',e=>{if(e.button===1)e.preventDefault()},{capture:true});
canvas.addEventListener('auxclick',e=>{if(e.button===1)e.preventDefault()},{capture:true});
canvas.addEventListener('pointerdown',e=>{if(e.pointerType==='mouse'&&e.button===1)try{canvas.setPointerCapture(e.pointerId)}catch{}},{capture:true});
let wheelAt=0;
canvas.addEventListener('wheel',e=>{
  if(!e.ctrlKey)return;
  e.preventDefault();e.stopImmediatePropagation();
  if(e.deltaY&&performance.now()-wheelAt>=140){wheelAt=performance.now();zoomMap(e.deltaY<0?1:-1)}
},{capture:true,passive:false});
// Hold arrow buttons for map scrolling; release on cancellation/backgrounding.
const heldArrows=new Map(), arrowCodes={ArrowUp:38,ArrowLeft:37,ArrowDown:40,ArrowRight:39};
function arrowEvent(key,down){
  canvas.dispatchEvent(new KeyboardEvent(down?'keydown':'keyup',{key,code:key,keyCode:arrowCodes[key],which:arrowCodes[key],bubbles:true,cancelable:true}));
}
function releaseArrows(){for(const key of heldArrows.values())arrowEvent(key,false);heldArrows.clear();cancelTouch()}
for(const btn of document.querySelectorAll('[data-arrow]')){
  btn.addEventListener('pointerdown',e=>{e.preventDefault();canvas.focus();btn.setPointerCapture(e.pointerId);const key=btn.dataset.arrow;heldArrows.set(e.pointerId,key);arrowEvent(key,true)});
  const release=e=>{const key=heldArrows.get(e.pointerId);if(key){arrowEvent(key,false);heldArrows.delete(e.pointerId)}};
  btn.addEventListener('pointerup',release);btn.addEventListener('pointercancel',release);btn.addEventListener('lostpointercapture',release);
}
window.addEventListener('blur',releaseArrows);
document.addEventListener('visibilitychange',()=>{if(document.hidden)releaseArrows()});
$('move').onclick=()=>{$('dpad').hidden=!$('dpad').hidden;$('move').setAttribute('aria-pressed',String(!$('dpad').hidden));if($('dpad').hidden)releaseArrows()};
// Let CSS scale pixels only. Do not change the SDL render resolution.
const play=$('play'), stage=$('stage'), frame=$('frame');
function fitFrame(){
  if(!document.body.classList.contains('playing'))return;
  const w=stage.clientWidth,h=stage.clientHeight;
  if(w<1||h<1)return;
  const cw=640,ch=480;
  const scale=Math.min(w/cw,h/ch);
  frame.style.setProperty('--game-w',Math.floor(cw*scale)+'px');
  frame.style.setProperty('--game-h',Math.floor(ch*scale)+'px');
}
function fitViewport(){
  if(!document.body.classList.contains('playing'))return;
  const vp=window.visualViewport;
  play.style.setProperty('--view-w',Math.floor(vp?vp.width:window.innerWidth)+'px');
  play.style.setProperty('--view-h',Math.floor(vp?vp.height:window.innerHeight)+'px');
  fitFrame();
}
window.addEventListener('resize',fitViewport);
window.addEventListener('orientationchange',()=>{fitViewport();setTimeout(fitViewport,250);setTimeout(fitViewport,600)});
if(window.visualViewport)window.visualViewport.addEventListener('resize',fitViewport);
if(window.ResizeObserver)new ResizeObserver(fitFrame).observe(stage);
let lastBacking='';
new MutationObserver(()=>{
  const now=canvas.width+'x'+canvas.height;
  if(now!==lastBacking){lastBacking=now;log('Canvas framebuffer: '+now);}
  fitFrame();
}).observe(canvas,{attributes:true,attributeFilter:['width','height']});
function setImmersive(enabled){
  play.classList.toggle('immersive',enabled);
  fitViewport();
}
$('full').onclick=async()=>{
  if(document.fullscreenElement||document.webkitFullscreenElement){
    const exit=document.exitFullscreen||document.webkitExitFullscreen;
    if(exit)try{await exit.call(document)}catch(e){log(e.message)}
    setImmersive(false);return;
  }
  // iOS browsers may deny element fullscreen. The CSS mode still expands
  // the full game frame within the usable viewport and hides the toolbar.
  setImmersive(true);
  const request=play.requestFullscreen||play.webkitRequestFullscreen;
  if(request)try{await request.call(play)}catch(e){log('브라우저 전체화면 미지원: 화면 맞춤 모드 사용')}
};
$('restoreControls').onclick=async()=>{
  const exit=document.exitFullscreen||document.webkitExitFullscreen;
  if((document.fullscreenElement||document.webkitFullscreenElement)&&exit)try{await exit.call(document)}catch(e){log(e.message)}
  setImmersive(false);canvas.focus();
};
function onFullscreenChange(){
  if(!document.fullscreenElement&&!document.webkitFullscreenElement)setImmersive(false);
  fitViewport();
}
document.addEventListener('fullscreenchange',onFullscreenChange);
document.addEventListener('webkitfullscreenchange',onFullscreenChange);
$('logs').onclick=()=>{$('playError').hidden=!$('playError').hidden;$('playError').textContent=logLines.slice(-12).join('\n')};
