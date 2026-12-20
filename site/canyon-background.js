import {pulse} from './tactile.js?v=route-settle-1';
import {loadPublicImage,publicAssetURL,readPublicAsset} from './public-media.js?v=r2-1';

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
let scene, paused=false, pendingHome=false;
const staticOnly=()=>reduce.matches||net?.saveData||/(^|-)2g$/.test(net?.effectiveType);
const waiting=()=>document.body.dataset.view==='home'&&root.hasAttribute('data-home-ui');
function announce() {
  const playingScene=['revealing','loop','ambient','motion'].includes(host.dataset.state);
  const needsGesture=host.dataset.state==='gesture';
  const available=!!scene&&!staticOnly()&&!forced.matches&&!off&&host.dataset.state!=='poster';
  toggle.disabled=!available||(!playingScene&&!paused&&!needsGesture);
  const label=toggle.disabled?(available?'Background animation loading':'Background animation unavailable')
    :paused||needsGesture?'Play background':'Pause background';
  toggle.title=label;toggle.setAttribute('aria-label',label);
  toggle.toggleAttribute('data-paused',paused||needsGesture);
}
function frame(media=null){
  document.dispatchEvent(new CustomEvent('canyon:media',{detail:media}));
}
async function extension(vertical) {
  if (/iPhone|iPod/.test(navigator.userAgent)) return '.mp4';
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
  let intro,loop,ext,loopURL,loopLoading=false,failed=false,step='idle',timer,serial=0,active,retryVideo;
  let motionImage,motionTimer,motionPhase='reveal',localIntro;
  const dead=()=>ac.signal.aborted;
  function state(value){
    step=host.dataset.state=value;announce();
  }
  function show(el){
    if(dead()||active===el)return;
    active?.removeAttribute('data-visible');
    active=el;el?.setAttribute('data-visible','');frame(el);
  }
  function showPoster(){
    if(!poster.isConnected){
      poster.alt='';
      poster.onload=()=>{if(step==='gesture'||step==='poster'||paused)show(poster);};
      host.append(poster);loadPublicImage(poster,path+'.webp');
    }
    if(poster.complete&&poster.naturalWidth)show(poster);
  }
  function stopMotion(){
    clearTimeout(motionTimer);
    if(active?.hasAttribute('data-canyon-motion-image'))show(null);
    for(const image of host.querySelectorAll('[data-canyon-motion-image]'))image.remove();
    motionImage=undefined;
  }
  function fallback(retry=null){
    if(dead()||step==='poster')return;
    clearTimeout(timer);serial++;
    intro?.pause();loop?.pause();stopMotion();
    retryVideo=retry;
    state(retry?'gesture':'poster');showPoster();
  }
  const allowed=()=>!dead()&&!document.hidden&&!paused&&!waiting()&&step!=='poster'&&step!=='gesture';
  function startMotion(){
    if(step!=='motion'||!allowed()||motionImage)return;
    const phase=motionPhase;
    const img=new Image();
    motionImage=img;
    img.alt='';img.setAttribute('data-canyon-motion-image','');
    img.onload=()=>{
      if(motionImage!==img||step!=='motion'||!allowed())return;
      const previous=active;
      show(img);
      if(previous?.hasAttribute('data-canyon-motion-image'))previous.remove();
      if(phase==='reveal'){
        motionTimer=setTimeout(()=>{
          motionPhase='loop';motionImage=undefined;startMotion();
        },10000);
      }
    };
    host.append(img);
    loadPublicImage(img,path+'-'+phase+'-motion-v1.webp',()=>{if(motionImage===img)fallback(retryVideo);});
  }
  function useMotion(video){
    if(dead()||still||step==='motion'){fallback();return;}
    clearTimeout(timer);serial++;
    intro?.pause();loop?.pause();
    retryVideo=video;
    motionPhase=video&&video===loop?'loop':'reveal';
    state('motion');startMotion();
  }
  function setIntroSource(){
    const local=path+'-reveal'+ext;
    const cdn=publicAssetURL(local);
    localIntro=cdn?local:null;
    intro.src=cdn||local;
  }
  function retryLocalIntro(v){
    if(v!==intro||step!=='waiting'||!localIntro)return false;
    serial++;
    const local=localIntro;
    localIntro=null;
    v.src=local;
    run(v);
    return true;
  }
  function timeout(){
    clearTimeout(timer);
    timer=setTimeout(()=>{
      if(!retryLocalIntro(intro))useMotion(step==='waiting'?intro:loop);
    },6500);
  }
  function movie(repeat){
    const v=document.createElement('video');
    v.crossOrigin='anonymous';
    v.defaultMuted=v.muted=v.playsInline=v.disablePictureInPicture=v.disableRemotePlayback=true;
    v.loop=repeat;v.preload='auto';
    v.addEventListener('waiting',()=>{if(allowed()&&active===v)timeout();});
    v.addEventListener('playing',()=>{if(active===v)clearTimeout(timer);});
    v.addEventListener('error',()=>{
      if(dead()||step==='poster')return;
      if(!repeat && retryLocalIntro(v))return;
      if(!repeat && ext==='.av1.mp4' && step==='waiting'){
        ext='.mp4';setIntroSource();run(v);
      }else if(!repeat || step==='loop'||step==='ambient')useMotion(v);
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
    }).catch(err=>{
      if(!allowed()||serial!==id||err.name==='AbortError')return;
      if(err.name==='NotAllowedError')useMotion(v);
      else if(retryLocalIntro(v))return;
      else if(v===intro&&ext==='.av1.mp4'&&step==='waiting'){
        ext='.mp4';setIntroSource();run(v);
      }else useMotion(v);
    });
  }
  function prepareLoop(){
    if(loopLoading||loop||failed)return;
    loopLoading=true;
    readPublicAsset(path+'-loop'+ext,response=>response.blob(),{priority:'low',signal:ac.signal})
      .then(blob=>{
        if(dead()||step==='poster'||step==='motion')return;
        loop=movie(true);loopURL=URL.createObjectURL(blob);loop.src=loopURL;
        if(step==='loop')run(loop);
      }).catch(()=>{if(dead())return;failed=true;if(step==='loop')fallback();});
  }
  function begin(){
    if(still){fallback();return;}
    if(!document.createElement('video').canPlayType('video/mp4')){useMotion();return;}
    state('choosing');
    extension(vertical).then(value=>{
      if(dead())return;
      ext=value;intro=movie(false);
      intro.addEventListener('timeupdate',()=>{
        if(!allowed()||step!=='revealing'||!Number.isFinite(intro.duration))return;
        const left=intro.duration-intro.currentTime;
        const ahead=intro.buffered.length?intro.buffered.end(intro.buffered.length-1)-intro.currentTime:0;
        const fastConnection=net?.effectiveType==='4g'&&net.downlink>=10;
        const lead=fastConnection?5:Infinity;
        if(left<=2.8 || (left<=lead && intro.currentTime>=2.6 && (ahead>=3||ahead>=left-.25)))prepareLoop();
      });
      intro.addEventListener('ended',()=>{
        if(dead()||step!=='revealing'||!intro.ended)return;
        if(failed)return useMotion(loop);
        state('loop');prepareLoop();
        if(allowed()){timeout();if(loop)run(loop);}
      });
      setIntroSource();
      state('waiting');run(intro);
    });
  }
  function hold(){
    clearTimeout(timer);
    intro?.pause();loop?.pause();
    if(step==='motion'&&motionImage){stopMotion();if(paused)showPoster();}
  }
  function replay(){
    if(still||step==='poster'||step==='gesture'||paused)return;
    hold();serial++;show(null);
    if(step==='motion'){motionPhase='reveal';return;}
    if(loop?.readyState)loop.currentTime=0;
    if(intro){
      if(intro.readyState)intro.currentTime=0;
      state('waiting');
    }
  }
  function retry(){
    if(step!=='gesture'||!retryVideo||paused||waiting()||document.hidden)return false;
    const video=retryVideo;
    retryVideo=null;
    state(video===intro?'waiting':'loop');
    run(video);
    return true;
  }
  function sync(){
    if(!allowed())return hold();
    if(step==='idle')begin();
    else if(step==='motion')startMotion();
    else if(step==='loop'||step==='ambient'){if(loop)run(loop);else timeout();}
    else if(intro)run(intro);
  }
  function dispose(){
    hold();ac.abort();serial++;
    for(const v of [intro,loop].filter(Boolean)){v.removeAttribute('src');v.load();}
    if(loopURL)URL.revokeObjectURL(loopURL);
    host.replaceChildren();delete host.dataset.state;frame();
  }
  function prime(){
    if(step==='idle'&&!still&&document.createElement('video').canPlayType('video/mp4'))begin();
  }
  return {key,sync,replay,retry,dispose,hold,prime};
}
function reconcile(){
  const hidden=forced.matches||off;
  host.hidden=hidden;
  const still=!!staticOnly();
  if(hidden){scene?.dispose();scene=undefined;announce();return;}
  if(document.hidden){scene?.hold();announce();return;}
  const key=String(portrait.matches)+String(still);
  if(scene?.key!==key){
    if(paused&&!still&&scene)return;
    scene?.dispose();
    if(still)paused=false;
    scene=player(key,portrait.matches,still);
  }
  if(waiting()){scene.prime();scene.hold();announce();return;}
  if(pendingHome&&!paused){scene.replay();pendingHome=false;}
  scene.sync();announce();
}
toggle.addEventListener('click',e=>{
  if(toggle.disabled)return;
  if(e.detail)pulse('light');
  if(scene?.retry())return;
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
