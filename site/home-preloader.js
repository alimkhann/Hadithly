const loader=document.querySelector('.home-preloader');
const reduce=matchMedia('(prefers-reduced-motion: reduce)');
const first=loader&&!reduce.matches;
const curve='cubic-bezier(.22,.72,.22,1)';
const minimumHold=1400;
const finishDuration=380;
let started;
let timers=[];
let fill,movement,flight;
function approach(to,duration){
    const from=getComputedStyle(fill).clipPath;
    movement?.cancel();
    fill.style.clipPath=to;
    movement=fill.animate([{clipPath:from},{clipPath:to}],{duration,easing:curve});
    return movement.finished.catch(()=>{});
}
if(first){
  fill=loader.querySelector('b');
  loader.getBoundingClientRect();
  started=performance.now();
  loader.dataset.active='';
  approach('inset(0 42% 0 0)',840);
  timers=[setTimeout(()=>approach('inset(0 10% 0 0)',1800),900),setTimeout(dismissPreloader,5200)];
  reduce.addEventListener('change',()=>{if(reduce.matches)dismissPreloader();});
}
export function dismissPreloader(){
  timers.forEach(clearTimeout);
  movement?.cancel();
  if(loader){
    if(loader.hasAttribute('data-landing'))loader.dataset.landed='';
    flight?.cancel();
    flight=null;
    delete loader.dataset.active;
    loader.dataset.done='';
  }
}
function textCenter(element){
  const range=document.createRange();
  range.selectNode(element.firstChild);
  const rect=range.getBoundingClientRect();
  return {x:rect.left+rect.width/2,y:rect.top+rect.height/2};
}
function alignWordmark(mark,target){
  const style=getComputedStyle(target);
  const scale=parseFloat(getComputedStyle(mark).fontSize)/parseFloat(style.fontSize);
  for(const key of ['fontFamily','fontSize','fontWeight','fontStyle','fontStretch',
    'fontOpticalSizing','fontVariationSettings','fontKerning','letterSpacing','lineHeight','textShadow']){
    mark.style[key]=style[key];
  }
  mark.style.setProperty('--preloader-wordmark-scale',String(scale));
  return scale;
}
function landingTransform(mark,target,scale){
  const box=mark.getBoundingClientRect();
  const from=textCenter(mark),to=textCenter(target);
  const x=box.left+box.width/2,y=box.top+box.height/2;
  const dx=to.x-x-(from.x-x)/scale;
  const dy=to.y-y-(from.y-y)/scale;
  return `translate(${dx}px,${dy}px) scale(1)`;
}
let ending;
export function finishPreloader(landing){
  if(!first||!loader.hasAttribute('data-active'))return Promise.resolve();
  if(ending)return ending;
  const mark=loader.querySelector('span');
  const initialTarget=landing?.target();
  const scale=initialTarget?alignWordmark(mark,initialTarget):1;
  ending=(async()=>{
    timers.forEach(clearTimeout);
    if(!reduce.matches){
      await new Promise(resolve=>setTimeout(resolve,Math.max(0,minimumHold-(performance.now()-started))));
      if(!loader.hasAttribute('data-active'))return;
      await approach('inset(0 0 0 0)',finishDuration);
    }
    try{
      if(landing&&!reduce.matches&&loader.hasAttribute('data-active')){
        const target=landing.target();
        if(target){
          const end=landingTransform(mark,target,scale);
          loader.dataset.landing='';
          flight=mark.animate([
            {transform:`translate(0px,0px) scale(${scale})`},
            {transform:end},
          ],{duration:landing.timing.duration,easing:landing.timing.easing,fill:'both'});
          const finish=()=>{if(flight?.playState==='running')flight.finish();};
          window.addEventListener('resize',finish);
          await flight.finished.catch(()=>{});
          window.removeEventListener('resize',finish);
        }
        if(loader.hasAttribute('data-active'))landing.reveal();
      }
    }finally{
      dismissPreloader();
    }
  })();
  return ending;
}
