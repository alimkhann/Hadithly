const selectMark=view=>view.querySelector('.home-wordmark, .route-mast .brand-name');
const compact=matchMedia('(max-width: 640px)');
const selectCard=view=>compact.matches?null:view.querySelector('.sheet, .legal-card');
const motionEase='cubic-bezier(.25,.46,.3,1)';
export const wordmarkMotion={duration:820,easing:'cubic-bezier(.62,0,.24,1)'};
const exitDuration=495;
const exitStagger=82;
const homeRiseDuration=1040;
const vanish={opacity:0,transform:'translateY(12px)',filter:'blur(5px)'};
const visible={opacity:1,transform:'none',filter:'none'};
const contentGroups=[
  '.phone-stage, .language-header, .language-search',
  '.lede, .legal-copy > :not(h1), .join, .timeline, .language-wheel',
  '.sheet-foot, .notes-footer, .document-foot, .home-foot',
];

function markBox(mark){
  const range=document.createRange();
  range.selectNodeContents(mark);
  const rect=range.getBoundingClientRect();
  const css=getComputedStyle(mark);
  return {x:rect.left+rect.width/2,y:rect.top+rect.height/2,
    size:parseFloat(css.fontSize),font:css.fontFamily,weight:css.fontWeight,
    spacing:css.letterSpacing,color:css.color,shadow:css.textShadow};
}
export const wordmarkLanding=selectMark;
function markFrame({x,y,size},origin){
  return {transform:`translate(${x}px,${y}px) translate(-50%,-50%) scale(${size/origin})`};
}
function surface(card){
  if(!card)return null;
  const rect=card.getBoundingClientRect();
  const css=getComputedStyle(card);
  return {frame:{left:`${rect.left}px`,top:`${rect.top}px`,width:`${rect.width}px`,
    height:`${rect.height}px`,opacity:Number(css.opacity)},
    paint:{background:css.background,boxShadow:css.boxShadow,border:css.border,
      backdropFilter:css.backdropFilter}};
}
function folded({frame},opacity){
  return {...frame,transform:'translateY(14px)',opacity};
}
function part(container,className){
  const element=document.createElement('div');
  element.className=className;
  element.setAttribute('aria-hidden','true');
  container.append(element);
  return element;
}

function animatePageContent(run,page,exit,delay=0){
  const title=document.getElementById(page.getAttribute('aria-labelledby'));
  const clips=contentGroups.flatMap((group,index)=>[...page.querySelectorAll(group)]
    .filter(el=>{
      const rect=el.getBoundingClientRect();
      return rect.width>0&&rect.bottom>=0&&rect.top<=innerHeight;
    }).map(el=>[el,index]));
  if(title&&page.contains(title)&&title!==selectMark(page)&&!title.closest('.language-header'))clips.unshift([title,0]);
  for(const [el,index] of clips){
    run(el,exit?[visible,vanish]:[vanish,visible],exit?exitDuration:680,exit?(contentGroups.length-1-index)*exitStagger:delay+index*128);
  }
}

export function revealAfterPreloader(container,page){
  document.body.dataset.coldChrome='';
  const animations=[];
  const run=(el,frames,duration,delay=0)=>{
    animations.push(el.animate(frames,{duration,delay,easing:motionEase,fill:'both'}));
  };
  const incoming=surface(selectCard(page));
  let card;
  if(incoming){
    card=part(container,'route-flight-card');
    container.prepend(card);
    Object.assign(card.style,incoming.paint,incoming.frame);
    page.setAttribute('data-preloader-reveal','');
    run(card,[{opacity:0},{opacity:incoming.frame.opacity}],495);
  }
  animatePageContent(run,page,false);
  return {
    finished:Promise.allSettled(animations.map(animation=>animation.finished)),
    remove(){
      for(const animation of animations)animation.cancel();
      page.removeAttribute('data-preloader-reveal');
      delete document.body.dataset.coldChrome;
      card?.remove();
    },
  };
}

export function beginHandoff(container,view){
  const original=selectMark(view);
  if(!original)return null;
  const from=markBox(original);
  let outgoing=surface(selectCard(view));
  // Keep one wordmark visible while the real route elements are swapped underneath it.
  const mark=part(container,'route-flight-mark');
  Object.assign(mark.style,{fontFamily:from.font,fontSize:`${from.size}px`,fontWeight:from.weight,
    letterSpacing:from.spacing,color:from.color,textShadow:from.shadow});
  mark.textContent=original.textContent.trim();
  Object.assign(mark.style,markFrame(from,from.size));
  const card=part(container,'route-flight-card');
  container.prepend(card);
  if(outgoing)Object.assign(card.style,outgoing.frame,outgoing.paint);
  view.classList.add('route-handoff-active');
  let active=[], revealed=view, exitForward=true, revision=0, motionChanged;
  function run(el,frames,duration,delay=0,easing=motionEase){
    active.push(el.animate(frames,{duration,delay,easing,fill:'both'}));
  }
  async function done(){
    let seen;
    do{
      seen=revision;
      await Promise.race([
        Promise.allSettled(active.filter(a=>a.playState!=='paused').map(a=>a.finished)),
        new Promise(resolve=>{motionChanged=resolve;}),
      ]);
    }while(seen!==revision);
    motionChanged=null;
  }
  function changed(){
    revision++;
    motionChanged?.();
  }
  return {
    async exit(){
      animatePageContent(run,view,true);
      const lock=view.dataset.page==='home'
        ? document.querySelector('.phone-rotation-lock:not([hidden])') : null;
      if(lock){
        view.classList.add('route-handoff-leaving');
        const reverse=lock.getAnimations().find(a=>a.animationName==='route-detail-in');
        if(reverse){
          active.push(reverse);
        }
      }
      await done();
      return exitForward;
    },
    continueExit(forward){
      if(exitForward===forward)return;
      exitForward=forward;
      changed();
      for(const a of active){
        if(!forward&&!(Number(a.currentTime)>0)){a.pause();a.currentTime=0;}
        else{a.updatePlaybackRate(forward?1:-1);a.play();}
      }
    },
    redirect(){
      const visual=surface(card);
      const wordmarkTransform=getComputedStyle(mark).transform;
      outgoing=Number.parseFloat(visual.frame.width)>0?visual:null;
      const surfaces=active.filter(a=>a.effect.target===card||a.effect.target===mark);
      if(outgoing)Object.assign(card.style,outgoing.frame,outgoing.paint);
      mark.style.transform=wordmarkTransform;
      surfaces.forEach(a=>a.cancel());
      active=active.filter(a=>!surfaces.includes(a));
      changed();
      for(const a of active){
        const {delay,duration}=a.effect.getTiming();
        const elapsed=Math.max(0,Math.min(duration,Number(a.currentTime)-delay));
        a.pause();
        a.effect.updateTiming({delay:0});
        a.currentTime=elapsed;
        if(elapsed>0){a.updatePlaybackRate(-Math.max(1,elapsed/420));a.play();}
      }
    },
    enter(next){
      revealed.classList.remove('route-handoff-active','route-handoff-landing','route-handoff-leaving');
      revealed=next;
      const to=selectMark(next);
      const incoming=surface(selectCard(next));
      const landing=to?markBox(to):from;
      const departure={transform:getComputedStyle(mark).transform};
      active.forEach(animation=>animation.cancel());
      active=[];
      const home=next.dataset.page==='home';
      const morphDuration=incoming||outgoing?(home?550:850):0;
      const flightDuration=home?homeRiseDuration:wordmarkMotion.duration;
      const revealStart=flightDuration+morphDuration;
      document.body.style.setProperty('--route-content-start',`${revealStart}ms`);
      next.classList.add('route-handoff-active','route-handoff-landing');
      run(mark,[departure,markFrame(landing,from.size)],flightDuration,0,wordmarkMotion.easing);
      if(morphDuration){
        Object.assign(card.style,(outgoing||incoming).paint);
        run(card,[outgoing?.frame||folded(incoming,0),
          incoming?.frame||folded(outgoing,0)],morphDuration,flightDuration);
      }
      animatePageContent(run,next,false,revealStart);
      if(home){
        const lock=document.querySelector('.phone-rotation-lock:not([hidden])');
        const entrance=lock?.getAnimations().find(a=>a.animationName==='route-detail-in');
        if(entrance)active.push(entrance);
      }
      return done();
    },
    finish(){
      for(const animation of active)if(animation.playState==='running'||animation.pending)animation.finish();
    },
    remove(){
      active.forEach(animation=>animation.cancel());
      view.classList.remove('route-handoff-active','route-handoff-leaving');
      revealed.classList.remove('route-handoff-active','route-handoff-landing');
      document.body.style.removeProperty('--route-content-start');
      card.remove();
      mark.remove();
    },
  };
}
