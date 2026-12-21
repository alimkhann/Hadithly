import {makeOptics} from './optics.js?v=rail-lift-1';
import {createDockInk,dockArtwork} from './dock-glyphs.js?v=legal-pill-1';
import {pulse} from './tactile.js?v=route-settle-1';
import {focusGlassEdge,isTabFocus} from './glass-edge.js?v=3';
import './soundscape.js?v=cold-intro-1';
import './canyon-background.js?v=home-paced-1';

const dock=document.querySelector('.dock');
const lens=dock.querySelector('.dock-lens');
const links=[...dock.querySelectorAll('a')];
const focusPills=new Map(links.map(link=>{
  const pill=document.createElement('i');
  pill.className='dock-focus-pill';
  pill.setAttribute('aria-hidden','true');
  link.append(pill);
  return [link,pill];
}));
const island=dock.closest('.island');
const audio=island.querySelector('.home-sound');
const motion=island.querySelector('.canyon-motion-toggle');
const artwork=dockArtwork(links);
const glass=makeOptics({bar:dock,lens,artwork});
const glyphInk=createDockInk(dock,links,lens,artwork);
const reduced=matchMedia('(prefers-reduced-motion:reduce)');
const flat=matchMedia('(prefers-reduced-transparency:reduce), (forced-colors:active)');
const clamp=(a,min,max)=>Math.min(max,Math.max(a,min));
const pageIndex=()=>links.findIndex(a=>dock.dataset.routeTarget!==undefined
  ?a.dataset.route===dock.dataset.routeTarget:a.getAttribute('aria-current')==='page');
let points=[],pos=0,v=0,goal=0,press=0,pressureV=0;
let deformation=0,rate=0,selection=pageIndex();
let presence=selection>=0?1:0;
const lensTarget=()=>selection>=0||drag?1:0;
dock.setAttribute('data-lens-motion','');
let drag=null,moving=0,last=0,suppress=0,preview=selection,holdUntil=0;
const quiet=()=>reduced.matches||flat.matches;
function step(x,dx,target,k,damping,dt) {
  const c=2*Math.sqrt(k)*damping;
  const sub=Math.ceil(dt/.006);
  for(let i=0;i<sub;i++){
    dx+=(k*(target-x)-c*dx)*dt/sub;
    x+=dx*dt/sub;
  }
  return [x,dx];
}
function measure(){
  points=links.map(el=>el.offsetTop-links[0].offsetTop);
  if(lens.offsetWidth&&lens.offsetHeight){
    dock.style.setProperty('--dock-focus-width',lens.offsetWidth+'px');
    dock.style.setProperty('--dock-focus-height',lens.offsetHeight+'px');
  }
  glyphInk.measure();
  if(!drag&&selection>=0)pos=goal=points[selection];
  paint();
}
function updatePreview(i){
  preview=i;
  links.forEach((a,n)=>{a.toggleAttribute('data-under',i===n);});
}
function paint(){
  const lift=clamp(press,0,1.11);
  const glide=v;
  dock.style.scale=lift?`${1+lift*.13} ${1+lift*.06}`:'';
  const size=.82+.18*presence;
  const x=size*(1+lift*.367-deformation*.68);
  const y=size*(1+lift*.18+deformation);
  lens.style.transform='translate3d(0,'+pos+'px,0) scale('+x+','+y+')';
  lens.hidden=presence===0;
  lens.style.opacity=presence;
  glyphInk.paint(pos,x,y,presence);
  glass.render(lift,clamp(glide*.0033,-5.9,5.9));

}
function tick(ts){
  const dt=last?clamp((ts-last)/1000,.001,.034):.012;
  last=ts;moving=0;
  const held=drag||ts<holdUntil?1:0;
  const target=lensTarget();
  presence=quiet()?target:target+(presence-target)*Math.exp(-dt*(target?23:19));
  if(Math.abs(presence-target)<.002)presence=target;
  if(quiet()){
    pos=goal;v=press=pressureV=deformation=rate=0;
  }else{
    [pos,v]=step(pos,v,goal,drag?.tracking?2700:370,drag?.tracking ? .88 : .79,dt);
    const strain=Math.min(.205,Math.abs(v)*.00025);
    [deformation,rate]=step(deformation,rate,strain,694,.267,dt);
    [press,pressureV]=step(press,pressureV,held,858,.69,dt);

  }
  if(!quiet()&&(ts<holdUntil||Math.abs(v)>.19||Math.abs(goal-pos)>.075||
     Math.abs(press-held)>.002||Math.abs(pressureV)>.04||
     Math.abs(deformation)>.001||Math.abs(rate)>.021||presence!==target))schedule();
  else {
    last=0;pos=goal;v=pressureV=0;press=quiet()?0:held;deformation=rate=0;
  }
  paint();
}
function schedule(){if(!moving)moving=requestAnimationFrame(tick);}
function settle(keyboard=false){
  selection=pageIndex();
  if(drag)return;
  updatePreview(selection);
  if(selection<0){goal=pos;v=0;}
  else{
    goal=points[selection]||0;
    if(keyboard||quiet()||presence<.12){v=0;pos=goal;}
  }
  schedule();
}
const unit=(r,x,y)=>[clamp((x-r.left)/r.width,0,1),clamp((y-r.top)/r.height,0,1)];
function hit(raw){return clamp(Math.round(raw/(points[1]||44)),0,links.length-1);}
dock.addEventListener('pointerdown',event=>{
  const link=event.target.closest('a');
  if(drag||!event.isPrimary||event.button!==0||event.metaKey||event.ctrlKey||event.altKey||event.shiftKey)return;
  suppress=0;holdUntil=performance.now()+97;
  const box=dock.getBoundingClientRect();
  const idx=link?links.indexOf(link):hit(event.clientY-box.top-links[0].offsetHeight/2);
  const now=performance.now();
  drag={id:event.pointerId,x:event.clientX,y:event.clientY,lastY:event.clientY,time:now,speed:0,
    tracking:false,origin:idx===selection?pos:points[idx],box};
  goal=drag.origin;
  if(presence<.12){pos=goal;v=0;}
  if(!quiet())rate-=1.65;
  dock.dataset.pressed='';
  glass.press(lens,...unit(box,event.clientX,event.clientY),1);
  updatePreview(idx);
  schedule();
});
dock.addEventListener('dragstart',e=>e.preventDefault());
window.addEventListener('pointermove',e=>{
  if(!drag||drag.id!==e.pointerId)return;
  const dy=e.clientY-drag.y;
  if(!drag.tracking){
    if(Math.abs(dy)<5)return;
    drag.tracking=true;dock.dataset.drag='';dock.setPointerCapture(e.pointerId);
  }
  const now=performance.now(),dt=clamp(now-drag.time,4,74);
  drag.speed=clamp(drag.speed*.48+(e.clientY-drag.lastY)*520/dt,-2030,2030);
  drag.lastY=e.clientY;drag.time=now;
  const raw=drag.origin+dy,limit=clamp(raw,0,points.at(-1));
  const residual=raw-limit;

  const idx=hit(raw);
  if(idx!==preview){updatePreview(idx);if(e.pointerType==='touch')pulse();}
  goal=quiet()?points[idx]:limit+Math.sign(residual)*14*(1-Math.exp(-Math.abs(residual)*.024));
  glass.follow(...unit(drag.box,e.clientX,e.clientY));schedule();
},{passive:true});
function release(commit,e){
  if(!drag||e&&drag.id!==e.pointerId)return;
  const held=drag;let next=selection;
  if(held.tracking&&commit)next=preview;
  if(!quiet())rate+=held.tracking?6.1:2.9;
  drag=null;
  if(!commit)holdUntil=0;
  delete dock.dataset.pressed;delete dock.dataset.drag;
  if(held.tracking){
    suppress=performance.now()+378;
    v=performance.now()-held.time<76?clamp(v*.46+held.speed*.21,-770,770):v*.3;
    if(dock.hasPointerCapture(held.id))dock.releasePointerCapture(held.id);
    if(next>=0&&next!==selection&&commit){
      const target=links[next];
      target.dataset.dragCommit='';
      target.click();
      delete target.dataset.dragCommit;
    }
  }
  glass.press(lens,...unit(held.box,held.x,held.lastY),0);
  settle();
}
window.addEventListener('pointerup',e=>release(true,e));
window.addEventListener('pointercancel',e=>release(false,e));
window.addEventListener('blur',()=>release(false));
// Touch starts with implicit capture on the icon. Its loss bubbles when the rail takes over.
dock.addEventListener('lostpointercapture',e=>{if(e.target===dock)release(false,e);});
dock.addEventListener('click',e=>{
  if(e.detail&&performance.now()<suppress){e.preventDefault();e.stopImmediatePropagation();}
},true);
window.addEventListener('hadithly:view',e=>{if(drag)release(false);settle(e.detail.keyboard);});
const observer=new MutationObserver(()=>settle());
observer.observe(dock,{attributes:true,attributeFilter:['data-route-target']});
for(const link of links){
  link.draggable=false;
  observer.observe(link,{attributes:true,attributeFilter:['aria-current']});

}
function registerGlassPress(el,{
  optical=true,stretch=.16,travel=1,bendFactor=.014,accepts=()=>true,pointerFocus=null,focus=true,releaseOnVerticalPan=false,capturePress=false
}={}){
  const controller=new AbortController();
  const {signal}=controller;
  const unregister=optical?glass.addButton(el):()=>{};
  let pointer,box,startX,startY,dx=0,dy=0,x=0,y=0,vx=0,vy=0,p=0,dp=0,pressedUntil=0,id=0,time=0;
  function request(){if(!id)id=requestAnimationFrame(animate);}
  function animate(t){
    id=0;
    const dt=time?clamp((t-time)/1000,.001,.032):.015;
    time=t;
    const target=pointer!=null||t<pressedUntil?1:0;
    [p,dp]=step(p,dp,target,945,.685,dt);
    [x,vx]=step(x,vx,dx,830,.78,dt);
    [y,vy]=step(y,vy,dy,830,.78,dt);
    if(quiet()){p=x=y=dp=vx=vy=0;}
    const bend=clamp((Math.abs(y)-Math.abs(x))*bendFactor,-.055,.055);
    el.style.transform='translate3d('+x+'px,'+y+'px,0) scale('+(1+stretch*p-bend)+','+(1+stretch*p+bend)+')';
    el.style.setProperty('--pressure',Math.max(0,p));
    if(optical)glass.refresh();
    if(!quiet()&&(t<pressedUntil||Math.abs(target-p)+Math.abs(x-dx)+Math.abs(y-dy)>.002||Math.abs(dp)+Math.abs(vx)+Math.abs(vy)>.04))request();
    else time=0;
  }
  el.addEventListener('pointerdown',e=>{
    if(el.disabled||el.getAttribute('aria-disabled')==='true'||!accepts(e)||!e.isPrimary||e.button!==0)return;
    pointer=e.pointerId;box=el.getBoundingClientRect();
    startX=e.clientX;startY=e.clientY;
    pressedUntil=performance.now()+97;
    el.dataset.glassHeld='';
    if(capturePress&&e.isTrusted&&e.target instanceof Element)e.target.setPointerCapture?.(e.pointerId);
    if(pointerFocus&&e.target.matches(pointerFocus))focusGlassEdge(el,true);
    if(optical)glass.press(el,...unit(box,e.clientX,e.clientY),1);
    request();
  },{signal});
  window.addEventListener('pointermove',e=>{
    if(pointer!==e.pointerId)return;
    if(releaseOnVerticalPan&&e.pointerType==='touch'&&el.closest('[data-dial]')){
      const vertical=Math.abs(e.clientY-startY);
      if(vertical>=7&&vertical>Math.abs(e.clientX-startX)){releaseTool(e);return;}
    }
    dx=travel*3*Math.tanh((e.clientX-box.left-box.width/2)/26);
    dy=travel*4*Math.tanh((e.clientY-box.top-box.height/2)/26);
    if(optical)glass.follow(...unit(box,e.clientX,e.clientY));
    request();
  },{passive:true,signal});
  function releaseTool(e){
    if(pointer==null||e.type!=='blur'&&e.pointerId!==pointer)return;
    pointer=undefined;dx=dy=0;
    delete el.dataset.glassHeld;
    if(optical)glass.press(el,.5,.5,0);
    request();
  }
  if(focus){
    el.addEventListener('focusin',e=>{
      if(accepts(e)&&(isTabFocus()||(pointerFocus&&e.target.matches(pointerFocus))))focusGlassEdge(el,true);
    },{signal});
    el.addEventListener('focusout',()=>focusGlassEdge(el,false),{signal});
  }
  for(const event of ['pointerup','pointercancel','blur'])window.addEventListener(event,releaseTool,{signal});
  return ()=>{
    controller.abort();
    if(id)cancelAnimationFrame(id);
    unregister();
  };
}
export function registerOpticalButton(el,options){return registerGlassPress(el,options);}

export function registerWaitlistGlass(form){
  const button=form.querySelector('#join-button');
  registerGlassPress(form,{optical:false,stretch:.018,travel:.3,pointerFocus:'#email',capturePress:true,accepts:e=>!button.contains(e.target)});
  registerGlassPress(button,{optical:false,stretch:.09,travel:.65});
}

const creditControls=new WeakSet();
export function registerCreditsGlass(page){
  for(const link of page.querySelectorAll('.credit-links a')){
    if(creditControls.has(link))continue;
    creditControls.add(link);
    link.draggable=false;
    registerGlassPress(link,{optical:false,stretch:.07,travel:.55});
  }
}

for(const el of [audio,motion])registerOpticalButton(el);

const previewControlNames={
  ar:'عناصر التحكم في المعاينة',bn:'প্রিভিউ নিয়ন্ত্রণ',de:'Vorschausteuerung',es:'Controles de la vista previa',
  'es-419':'Controles de la vista previa',fr:'Commandes de l’aperçu',hi:'पूर्वावलोकन नियंत्रण',id:'Kontrol pratinjau',
  it:'Controlli dell’anteprima',ja:'プレビューの操作',kk:'Алдын ала қарауды басқару',ko:'미리보기 제어',
  ky:'Алдын ала көрүүнү башкаруу',ms:'Kawalan pratonton',nl:'Voorbeeldbediening','pt-BR':'Controles da prévia',
  ru:'Управление предпросмотром',sw:'Vidhibiti vya onyesho la kukagua',tr:'Önizleme kontrolleri',
  uk:'Керування попереднім переглядом',ur:'پیش منظر کے کنٹرول',uz:'Ko‘rib chiqishni boshqarish',
  'yue-Hant':'預覽控制項','zh-Hans':'预览控制'
};
const compactTools=matchMedia('(max-width:640px)');
const extras=document.createElement('div');
extras.id='corner-controls';
extras.className='corner-controls';
const more=document.createElement('button');
more.type='button';
more.className='optical-button corner-controls-toggle';
function namePreviewControls(){
  const name=previewControlNames[document.documentElement.lang]||'Preview controls';
  more.setAttribute('aria-label',name);
  more.title=name;
}
namePreviewControls();
window.addEventListener('hadithly:language',namePreviewControls);
more.setAttribute('aria-controls',extras.id);
more.innerHTML='<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.7" stroke-linecap="round" aria-hidden="true"><path d="M5 7h5m4 0h5M5 12h9m4 0h1M5 17h1m4 0h9M10 5v4m4 1v4M6 15v4"/></svg>';
island.append(more,extras);
extras.append(audio,motion);
registerOpticalButton(more);
let homeTools,phoneLock,phoneStage;
function showExtraControls(open,restore=false){
  more.setAttribute('aria-expanded',String(open));
  extras.inert=compactTools.matches&&!open;
  extras.toggleAttribute('data-open',open);
  if(restore)more.focus({preventScroll:true});
  glass.refresh();
}
function arrangeCornerControls(){
  const language=document.querySelector('.language-trigger');
  const before=homeTools?.querySelector('.phone-stage');
  const host=homeTools||island;
  const controls=compactTools.matches?[language,more,extras]:[more,extras,language];
  for(const control of controls)if(control)host.insertBefore(control,before||null);
  placePhoneLock();
  glass.refresh();
}
function placePhoneLock(){
  if(!phoneLock)return;
  if(compactTools.matches){
    if(phoneLock.parentNode!==extras)extras.prepend(phoneLock);
  }else{
    const next=homeTools===phoneStage.parentNode?extras:phoneStage;
    if(phoneLock.nextElementSibling!==next)next.before(phoneLock);
  }
}
export function placeCornerControls(home){
  if(homeTools===home)return;
  showExtraControls(false,extras.contains(document.activeElement)&&compactTools.matches);
  homeTools=home;
  arrangeCornerControls();
}
export function mountPhoneRotationLock(stage,lock){
  phoneStage=stage;
  phoneLock=lock;
  placePhoneLock();
  return ()=>{
    phoneLock=phoneStage=null;
    lock.remove();
  };
}
showExtraControls(false);
compactTools.addEventListener('change',()=>{
  const active=document.activeElement;
  arrangeCornerControls();
  showExtraControls(compactTools.matches&&extras.contains(active));
  if(active===more&&!compactTools.matches)document.querySelector('.language-trigger')?.focus({preventScroll:true});
  else if(active?.isConnected&&active!==document.body&&active!==document.activeElement)active.focus({preventScroll:true});
});
more.addEventListener('click',()=>showExtraControls(!extras.hasAttribute('data-open')));
document.addEventListener('pointerdown',event=>{
  if(!extras.hasAttribute('data-open')||more.contains(event.target)||extras.contains(event.target))return;
  showExtraControls(false,extras.contains(document.activeElement));
},true);
document.addEventListener('keydown',event=>{
  if(event.key!=='Escape'||!extras.hasAttribute('data-open')||document.querySelector('.language-panel:popover-open, dialog.language-panel[open]'))return;
  event.preventDefault();
  showExtraControls(false,true);
});
dock.addEventListener('focusin',event=>{
  const link=event.target;
  const rim=focusPills.get(link);
  if(!rim||!isTabFocus())return;
  focusGlassEdge(rim,true);
  link.toggleAttribute('data-edge-focus',rim.hasAttribute('data-edge-focus'));
});
dock.addEventListener('focusout',event=>{
  const link=event.target;
  const rim=focusPills.get(link);
  if(!rim)return;
  focusGlassEdge(rim,false);
  delete link.dataset.edgeFocus;
});
document.addEventListener('click',e=>{
  if(e.detail&&e.target.closest('.roadmap-trigger'))pulse('light');
});
new ResizeObserver(measure).observe(dock);
reduceWatch();
function reduceWatch(){reduced.addEventListener('change',schedule);flat.addEventListener('change',schedule);}
measure();settle(true);

  let fitFrame=0;
  const narrow=matchMedia('(max-width:640px)');
  const protection=[...document.querySelectorAll('#email,#join-button,.waitlist-sheet .sheet-links a')];

  function fitDock(){
    fitFrame=0;
    if(drag)return;
    dock.style.removeProperty('--dock-mobile-y');
    dock.removeAttribute('data-dock-typing');
    const vv=window.visualViewport;
    const typing=document.activeElement?.id==='email' && vv && vv.scale===1 && innerHeight-vv.height>95;
    document.body.toggleAttribute('data-keyboard',!!typing);
    glass.refresh();
    if(!narrow.matches||document.body.dataset.view!=='waitlist'||typing)return;
    const rail=dock.getBoundingClientRect();
    const viewport=window.visualViewport;
    const keyboard=document.activeElement?.id==='email'&&viewport&&viewport.scale===1&&innerHeight-viewport.height>120;
    const top=keyboard?viewport.offsetTop:0;
    const height=keyboard?viewport.height:innerHeight;
    const half=dock.offsetHeight/2;
    const floor=top+height-half-8;
    const center=keyboard?Math.min(top+.795*height,floor):parseFloat(getComputedStyle(dock).top);
    const ceiling=Math.max(top+half+8,Math.min(center,top+.75*height));
    const fitsX=(x)=>x>=rail.left&&x<=rail.right;
    const visible=protection.map(el=>({el,rect:el.getBoundingClientRect()}))
      .filter(({rect})=>rect.width>0&&rect.height>0&&rect.right>rail.left&&rect.left<rail.right&&rect.bottom>top&&rect.top<top+height);
    const controlCenter=rect=>(rect.top+rect.bottom)/2;
    const centered=visible.filter(({rect})=>fitsX((rect.left+rect.right)/2))
      .map(({rect})=>({top:controlCenter(rect)-5,bottom:controlCenter(rect)+5,gap:1}));
    const full=visible.filter(({el})=>!el.closest('.sheet-links'))
      .map(({rect})=>({top:rect.top,bottom:rect.bottom,gap:3}));
    const avoids=(y,zones)=>!zones.some(({top,bottom,gap})=>y+half+gap>top&&y-half-gap<bottom);
    const choose=zones=>[center,...zones.flatMap(({top,bottom,gap})=>[top-half-gap,bottom+half+gap])]
      .filter(y=>y>=ceiling&&y<=floor&&avoids(y,zones))
      .sort((a,b)=>Math.abs(a-center)-Math.abs(b-center))[0];
    const y=choose([...centered,...full])??choose(centered);
    if(y===undefined&&keyboard){dock.setAttribute('data-dock-typing','');return;}
    if(keyboard||y!==undefined&&Math.abs(y-center)>.5)
      dock.style.setProperty('--dock-mobile-y',(y??center)+'px');
  }

  function scheduleFit(){if(!fitFrame)fitFrame=requestAnimationFrame(fitDock);}


const sizing=new ResizeObserver(scheduleFit);
for(const el of document.querySelectorAll('.sheet, .document-body main, #join-button, #email'))sizing.observe(el);
window.visualViewport?.addEventListener('resize',scheduleFit);
for(const name of ['resize','scroll','hadithly:view','focusin','focusout'])window.addEventListener(name,scheduleFit,{passive:true});
scheduleFit();
