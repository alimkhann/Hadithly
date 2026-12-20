const loader=document.querySelector('.home-preloader');
const reduce=matchMedia('(prefers-reduced-motion: reduce)');
const first=loader&&location.pathname==='/'&&!reduce.matches;
const curve='cubic-bezier(.22,.72,.22,1)';
const minimumHold=1400;
const finishDuration=380;
let started;
let timers=[];
let fill,movement;
function approach(to,duration){
    const from=getComputedStyle(fill).clipPath;
    movement?.cancel();
    fill.style.clipPath=to;
    movement=fill.animate([{clipPath:from},{clipPath:to}],{duration,easing:curve});
    return movement.finished.catch(()=>{});
}
if(first){
  fill=loader.querySelector('b');
  // Establish the hidden wordmark style before enabling its first transition.
  loader.getBoundingClientRect();
  started=performance.now();
  loader.dataset.active='';
  approach('inset(0 42% 0 0)',840);
  timers=[setTimeout(()=>approach('inset(0 10% 0 0)',1800),900),setTimeout(dismiss,5200)];
  reduce.addEventListener('change',()=>{if(reduce.matches)dismiss();});
}
function dismiss(){
  timers.forEach(clearTimeout);
  movement?.cancel();
  if(loader)delete loader.dataset.active;
}
let ending;
export function finishPreloader(){
  if(!first||!loader.hasAttribute('data-active'))return Promise.resolve();
  if(ending)return ending;
  ending=(async()=>{
    timers.forEach(clearTimeout);
    if(!reduce.matches){
      await new Promise(resolve=>setTimeout(resolve,Math.max(0,minimumHold-(performance.now()-started))));
      if(!loader.hasAttribute('data-active'))return;
      await approach('inset(0 0 0 0)',finishDuration);
    }
    dismiss();
  })();
  return ending;
}
