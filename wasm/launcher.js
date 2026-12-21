'use strict';
const $=id=>document.getElementById(id), canvas=$('canvas'), files=new Map();
const required=['LEGACY.PAK','OPENSD2.PAK','GFXHD.PAK','DUNE.PAK','SCENARIO.PAK','MENTAT.PAK','VOC.PAK','MERC.PAK','FINALE.PAK','INTRO.PAK','INTROVOC.PAK','SOUND.PAK','ENGLISH.PAK','HARK.PAK','ATRE.PAK','ORDOS.PAK'];
let moduleInstance, running=false, logLines=[];
function log(s){logLines.push(String(s));if(logLines.length>250)logLines.shift();$('log').textContent=logLines.join('\n');if(!$('playError').hidden)$('playError').textContent=logLines.slice(-12).join('\n')}
function accept(name, bytes){
  name=name.replace(/\\/g,'/'); const base=name.split('/').pop(), low=base.toLowerCase();
  if(low.endsWith('.pak')) files.set(base.toUpperCase(),bytes);
  else if(low==='korean.ko.po') files.set('locale/Korean.ko.po',bytes);
  else if(/^[-a-z.]+\.(po)$/i.test(base)) files.set('locale/'+base,bytes);
  else if(low==='desertkr.otf') files.set('DesertKR.otf',bytes);
  else if(low==='philosopher-bold.ttf') files.set('Philosopher-Bold.ttf',bytes);
  else if(/\/maps\//i.test('/'+name)&&low.endsWith('.ini')){
    const rel=name.match(/(?:^|\/)maps\/(.*)$/i)[1];
    if(!rel.split('/').includes('..'))files.set('maps/'+rel,bytes);
  }
}
$('files').addEventListener('change',async e=>{
  $('start').disabled=true; files.clear();$('status').textContent='파일을 읽는 중…';
  try {
    for(const f of e.target.files){
      if(f.size>150*1024*1024)throw new Error('150MB보다 작은 게임 데이터 ZIP을 선택하세요.');
      const bytes=new Uint8Array(await f.arrayBuffer());
      if(f.name.toLowerCase().endsWith('.zip')){
        const archive=fflate.unzipSync(bytes,{filter:f=>/\.(pak|po|otf|ttf|ini)$/i.test(f.name)&&f.originalSize<32*1024*1024});
        for(const [name,data] of Object.entries(archive))accept(name,data);
      }else accept(f.name,bytes);
    }
    const missing=required.filter(n=>!files.has(n));
    if(!files.has('locale/Korean.ko.po'))missing.push('Korean.ko.po');
    if(!files.has('DesertKR.otf'))missing.push('DesertKR.otf');
    $('status').textContent=missing.length?'누락: '+missing.join(', '):files.size+'개 파일 확인 · 실행 가능';
    $('start').disabled=missing.length>0;
  }catch(err){$('status').textContent=err.message;log(err.stack||err)}
});
const encoder=new TextEncoder();
$('start').onclick=async()=>{
  if(running)return;running=true;$('start').disabled=true;$('status').textContent='게임 엔진을 로딩하는 중…';
  try{
    moduleInstance=await createDuneModule({canvas,noInitialRun:true,print:log,printErr:log,onAbort:s=>{log('엔진 종료: '+s);$('playError').hidden=false;$('playError').textContent=logLines.slice(-12).join('\n')}});
    const FS=moduleInstance.FS;
    FS.mkdirTree('/game/locale');FS.mkdirTree('/game/maps');FS.mkdirTree('/persistent/dunelegacy/data');
    for(const [name,data] of files){
      const dest='/game/'+name;FS.mkdirTree(dest.slice(0,dest.lastIndexOf('/')));FS.writeFile(dest,data);
    }
    FS.writeFile('/persistent/dunelegacy/Dune Legacy.ini',encoder.encode('[General]\nLanguage = ko\nPlay Intro = '+($('intro').checked?'true':'false')+'\nPlayer Name = Player\nScroll Speed = 50\nShow Tutorial Hints = true\n[Video]\nWidth = 640\nHeight = 480\nPhysical Width = 640\nPhysical Height = 480\nFullscreen = false\nFrameLimit = true\nRenderer = default\nTypeface = DesertKR.otf\nPreferred Zoom Level = 0\nScaler = ScaleNN\n[Audio]\nMusic Type = adl\nPlay Music = true\nPlay SFX = true\n[Game Options]\nGame Speed = 16\n'));
    files.clear();
    document.body.classList.add('playing');fitViewport();canvas.focus();
    moduleInstance.callMain(['--showlog','--window']);
  }catch(err){log(err.stack||err);$('status').textContent='실행 오류: '+err.message;$('playError').hidden=false;$('playError').textContent=logLines.slice(-12).join('\n');running=false;$('start').disabled=false}
};
let ctrl=false,right=false;
function sendKey(key,code=key,kc=0){
  canvas.focus();
  const opts={key,code,bubbles:true,cancelable:true,ctrlKey:ctrl,keyCode:kc,which:kc};
  canvas.dispatchEvent(new KeyboardEvent('keydown',opts));
  setTimeout(()=>canvas.dispatchEvent(new KeyboardEvent('keyup',opts)),75);
}
const keys={Escape:27,Enter:13,F7:118};
for(const btn of document.querySelectorAll('[data-key]'))btn.onclick=()=>sendKey(btn.dataset.key,btn.dataset.key,keys[btn.dataset.key]);
for(let n=1;n<=9;n++){const b=document.createElement('button');b.textContent=n;b.onclick=()=>sendKey(String(n),'Digit'+n,48+n);$('groups').append(b)}
$('ctrl').onclick=()=>{ctrl=!ctrl;$('ctrl').setAttribute('aria-pressed',String(ctrl));canvas.dispatchEvent(new KeyboardEvent(ctrl?'keydown':'keyup',{key:'Control',code:'ControlLeft',keyCode:17,which:17,ctrlKey:ctrl,bubbles:true}))};
$('right').onclick=()=>{right=!right;$('right').setAttribute('aria-pressed',String(right))};
canvas.addEventListener('touchstart',e=>{
  if(!right)return;const t=e.changedTouches[0];e.preventDefault();e.stopImmediatePropagation();
  const opt={clientX:t.clientX,clientY:t.clientY,button:2,buttons:2,bubbles:true,cancelable:true};
  canvas.dispatchEvent(new MouseEvent('mousemove',opt));canvas.dispatchEvent(new MouseEvent('mousedown',opt));
  canvas.dispatchEvent(new MouseEvent('mouseup',{...opt,buttons:0}));right=false;$('right').setAttribute('aria-pressed','false');
},{capture:true,passive:false});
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
