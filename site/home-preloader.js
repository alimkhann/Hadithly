const loader=document.querySelector('.home-preloader');
const reduce=matchMedia('(prefers-reduced-motion: reduce)');
const first=loader&&location.pathname==='/'&&!reduce.matches;
const curve='cubic-bezier(.22,.72,.22,1)';
const started=performance.now();
let timers=[];
let fill,movement;
if(first){
  fill=loader.querySelector('b');
  const approach=(to,duration)=>{
    const from=getComputedStyle(fill).clipPath;
    movement?.cancel();
    fill.style.clipPath=to;
    movement=fill.animate([{clipPath:from},{clipPath:to}],{duration,easing:curve});
    return movement.finished.catch(()=>{});
  };
  loader.dataset.active='';
  approach('inset(0 32% 0 0)',620);
  timers=[setTimeout(()=>approach('inset(0 10% 0 0)',1450),720),setTimeout(dismiss,5200)];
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
      await new Promise(resolve=>setTimeout(resolve,Math.max(0,520-(performance.now()-started))));
      if(!loader.hasAttribute('data-active'))return;
      const from=getComputedStyle(fill).clipPath;
      movement?.cancel();
      fill.style.clipPath='inset(0 0 0 0)';
      await fill.animate([{clipPath:from},{clipPath:'inset(0 0 0 0)'}],{duration:270,easing:curve}).finished.catch(()=>{});
    }
    dismiss();
  })();
  return ending;
}
