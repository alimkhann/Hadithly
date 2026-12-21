import {translate} from './site-language.js?v=regional-order-1';
import {paintStartLabel,startCopy} from './preview-start-copy.js?v=full-1';
import {websiteEvent} from './website-events.js';
import {publicAssetURL} from './public-media.js?v=r2-1';
const previews={iphone:{dimensions:[660,1434],label:'iPhone'},android:{dimensions:[540,1170],label:'Android'}};

function file(directory,name){
  return typeof name==='string'&&/^[a-z0-9][a-z0-9\-_.]*\.(webp|png|mp4)$/i.test(name)?new URL(name,directory).href:null;
}

function parse(data,directory){
  const states=new Map();
  if(data?.version!==1||!data.states)return null;
  for(const [id,value] of Object.entries(data.states)){
    if(!/^[a-z0-9-]+$/.test(id)||!file(directory,value?.still))continue;
    states.set(id,{still:file(directory,value.still),loop:file(directory,value.loop),actions:[]});
  }
  for(const [id,state] of states){
    const actions=Array.isArray(data.states[id].actions)?data.states[id].actions:[];
    for(const action of actions){
      const waitlist=data.welcomeOnly===true&&id===data.initial&&action?.to==='waitlist';
      if(!action||(!waitlist&&!states.has(action.to))||id===action.to||typeof action.label!=='string'||!action.label.trim())continue;
      const r=action.rect;
      if(Array.isArray(r)&&r.length===4&&r.every(Number.isFinite)&&r[0]>=0&&r[1]>=0&&r[2]>0&&r[3]>0&&r[0]+r[2]<=1.0001&&r[1]+r[3]<=1.0001){
        state.actions.push({rect:r,to:action.to,label:action.label.trim(),waitlist});
      }
    }
  }
  return states.has(data.initial)?{states,initial:data.initial,transitions:data.transitions??{}}:null;
}

export function createPhonePreview(stage,handset,calm,onFrame){
  const directory=new URL('./assets/app-preview/',import.meta.url);
  const {dimensions,label}=previews[handset];
  const stills=new Map();
  const touch=matchMedia('(pointer:coarse)').matches;
  const connection=navigator.connection;
  const staticOnly=()=>calm.matches||connection?.saveData||/(^|-)2g$/.test(connection?.effectiveType);
  const surface=document.createElement('canvas');
  const video=document.createElement('video');
  const controls=document.createElement('div');
  const live=document.createElement('span');
  const scale=touch?Math.min(1,540/dimensions[0]):1;
  surface.width=Math.round(dimensions[0]*scale);
  surface.height=Math.round(dimensions[1]*scale);
  const ctx=surface.getContext('2d',{alpha:false});
  if(!ctx)return null;

  video.crossOrigin='anonymous';
  video.muted=true;
  video.defaultMuted=true;
  video.playsInline=true;
  video.preload='none';
  video.setAttribute('playsinline','');
  video.setAttribute('aria-hidden','true');
  video.inert=true;
  Object.assign(video.style,{position:'absolute',width:'1px',height:'1px',opacity:'0',pointerEvents:'none'});

  controls.setAttribute('role','group');
  controls.setAttribute('aria-label','Hadithly on '+label);
  controls.hidden=true;
  const hidden={inlineSize:'1px',blockSize:'1px',padding:'0',overflow:'hidden',clipPath:'inset(50%)',whiteSpace:'nowrap'};
  Object.assign(controls.style,{position:'absolute',zIndex:'3',inset:'auto auto 10px 10px',...hidden});
  const focus=()=>Object.assign(controls.style,{inlineSize:'min(260px, calc(100% - 20px))',blockSize:'auto',padding:'.5rem',overflow:'visible',clipPath:'none',whiteSpace:'normal',color:'#fff',background:'#141414',borderRadius:'10px'});
  controls.addEventListener('focusin',focus);
  controls.addEventListener('focusout',event=>{
    if(!controls.contains(event.relatedTarget))Object.assign(controls.style,hidden);
  });
  live.setAttribute('aria-live','polite');
  live.setAttribute('aria-atomic','true');
  Object.assign(live.style,{position:'absolute',...hidden});
  stage.append(video,controls,live);

  let manifest,state,active=false,facing=false,unlocked=false,serial=0,working=false,clip=null,frame=0,started=false,attemptedLoop=null;
  let startAction;
  let lastFrame;
  const shown=()=>active&&facing&&!document.hidden;
  const paint=source=>{
    lastFrame=source;
    ctx.save();
    ctx.globalCompositeOperation='copy';
    ctx.drawImage(source,0,0,surface.width,surface.height);
    ctx.restore();
    if(state===manifest.initial&&startAction&&(!clip||clip.loop))
      paintStartLabel(ctx,source,startAction.rect,document.documentElement.lang);
    onFrame(surface);
  };
  function cancelFrame(){
    if(frame){
      if(video.cancelVideoFrameCallback)video.cancelVideoFrameCallback(frame);
      else cancelAnimationFrame(frame);
      frame=0;
    }
  }
  function nextFrame(){
    if(frame||!clip||!shown()||video.paused)return;
    const update=()=>{
      frame=0;
      if(!clip||!shown()||video.paused)return;
      if(video.readyState>=2)paint(video);
      nextFrame();
    };
    frame=video.requestVideoFrameCallback?video.requestVideoFrameCallback(update):requestAnimationFrame(update);
  }
  function stop(){
    cancelFrame();
    if(!clip)return;
    clearTimeout(clip.timer);
    clip=null;
    video.pause();
    video.removeAttribute('src');
    video.load();
  }
  function fail(current,retry=true){
    if(!current||clip!==current)return;
    if(!retry||!current.local||!shown()){current.finish();return;}
    cancelFrame();
    clearTimeout(current.timer);
    const local=current.local;
    current.local=null;
    current.attempt++;
    current.timer=setTimeout(()=>fail(current,false),2800);
    video.src=local;
    play();
  }
  function play(){
    if(!clip||!shown())return;
    const current=clip,attempt=current.attempt;
    if(!current.timer)current.timer=setTimeout(()=>fail(current),2800);
    video.play().then(()=>{
      if(clip!==current||current.attempt!==attempt)return;
      clearTimeout(current.timer);
      current.timer=0;
      if(video.readyState>=2)paint(video);
      nextFrame();
    }).catch(error=>{
      if(clip===current&&current.attempt===attempt&&shown())fail(current,error.name!=='NotAllowedError');
    });
  }
  function start(url,loop,finish){
    if(!url||staticOnly()||!shown())return false;
    stop();
    const cdn=publicAssetURL(url);
    const current={loop,finish,local:cdn?url:null,attempt:0};
    clip=current;
    current.timer=setTimeout(()=>fail(current),2800);
    video.loop=loop;
    video.src=cdn||url;
    play();
    return true;
  }
  video.addEventListener('ended',()=>{if(clip&&!clip.loop)clip.finish();});
  video.addEventListener('error',()=>fail(clip));

  function still(id){
    if(!stills.has(id)){
      const image=new Image();
      image.decoding='async';
      image.crossOrigin='anonymous';
      const local=manifest.states.get(id).still;
      const cdn=publicAssetURL(local);
      image.src=cdn||local;
      const load=image.decode().catch(error=>{
        if(!cdn)throw error;
        image.src=local;
        return image.decode();
      });
      stills.set(id,load.then(()=>image).catch(()=>{
        stills.delete(id);
        return null;
      }));
    }
    return stills.get(id);
  }
  function renderControls(restoreFocus=false){
    const actions=manifest.states.get(state).actions;
    controls.replaceChildren(...actions.map(action=>{
      const button=document.createElement('button');
      button.type='button';
      button.textContent=action===startAction?startCopy(document.documentElement.lang,touch).start:translate(action.label);
      Object.assign(button.style,{display:'block',width:'100%',minHeight:'36px',marginBlock:'.2rem',color:'#fff',background:'#252525',border:'1px solid #777',borderRadius:'8px'});
      button.addEventListener('click',()=>take(action,true));
      return button;
    }));
    controls.hidden=!active||!unlocked||!started||actions.length===0;
    if(restoreFocus&&active){
      (controls.querySelector('button')||stage).focus({preventScroll:true});
      if(controls.contains(document.activeElement))focus();
    }
  }
  function sync(){
    if(!active||!started)return;
    if(staticOnly()){
      if(clip&&!clip.loop){clip.finish();return;}
      if(clip){
        const token=serial;
        stop();
        still(state).then(img=>{if(img&&!clip&&token===serial)paint(img);});
      }
      return;
    }
    if(!shown()){
      video.pause();
      cancelFrame();
      return;
    }
    if(clip){if(video.paused)play();return;}
    const loop=manifest.states.get(state).loop;
    if(!working&&loop&&attemptedLoop!==state){
      attemptedLoop=state;
      start(loop,true,stop);
    }
  }
  async function show(id,token,restoreFocus=false){
    const image=await still(id);
    if(token!==serial)return false;
    if(!image)return false;
    state=id;
    stage.dataset.previewState=state;
    started=true;
    paint(image);
    renderControls(restoreFocus);
    return true;
  }
  function take(action,keyboard=false){
    if(!started||!active||!unlocked||working)return false;
    if(action.waitlist){
      const link=document.querySelector('.dock a[data-route="waitlist"]');
      if(link)link.click();
      else location.assign('/waitlist/');
      return true;
    }
    const token=++serial;
    const from=state;
    if(from===manifest.initial&&action.to==='home')websiteEvent('web_phone_preview_opened');
    working=true;
    attemptedLoop=null;
    stop();
    for(const button of controls.children)button.setAttribute('aria-disabled','true');
    void still(action.to);
    const finish=async()=>{
      if(token!==serial)return;
      stop();
      const displayed=await show(action.to,token,keyboard);
      if(token!==serial)return;
      if(displayed)live.textContent=translate(action.label);
      else {
        const previous=await still(from);
        if(token!==serial)return;
        if(previous)paint(previous);
        renderControls(keyboard);
      }
      working=false;
      sync();
    };
    if(!start(file(directory,manifest.transitions[from+':'+action.to]),false,finish))void finish();
    return true;
  }

  fetch(new URL(handset+'-manifest.json',directory),{mode:'same-origin',signal:AbortSignal.timeout(3000)})
    .then(response=>response.ok?response.json():null)
    .then(async data=>{
      manifest=parse(data,directory);
      if(!manifest)return;
      startAction=manifest.states.get(manifest.initial).actions.find(action=>action.to==='home');
      if(await show(manifest.initial,serial))sync();
    }).catch(()=>{});
  function updateMotion(){attemptedLoop=null;sync();}
  calm.addEventListener('change',updateMotion);
  connection?.addEventListener?.('change',updateMotion);
  document.addEventListener('visibilitychange',sync);
  window.addEventListener('hadithly:language',()=>{
    if(!started||!active||!lastFrame||working)return;
    if(lastFrame!==video||video.readyState>=2)paint(lastFrame);
    renderControls(controls.contains(document.activeElement));
  });
  return {
    active(enabled){
      active=enabled;
      controls.hidden=!enabled||!unlocked||!started||manifest.states.get(state).actions.length===0;
      if(!enabled){
        facing=false;
        unlocked=false;
        if(clip&&!clip.loop)clip.finish();
        else if(clip){
          video.pause();
          cancelFrame();
          clearTimeout(clip.timer);
          clip.timer=0;
        }
      }
      sync();
    },
    facing(value,ready){
      if(facing===value&&unlocked===ready)return;
      facing=value;
      unlocked=ready;
      controls.hidden=!ready||!active||!started||manifest.states.get(state).actions.length===0;
      sync();
    },
    isWelcome(){
      return started&&!working&&state===manifest.initial&&manifest.states.get(state).actions.some(action=>action.to==='home');
    },
    welcomeCue(){
      if(!this.isWelcome()||!unlocked||!shown())return null;
      return manifest.states.get(state).actions.find(action=>action.to==='home')?.rect??null;
    },
    tap(x,y){
      if(!started||!shown()||working)return;
      const action=manifest.states.get(state).actions.find(({rect:[l,t,w,h]})=>x>=l&&x<=l+w&&y>=t&&y<=t+h);
      if(!action||!unlocked||!active)return false;
      take(action);
      return true;
    }
  };
}
