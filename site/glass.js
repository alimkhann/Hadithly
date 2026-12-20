import {makeOptics} from './optics.js?v=splash-1';
import {pulse} from './tactile.js?v=route-settle-1';
import './soundscape.js?v=visual-autoplay-1';
import './canyon-background.js?v=visual-autoplay-1';

const dock=document.querySelector('.dock');
const lens=dock.querySelector('.dock-lens');
const links=[...dock.querySelectorAll('a')];
const island=dock.closest('.island');
const audio=island.querySelector('.home-sound');
const motion=island.querySelector('.canyon-motion-toggle');
const glass=makeOptics({bar:dock,lens,audio,motion});
const reduced=matchMedia('(prefers-reduced-motion:reduce)');
const flat=matchMedia('(prefers-reduced-transparency:reduce), (forced-colors:active)');
const clamp=(a,min,max)=>Math.min(max,Math.max(a,min));
const pageIndex=()=>links.findIndex(a=>a.getAttribute('aria-current')==='page');
let points=[],pos=0,v=0,goal=0,press=0,pressureV=0;
let deformation=0,rate=0,selection=pageIndex();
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
  if(!drag)pos=goal=points[Math.max(selection,0)];
  paint();
}
function updatePreview(i){
  preview=i;
  links.forEach((a,n)=>{a.toggleAttribute('data-under',i===n);});
}
function paint(){
  const lift=clamp(press,0,1.11);
  const glide=v;
  const x=1+lift*.367-deformation*.68;
  const y=1+lift*.18+deformation;
  lens.style.transform='translate3d(0,'+pos+'px,0) scale('+x+','+y+')';
  dock.style.setProperty('--rail-scale',1+lift*.16);
  lens.hidden=selection<0&&!drag;
  glass.render(lift,clamp(glide*.0033,-5.9,5.9));

}
function tick(ts){
  const dt=last?clamp((ts-last)/1000,.001,.034):.012;
  last=ts;moving=0;
  const held=drag||ts<holdUntil?1:0;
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
     Math.abs(deformation)>.001||Math.abs(rate)>.021))schedule();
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
  goal=points[Math.max(selection,0)]||0;
  if(keyboard||quiet()){v=0;pos=goal;}
  schedule();
}
const unit=(r,x,y)=>[clamp((x-r.left)/r.width,0,1),clamp((y-r.top)/r.height,0,1)];
function hit(raw){return clamp(Math.round(raw/(points[1]||44)),0,links.length-1);}
dock.addEventListener('pointerdown',event=>{
  const link=event.target.closest('a');
  if(!link||drag||!event.isPrimary||event.button!==0||event.metaKey||event.ctrlKey||event.altKey||event.shiftKey)return;
  suppress=0;holdUntil=performance.now()+97;
  const box=dock.getBoundingClientRect();
  const idx=links.indexOf(link);
  const now=performance.now();
  drag={id:event.pointerId,x:event.clientX,y:event.clientY,lastY:event.clientY,time:now,speed:0,
    tracking:false,origin:idx===selection?pos:points[idx],box};
  goal=drag.origin;
  if(!quiet())rate-=1.65;
  dock.dataset.pressed='';
  glass.press(dock,...unit(box,event.clientX,event.clientY),1);
  updatePreview(idx);schedule();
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
  const raw=drag.origin+dy/(1+.16*clamp(press,0,1.11)),limit=clamp(raw,0,points.at(-1));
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
  glass.press(dock,...unit(held.box,held.x,held.lastY),0);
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
for(const link of links){
  link.draggable=false;
  observer.observe(link,{attributes:true,attributeFilter:['aria-current']});

}
// Pull the circular controls toward the finger. A short tap still completes its lift.
for(const el of [audio,motion]){
  let pointer,box,dx=0,dy=0,x=0,y=0,vx=0,vy=0,p=0,dp=0,pressedUntil=0,id=0,time=0;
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
    const bend=clamp((Math.abs(y)-Math.abs(x))*.014,-.055,.055);
    el.style.transform='translate3d('+x+'px,'+y+'px,0) scale('+(1+.16*p-bend)+','+(1+.16*p+bend)+')';
    el.style.setProperty('--pressure',Math.max(0,p));
    glass.refresh();
    if(!quiet()&&(t<pressedUntil||Math.abs(target-p)+Math.abs(x-dx)+Math.abs(y-dy)>.002||Math.abs(dp)+Math.abs(vx)+Math.abs(vy)>.04))request();
    else time=0;
  }
  el.addEventListener('pointerdown',e=>{
    if(el.disabled||!e.isPrimary||e.button!==0)return;
    pointer=e.pointerId;box=el.getBoundingClientRect();
    pressedUntil=performance.now()+97;
    glass.press(el,...unit(box,e.clientX,e.clientY),1);request();
  });
  window.addEventListener('pointermove',e=>{
    if(pointer!==e.pointerId)return;
    dx=3*Math.tanh((e.clientX-box.left-box.width/2)/26);
    dy=4*Math.tanh((e.clientY-box.top-box.height/2)/26);
    glass.follow(...unit(box,e.clientX,e.clientY));request();
  },{passive:true});
  function releaseTool(e){
    if(pointer==null||e.type!=='blur'&&e.pointerId!==pointer)return;
    pointer=undefined;dx=dy=0;
    glass.press(el,.5,.5,0);request();
  }
  for(const event of ['pointerup','pointercancel','blur'])window.addEventListener(event,releaseTool);
}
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
