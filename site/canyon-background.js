import {pulse} from './tactile.js?v=verify-1';

const root = document.documentElement;
const portrait = matchMedia('(orientation:portrait)');
const reduce = matchMedia('(prefers-reduced-motion:reduce)');
const forced = matchMedia('(forced-colors:active)');
const net = navigator.connection;
const off = new URL(location.href).searchParams.get('bg')==='black';
const host = document.createElement('div');
host.setAttribute('aria-hidden','true');
host.className='home-canyon';
document.body.prepend(host);

const toggle=document.createElement('button');
toggle.type='button';
toggle.className='optical-button canyon-motion-toggle';
toggle.disabled=true;
toggle.innerHTML='<svg viewBox="0 0 28 28" aria-hidden="true"><g class="pause"><rect x="7.75" y="6.5" width="4.25" height="15" rx="1.8"/><rect x="16" y="6.5" width="4.25" height="15" rx="1.8"/></g><path class="play" d="M9 6.35a1.5 1.5 0 0 1 2.24-1.23l12 7.36a1.8 1.8 0 0 1 0 3.04l-12 7.36A1.5 1.5 0 0 1 9 21.65Z"/></svg>';
document.querySelector('.island').prepend(toggle);
let scene, paused=false, visit=0, pendingHome=false;
const staticOnly=()=>reduce.matches||net?.saveData||/(^|-)2g$/.test(net?.effectiveType);
const waiting=()=>document.body.dataset.view==='home'&&root.hasAttribute('data-home-ui');
function announce() {
  const playingScene=['revealing','loop','ambient'].includes(host.dataset.state);
  const available=!!scene&&!staticOnly()&&!forced.matches&&!off&&host.dataset.state!=='poster';
  toggle.disabled=!available||(!playingScene&&!paused);
  const label=toggle.disabled?(available?'Background animation loading':'Background animation unavailable')
    :paused?'Play background':'Pause background';
  toggle.title=label;toggle.setAttribute('aria-label',label);
  toggle.toggleAttribute('data-paused',paused);
}
function frame(media=null){
  document.dispatchEvent(new CustomEvent('canyon:media',{detail:media}));
}
async function extension(vertical) {
  const video={contentType:'video/mp4; codecs="av01.0.08M.08"',width:vertical?864:1920,
    height:vertical?1536:1080,bitrate:vertical?1100000:1450000,framerate:24};
  if(!navigator.mediaCapabilities?.decodingInfo || !document.createElement('video').canPlayType(video.contentType))return '.mp4';
  try{
    const result=await Promise.race([navigator.mediaCapabilities.decodingInfo({type:'file',video}),new Promise(r=>setTimeout(r,180))]);
    if(result?.supported && result.smooth && result.powerEfficient)return '.av1.mp4';
  }catch{}
  return '.mp4';
}
function player(key,vertical,still) {
  const path='/assets/canyon/'+(vertical?'portrait':'desktop');
  const ac=new AbortController();
  const poster=new Image();
  let intro,loop,ext,loopURL,loopLoading=false,failed=false,step='idle',timer,serial=0,active;
  const dead=()=>ac.signal.aborted;
  function state(value){
    step=host.dataset.state=value;announce();
  }
  function show(el){
    if(dead()||active===el)return;
    active?.removeAttribute('data-visible');
    active=el;el?.setAttribute('data-visible','');frame(el);
  }
  function fallback(){
    if(dead()||step==='poster')return;
    clearTimeout(timer);serial++;
    intro?.pause();loop?.pause();
    state('poster');
    poster.alt='';
    poster.onload=()=>show(poster);
    host.append(poster);poster.src=path+'.webp';
  }
  const allowed=()=>!dead()&&!document.hidden&&!paused&&!waiting()&&step!=='poster';
  function timeout(){
    clearTimeout(timer);timer=setTimeout(fallback,6500);
  }
  function movie(repeat){
    const v=document.createElement('video');
    v.defaultMuted=v.muted=v.playsInline=v.disablePictureInPicture=v.disableRemotePlayback=true;
    v.loop=repeat;v.preload='auto';
    v.addEventListener('waiting',()=>{if(allowed()&&active===v)timeout();});
    v.addEventListener('playing',()=>{if(active===v)clearTimeout(timer);});
    v.addEventListener('error',()=>{
      if(dead()||step==='poster')return;
      if(!repeat && ext==='.av1.mp4' && step==='waiting'){
        ext='.mp4';v.src=path+'-reveal'+ext;run(v);
      }else if(!repeat || step==='loop'||step==='ambient')fallback();
      else failed=true;
    });
    host.append(v);return v;
  }
  function run(v){
    if(!allowed()||!v?.src)return;
    const id=serial;
    if(step==='waiting'||step==='loop')timeout();
    v.play().then(()=>{
      if(id!==serial||!allowed())return;
      const commit=()=>{
        if(id!==serial||!allowed()||v.paused)return;
        if(v===intro && step!=='waiting' && step!=='revealing')return;
        if(v===loop && step!=='loop' && step!=='ambient')return;
        clearTimeout(timer);show(v);
        state(v===intro?'revealing':'ambient');
      };
      if(v.readyState>=2)commit();
      else if(v.requestVideoFrameCallback)v.requestVideoFrameCallback(commit);
      else v.addEventListener('loadeddata',commit,{once:true});
    }).catch(err=>{if(allowed()&&serial===id&&err.name!=='AbortError')fallback();});
  }
  function prepareLoop(){
    if(loopLoading||loop||failed)return;
    loopLoading=true;
    fetch(path+'-loop'+ext,{priority:'low',signal:ac.signal})
      .then(r=>{if(!r.ok)throw Error('No continuation');return r.blob();})
      .then(blob=>{
        if(dead()||step==='poster')return;
        loop=movie(true);loopURL=URL.createObjectURL(blob);loop.src=loopURL;
        if(step==='loop')run(loop);
      }).catch(()=>{if(dead())return;failed=true;if(step==='loop')fallback();});
  }
  function begin(){
    if(still||!document.createElement('video').canPlayType('video/mp4')){fallback();return;}
    state('choosing');
    extension(vertical).then(value=>{
      if(dead())return;
      ext=value;intro=movie(false);
      intro.addEventListener('timeupdate',()=>{
        if(!allowed()||step!=='revealing'||!Number.isFinite(intro.duration))return;
        const left=intro.duration-intro.currentTime;
        const ahead=intro.buffered.length?intro.buffered.end(intro.buffered.length-1)-intro.currentTime:0;
        if(left<=2.8 || (intro.currentTime>=2.6 && (ahead>=3||ahead>=left-.25)))prepareLoop();
      });
      intro.addEventListener('ended',()=>{
        if(dead()||step!=='revealing'||!intro.ended)return;
        if(failed)return fallback();
        state('loop');prepareLoop();
        if(allowed()){timeout();if(loop)run(loop);}
      });
      intro.src=path+'-reveal'+value;
      state('waiting');run(intro);
    });
  }
  function hold(){
    clearTimeout(timer);
    intro?.pause();loop?.pause();
  }
  function replay(){
    if(still||step==='poster'||paused)return;
    hold();serial++;show(null);
    if(loop?.readyState)loop.currentTime=0;
    if(intro){
      if(intro.readyState)intro.currentTime=0;
      state('waiting');
    }
  }
  function sync(){
    if(!allowed())return hold();
    if(step==='idle')begin();
    else if(step==='loop'||step==='ambient'){if(loop)run(loop);else timeout();}
    else if(intro)run(intro);
  }
  function dispose(){
    hold();ac.abort();serial++;
    for(const v of [intro,loop].filter(Boolean)){v.removeAttribute('src');v.load();}
    if(loopURL)URL.revokeObjectURL(loopURL);
    host.replaceChildren();delete host.dataset.state;frame();
  }
  return {key,sync,replay,dispose,hold};
}
function reconcile(){
  const hidden=forced.matches||off;
  host.hidden=hidden;
  const still=!!staticOnly();
  if(hidden){scene?.dispose();scene=undefined;announce();return;}
  if(waiting()||document.hidden){scene?.hold();announce();return;}
  const key=String(portrait.matches)+String(still);
  if(scene?.key!==key){
    if(paused&&!still&&scene)return;
    scene?.dispose();
    if(still)paused=false;
    scene=player(key,portrait.matches,still);
  }
  if(pendingHome&&!paused){scene.replay();pendingHome=false;}
  scene.sync();announce();
}
toggle.addEventListener('click',e=>{
  if(toggle.disabled)return;
  if(e.detail)pulse('light');
  paused=!paused;reconcile();
});
window.addEventListener('hadithly:view',({detail:{next,old}})=>{
  pendingHome=next==='home'&&!!old;
  if(pendingHome&&!paused){scene?.replay();pendingHome=false;}
  reconcile();
});
new MutationObserver(reconcile).observe(root,{attributes:true,attributeFilter:['data-home-ui']});
for(const q of [portrait,reduce,forced])q.addEventListener('change',reconcile);
net?.addEventListener?.('change',reconcile);
document.addEventListener('visibilitychange',reconcile);
window.addEventListener('pageshow',e=>{if(e.persisted&&document.body.dataset.view==='home')pendingHome=true;reconcile();});
reconcile();
