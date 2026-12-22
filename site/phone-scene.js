import {localizeWelcomePoster,startCopy} from './preview-start-copy.js?v=full-1';
import * as THREE from './assets/three/three.module.min.js';
import { RectAreaLightUniformsLib } from './assets/three/RectAreaLightUniformsLib.js';
import { downloadedPhone } from './phone-model.js?v=r2-1';
import { handset, welcomeReady } from './device.js?v=preview-first-2';
import { loadPublicImage } from './public-media.js?v=r2-1';
import { createPhonePreview } from './phone-preview.js?v=language-toggle-1';
import {pulse} from './tactile.js?v=route-settle-1';
import { installDisplayCue } from './display-cue.js';
import {mountPhoneRotationLock,registerOpticalButton} from './glass.js?v=cold-intro-1';

const turn = [[0,179],[.45,176],[.8,163],[1,151],[1.2,132],[1.4,113],[1.6,92],[1.8,73],[2,55],[2.2,38],[2.4,21],[2.6,9],[2.8,3],[3.05,0]];
const duration = 3.14;
const idleDelay = 3000;
const returnDuration = 1000;
const dolly=[[0,6.27],[.52,6.25],[1.0,6.12],[1.6,5.84],[2.22,5.43],[2.85,5.13],[3.14,5.10]];
const near = THREE.MathUtils.smoothstep;
const cap = THREE.MathUtils.clamp;

function bezierAt(x){
  if(x<=0)return 0;
  if(x>=1)return 1;
  const axes=(t,a,b)=>3*(1-t)*(1-t)*t*a+3*(1-t)*t*t*b+t*t*t;
  let lo=0,hi=1;
  for(let i=0;i<12;i++){
    const mid=(lo+hi)/2;
    if(axes(mid,.44,.22)<x)lo=mid;
    else hi=mid;
  }
  return axes((lo+hi)/2,.08,1);
}

function relativeYaw(angle){
  return Math.atan2(Math.sin(angle),Math.cos(angle));
}

function track(keys,t){
  const right=keys.findIndex(([time])=>time>t);
  if(right<1)return right===0?keys[0][1]:keys.at(-1)[1];
  const [a,y] = keys[right-1], [b,z] = keys[right];
  const prev = keys[Math.max(0,right-2)],next = keys[Math.min(keys.length-1,right+1)];
  const dy=(z-prev[1])/(b-prev[0]);
  const dz=(next[1]-y)/(next[0]-a);
  const x=(t-a)/(b-a);
  const x2=x*x,x3=x2*x;
  return (2*x3-3*x2+1)*y+(x3-2*x2+x)*(b-a)*dy+(-2*x3+3*x2)*z+(x3-x2)*(b-a)*dz;
}

function studioLight(renderer){
  const source=document.createElement('canvas');
  source.width=256;source.height=128;
  const ctx=source.getContext('2d');
  ctx.scale(.5,.5);
  ctx.fillStyle='#17151a';ctx.fillRect(0,0,512,256);
  for(const [x,y,w,h,gain] of [[304,54,88,8,.91],[121,69,48,46,.39],[222,61,11,78,.69],[381,91,13,67,.54],[51,43,69,17,.36]]){
    ctx.save();ctx.translate(x,y);ctx.scale(w,h);
    const light=ctx.createRadialGradient(0,0,.05,0,0,1);
    light.addColorStop(0,'rgba(237,243,255,'+gain+')');
    light.addColorStop(.5,'rgba(237,243,255,'+gain*.46+')');
    light.addColorStop(1,'rgba(255,255,255,0)');
    ctx.fillStyle=light;ctx.fillRect(-1,-1,2,2);ctx.restore();
  }
  const texture=new THREE.CanvasTexture(source);
  texture.mapping=THREE.EquirectangularReflectionMapping;
  texture.colorSpace=THREE.SRGBColorSpace;
  const generator=new THREE.PMREMGenerator(renderer);
  const output=generator.fromEquirectangular(texture);
  generator.dispose();texture.dispose();
  return output;
}

const softboxes=[
  {position:[1.94,2.32,1.49],target:[0,1.22,0],size:[1.46,1.69],color:0xc9d8ff,power:11.6,glass:.41},
  {position:[-1.96,1.74,.52],target:[0,1.13,0],size:[.89,1.96],color:0xffedf1,power:8.6,glass:.48},
  {position:[-.55,2.73,3.16],target:[0,1.09,0],size:[1.26,.92],color:0xdfe9ff,power:0,glass:.11}
];

function positionSoftbox(object,panel,mirror){
  const [x,y,z]=panel.position;
  const [tx,ty,tz]=panel.target;
  object.position.set(x,mirror*y,z);
  object.up.set(0,mirror,0);
  object.lookAt(tx,mirror*ty,tz);
}

function lighting(scene,mirror=1){
  const lamps=[];
  for(const [color,power,x,y,z] of [
    [0xffe9e9,.62,-3.4,3.20,4.6],
    [0xfff2f0,.31,0,5,.4]
  ]){
    const lamp=new THREE.DirectionalLight(color,power);
    lamp.position.set(x,y*mirror,z);
    scene.add(lamp);
    lamps.push({lamp,power});
  }
  const fill=new THREE.HemisphereLight(0xffe9ef,0x5c4851,.37);
  fill.position.y=mirror;
  scene.add(fill);
  lamps.push({lamp:fill,power:.37});
  for(const panel of softboxes){
    if(!panel.power)continue;
    const lamp=new THREE.RectAreaLight(panel.color,0,...panel.size);
    positionSoftbox(lamp,panel,mirror);
    scene.add(lamp);
    lamps.push({lamp,power:panel.power});
  }
  return lamps;
}

function setGlassRig(material){
  const uniforms=material.uniforms;
  for(const [i,panel] of softboxes.entries()){
    const lamp=new THREE.RectAreaLight(panel.color,0,...panel.size);
    positionSoftbox(lamp,panel,1);
    uniforms.panelOrigins.value[i].copy(lamp.position);
    uniforms.panelRights.value[i].set(1,0,0).applyQuaternion(lamp.quaternion);
    uniforms.panelUps.value[i].set(0,1,0).applyQuaternion(lamp.quaternion);
    uniforms.panelSizes.value[i].set(...panel.size).multiplyScalar(.5);
    uniforms.panelColors.value[i].setHex(panel.color);
    uniforms.panelGlare.value[i]=panel.glass;
  }
}

function floorMaterial(target){
  return new THREE.ShaderMaterial({
    transparent:true,
    depthWrite:false,
    blending:THREE.AdditiveBlending,
    uniforms:{
      reflected:{value:target.texture},
      viewSize:{value:new THREE.Vector2()},
      heel:{value:new THREE.Vector2()}
    },
    vertexShader:`
      varying vec3 point;
      void main(){
        vec4 world=modelMatrix*vec4(position,1.0);
        point=world.xyz;
        gl_Position=projectionMatrix*viewMatrix*world;
      }
    `,
    fragmentShader:`
      uniform sampler2D reflected;
      uniform vec2 viewSize;
      uniform vec2 heel;
      varying vec3 point;
      void main(){
        vec2 uv=gl_FragCoord.xy/viewSize;
        vec2 st=vec2(1.3,2.0)/viewSize;
        vec3 ghost=texture2D(reflected,uv).rgb*.62;
        ghost+=(texture2D(reflected,uv+st).rgb+texture2D(reflected,uv-st).rgb)*.12;
        ghost+=(texture2D(reflected,uv+st*2.).rgb+texture2D(reflected,uv-st*2.).rgb)*.07;
        float drop=max(0.0,heel.y-uv.y);
        float fall=exp(-drop*5.0)*(1.0-smoothstep(.028,.078,drop));
        float nearFoot=exp(-pow(point.x/.43,2.)-pow(point.z/.14,2.));
        float room=exp(-dot(point.xz*vec2(.53,.68),point.xz*vec2(.53,.68)))*.0031;
        float coverage=1.-smoothstep(5.,19.,length(point.xz));
        gl_FragColor=vec4(ghost*fall*(.31-nearFoot*.07)+vec3(room*(1.-nearFoot*.91)),coverage);
        #include <tonemapping_fragment>
        #include <colorspace_fragment>
      }
    `
  });
}

let panelLookupsReady=false;

export async function createPhoneScene(stage){
  const canvas=stage.querySelector('canvas');
  const android=handset==='android';
  const staticScenery=document.documentElement.dataset.homeScenery==='wadi'&&!matchMedia('(forced-colors: active)').matches;
  const image=stage.querySelector('.phone-fallback img');
  if(image?.dataset.src&&!image.hasAttribute('src'))loadPublicImage(image,image.dataset.src);
  const face=new THREE.Texture(image);
  face.colorSpace=THREE.SRGBColorSpace;
  face.generateMipmaps=false;
  face.minFilter=THREE.LinearFilter;
  face.flipY=false;
  const loaded=await downloadedPhone(THREE,handset,face);
  stage.dataset.handset=handset;
  stage.dataset.modelSource=loaded?'licensed':android?'poster':'procedural';
  if(!loaded){
    face.dispose();
    stage.dataset.device='fallback';
    stage.removeAttribute('tabindex');
    return null;
  }
  let renderer;
  try{
    renderer=new THREE.WebGLRenderer({canvas,antialias:true,alpha:staticScenery,powerPreference:'high-performance'});
  }catch(error){
    face.dispose();
    throw error;
  }
  if(!panelLookupsReady){RectAreaLightUniformsLib.init();panelLookupsReady=true;}
  renderer.setClearColor(0x000000,staticScenery?0:1);
  renderer.outputColorSpace=THREE.SRGBColorSpace;
  renderer.toneMapping=THREE.ACESFilmicToneMapping;
  renderer.toneMappingExposure=1;
  const env=studioLight(renderer);
  const heading=loaded?.title||(android?'Hadithly Android preview':'Hadithly iPhone preview');
  const phone=loaded.shell;
  if(!phone?.isGroup)throw Error('Missing handset geometry');
  const screen=phone.getObjectByName('display');
  const display=screen.material;
  const displayCue=installDisplayCue(THREE,display);
  const frontGlass=phone.getObjectByName('front-glass-reflection').material;
  setGlassRig(frontGlass);
  display.color.setScalar(0);
  const scene=new THREE.Scene(), reflected=new THREE.Scene();
  const world=new THREE.Group(), duplicate=new THREE.Group(), verticalMirror=new THREE.Group();
  world.add(phone);duplicate.add(phone.clone(true));
  verticalMirror.scale.y=-1;verticalMirror.add(duplicate);
  scene.add(world);reflected.add(verticalMirror);
  scene.environment=reflected.environment=env.texture;
  const lights=lighting(scene), mapped=lighting(reflected,-1);
  const rt=new THREE.WebGLRenderTarget(1,1,{minFilter:THREE.LinearFilter,magFilter:THREE.LinearFilter,depthBuffer:true,type:renderer.extensions.has("EXT_color_buffer_float")?THREE.HalfFloatType:THREE.UnsignedByteType});
  const polished=floorMaterial(rt);
  const floor=new THREE.Mesh(new THREE.PlaneGeometry(80,80),polished);
  floor.rotation.x=-Math.PI/2;
  floor.position.y=-.001;
  if(!staticScenery)scene.add(floor);
  const camera=new THREE.PerspectiveCamera(28,1,.15,100);
  const portrait=matchMedia("(max-width: 640px)");
  const frameWidth=1.09;
  let cameraFit=1;
  const heel=new THREE.Vector3(), dims=new THREE.Vector2();
  const calm=matchMedia('(prefers-reduced-motion: reduce)');
  let width=0,height=0,t=0,last=0,id=0,visible=false,dragged=null,settled=false;
  let screenReady=false,pitch=0,aimPitch=0,handYaw=0,aimYaw=0,velocity=0;
  let gone=false,readySent=false,idleTimer=0,reset=null,entered=false,rotationLocked=false;
  const lockStyle=document.createElement('link');
  lockStyle.rel='stylesheet';
  lockStyle.href=new URL('./phone-rotation.css?v=3',import.meta.url);
  document.head.append(lockStyle);
  const lock=document.createElement('button');
  lock.type='button';
  lock.className='optical-button phone-rotation-lock';
  lock.hidden=true;
  lock.style.display='none';
  lockStyle.addEventListener('load',()=>lock.style.removeProperty('display'),{once:true});
  lock.setAttribute('aria-label','Lock phone rotation');
  lock.setAttribute('aria-controls',stage.id);
  lock.innerHTML='<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.7" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><rect x="5.5" y="10" width="13" height="10" rx="2.25"/><path class="shackle-open" d="M9 10V7a3 3 0 1 1 6 0"/><path class="shackle-closed" d="M9 10V7a3 3 0 1 1 6 0v3"/><path d="M12 14.2v1.6"/></svg>';
  const unmountLock=mountPhoneRotationLock(stage,lock);
  const unregisterLock=registerOpticalButton(lock);
  function syncRotationLock(){
    lock.hidden=!visible||gone;
    lock.disabled=!readySent;
    lock.setAttribute('aria-pressed',String(rotationLocked));
    lock.title=rotationLocked?'Unlock phone rotation':'Lock phone rotation';
    if(!gone)stage.setAttribute('aria-label',heading+(rotationLocked?'. Rotation locked.':'. Drag or use the arrow keys to rotate.'));
  }
  syncRotationLock();
  const interactive=()=>visible&&readySent&&!gone;
  const ray=new THREE.Raycaster(), pointerUV=new THREE.Vector2();
  const hint=document.createElement('span');
  hint.className='phone-gesture-hint';
  hint.setAttribute('aria-hidden','true');
  const touchHint=matchMedia('(pointer:coarse)');
  const maxYaw=()=>touchHint.matches?.92:1.14;
  const maxPitch=()=>touchHint.matches?.38:.49;
  const guideSteps={
    start:{motion:1100,hold:2300,pause:4600,next:'start'}
  };
  stage.append(hint);
  let guideKind='',guideStarted=0,guideTimer=0,guideEnd=0;
  let hintMetrics,handsetBox;

  function refreshHintMetrics(){
    if(!guideKind)return;
    const stageTop=stage.getBoundingClientRect().top;
    const footer=stage.parentElement.querySelector('.home-foot');
    hintMetrics={
      width:hint.offsetWidth,height:hint.offsetHeight,
      floor:footer ? footer.getBoundingClientRect().top-stageTop : height
    };
  }

  function positionHint(){
    if(!guideKind||!hintMetrics||!handsetBox)return;
    const {width:w,height:h,floor}=hintMetrics;
    const {left,right,bottom}=handsetBox;
    const gap=width<350?7:10;
    const x=cap((left+right-w)*.5,8,Math.max(8,width-w-8));
    const y=bottom+gap;
    hint.style.visibility=y+h<=floor-4?'visible':'hidden';
    if(hint.style.visibility==='visible'){
      hint.style.left=x+'px';
      hint.style.top=y+'px';
    }
  }

  function stopGuide(keepAngle=false,animateExit=false){
    clearTimeout(guideTimer);
    clearTimeout(guideEnd);
    const showExit=animateExit&&guideKind&&!calm.matches&&hint.style.visibility==='visible';
    guideKind='';
    guideStarted=0;
    displayCue?.paint(-1);
    delete stage.dataset.phoneGuide;
    hintMetrics=null;
    if(showExit)hint.dataset.motion='out';
    else{
      delete hint.dataset.motion;
      hint.style.visibility='hidden';
    }
    delete stage.dataset.displayCue;
  }

  function renderHint(){
    const locale=document.documentElement.lang;
    const label=startCopy(locale,touchHint.matches).hint;
    hint.dir=locale==='ar'||locale==='ur'?'rtl':'ltr';
    let letterIndex=0;
    hint.replaceChildren(...label.split(/(\s+)/).map(character=>{
      if(/^\s+$/.test(character))return character;
      const letter=document.createElement('span');
      letter.className='phone-hint-letter';
      letter.style.setProperty('--letter-index',letterIndex++);
      letter.textContent=character;
      return letter;
    }));
  }

  window.addEventListener('hadithly:language',()=>{
    if(!guideKind)return;
    renderHint();
    refreshHintMetrics();
    positionHint();
  });

  function queueGuide(kind='start',delay=1550){
    clearTimeout(guideTimer);
    if(!displayCue||!visible||calm.matches||document.hidden)return;
    guideTimer=setTimeout(()=>{
      if(!interactive()||calm.matches||document.hidden)return;
      const rect=preview?.welcomeCue();
      const facingFront=Math.abs(relativeYaw(handYaw))<.12&&Math.abs(relativeYaw(pitch))<.12;
      if(!rect||dragged||!facingFront){
        if(preview?.isWelcome())queueGuide(kind,4200);
        return;
      }
      const step=guideSteps[kind];
      guideKind=kind;
      guideStarted=performance.now();
      renderHint();
      refreshHintMetrics();
      positionHint();
      stage.dataset.phoneGuide=kind;
      hint.dataset.motion='in';
      displayCue.place(rect);
      stage.dataset.displayCue='';
      guideEnd=setTimeout(()=>{
        stopGuide(false,true);
        request();
        if(preview?.isWelcome())queueGuide(step.next,step.pause);
      },step.hold);
      request();
    },delay);
  }

  const hitZone=document.createElement('div');
  hitZone.className='phone-drag-surface';
  hitZone.setAttribute('aria-hidden','true');
  stage.append(hitZone);
  const bounds=new THREE.Box3().setFromObject(phone,true);
  const corners=[bounds.min.x,bounds.max.x].flatMap(x=>
    [bounds.min.y,bounds.max.y].flatMap(y=>[bounds.min.z,bounds.max.z].map(z=>new THREE.Vector3(x,y,z))));
  const projected=new THREE.Vector3();
  const topNormal=new THREE.Vector3();
  function placeHitZone(){
    let left=1,right=-1,top=-1,bottom=1;
    for(const corner of corners){
      projected.copy(corner).applyMatrix4(world.matrixWorld).project(camera);
      left=Math.min(left,projected.x);right=Math.max(right,projected.x);
      top=Math.max(top,projected.y);bottom=Math.min(bottom,projected.y);
    }
    const inset=(value)=>Math.max(0,50*(1-value))+'%';
    hitZone.style.inset=[inset(top),inset(right),inset(-bottom),inset(-left)].join(' ');
    handsetBox={left:(1+left)*width*.5,right:(1+right)*width*.5,top:(1-top)*height*.5,bottom:(1-bottom)*height*.5};
    positionHint();
  }
  let previewTexture;
  const preview=createPhonePreview(stage,handset,calm,source=>{
    if(!previewTexture){
      // Three.js texture storage is immutable after the first upload. The poster
      // and live canvas have different resolutions, even on the same handset.
      previewTexture=new THREE.CanvasTexture(source);
      previewTexture.colorSpace=THREE.SRGBColorSpace;
      previewTexture.generateMipmaps=false;
      previewTexture.minFilter=THREE.LinearFilter;
      previewTexture.flipY=false;
      display.map=previewTexture;
      display.needsUpdate=true;
      face.dispose();
    }else previewTexture.needsUpdate=true;
    screenReady=true;
    request();
  });

  function tapScreen(event){
    if(!preview||!interactive()||Math.cos(world.rotation.y)*Math.cos(world.rotation.x)<.35)return;
    const box=canvas.getBoundingClientRect();
    if(!box.width||!box.height)return;
    pointerUV.set((event.clientX-box.left)/box.width*2-1,1-(event.clientY-box.top)/box.height*2);
    ray.setFromCamera(pointerUV,camera);
    const uv=ray.intersectObject(screen,false)[0]?.uv;
    if(uv&&preview.tap(uv.x,uv.y)&&event.pointerType==='touch')pulse();
  }

  function clearIdle(){
    clearTimeout(idleTimer);
    idleTimer=0;
  }

  function haltReturn(){
    clearIdle();
    reset=null;
    delete stage.dataset.returning;
    aimYaw=handYaw;
    aimPitch=pitch;
    velocity=0;
  }

  function startReturn(){
    clearIdle();
    handYaw=aimYaw=relativeYaw(handYaw);
    pitch=aimPitch=relativeYaw(pitch);
    velocity=0;
    last=0;
    if(calm.matches||(Math.abs(handYaw)<.003&&Math.abs(pitch)<.003)){
      pitch=aimPitch=handYaw=aimYaw=0;
      reset=null;
      delete stage.dataset.returning;
    }else{
      reset={yaw:handYaw,pitch,elapsed:0};
      stage.dataset.returning='';
    }
    request();
  }

  function scheduleReturn(){
    clearIdle();
    if(!interactive()||rotationLocked||calm.matches||dragged||document.hidden)return;
    if(Math.abs(relativeYaw(aimYaw))<.003&&Math.abs(relativeYaw(aimPitch))<.003)return;
    idleTimer=setTimeout(()=>{
      idleTimer=0;
      if(!interactive()||rotationLocked||calm.matches||dragged||document.hidden)return;
      startReturn();
    },idleDelay);
  }

  lock.addEventListener('click',event=>{
    if(!interactive())return;
    rotationLocked=!rotationLocked;
    if(rotationLocked){
      clearDrag();
      startReturn();
    }
    syncRotationLock();
    if(event.detail)pulse();
  });

  function clearDrag(){
    if(!dragged)return;
    const {id:pointer}=dragged;
    dragged=null;
    delete stage.dataset.dragging;
    if(stage.hasPointerCapture(pointer))stage.releasePointerCapture(pointer);
  }

  function finishIntro(fallback=false){
    if(!visible||readySent)return;
    readySent=true;
    stage.dataset.phase='settled';
    syncRotationLock();
    stage.removeAttribute('aria-busy');
    if(!fallback){
      if(!reset)scheduleReturn();
      queueGuide();
    }
    stage.dispatchEvent(new CustomEvent('phone-intro-ready',{bubbles:true,detail:{fallback,screenReady}}));
  }

  function beginIntro(){
    stopGuide();
    clearDrag();
    haltReturn();
    t=0;last=0;settled=false;readySent=false;
    preview?.facing(false,false);
    pitch=aimPitch=handYaw=aimYaw=0;
    stage.setAttribute('aria-busy','true');
    if(calm.matches)delete stage.dataset.phase;
    else{
      stage.dataset.phase='intro';
    }
    request();
  }

  function request(){
    if(!id&&visible&&!gone&&!document.hidden)id=requestAnimationFrame(draw);
  }

  function resize(){
    width=stage.clientWidth;height=stage.clientHeight;
    if(!width||!height)return;
    const pixelBudget=width>760?2.45e6:1.2e6;
    const ratio=Math.min(devicePixelRatio,1.8,Math.sqrt(pixelBudget/(width*height)));
    renderer.setPixelRatio(ratio);
    renderer.setSize(width,height,false);
    renderer.getDrawingBufferSize(dims);
    if(!staticScenery)rt.setSize(Math.max(1,Math.round(dims.x*.63)),Math.max(1,Math.round(dims.y*.63)));
    polished.uniforms.viewSize.value.copy(dims);
    camera.aspect=width/height;
    const visibleWidth=Math.max(1,width-12);
    const fitDistance=frameWidth*height/(2*Math.tan(THREE.MathUtils.degToRad(camera.fov/2))*visibleWidth);
    cameraFit=portrait.matches?Math.max(width<520?1.035:1,fitDistance/dolly.at(-1)[1]):1;
    camera.updateProjectionMatrix();
    const footer=stage.parentElement.querySelector('.home-foot');
    if(footer){
      const stageTop=stage.getBoundingClientRect().top;
      const available=footer.getBoundingClientRect().top-stageTop-(width<350?24:27);
      for(let i=0;i<5;i++){
        camera.position.set(.02,1.225,dolly.at(-1)[1]*cameraFit);
        camera.lookAt(0,1.05,0);
        camera.updateMatrixWorld();
        const frameBottom=Math.max(...corners.map(({x,y,z})=>(1-projected.set(x,y+1.008,z).project(camera).y)*height*.5));
        if(frameBottom<=available||available<height*.60)break;
        cameraFit*=1.025;
      }
    }
    refreshHintMetrics();
    request();
  }

  function signal(now){
    const playing=!calm.matches&&!settled;
    const elapsed=last?(now-last)/1000:0;
    const dt=Math.min(elapsed,.054);
    last=now;
    if(playing)t=Math.min(duration,t+elapsed);
    else t=duration;
    settled=t>=duration;

    if(reset){
      reset.elapsed+=elapsed*1000;
      const progress=Math.min(reset.elapsed/returnDuration,1);
      const remainder=1-bezierAt(progress);
      handYaw=aimYaw=reset.yaw*remainder;
      pitch=aimPitch=reset.pitch*remainder;
      if(progress===1){
        reset=null;
        delete stage.dataset.returning;
      }
    }else if(settled){
      if(!dragged&&Math.abs(velocity)>.005){
        aimYaw=cap(aimYaw+velocity*dt,-maxYaw(),maxYaw());
        velocity*=Math.exp(-dt*6.5);
      }
      const spring=calm.matches||!dt?1:1-Math.exp(-dt*14);
      handYaw+=(aimYaw-handYaw)*spring;
      pitch+=(aimPitch-pitch)*spring;
    }
    return {t,playing:playing&&!settled};
  }

  function paint(x){
    const push=near(x,.43,2.87);
    const reveal=near(x,.11,.59);
    const turnY=THREE.MathUtils.degToRad(track(turn,x));
    const sway=.064*Math.sin(turnY);
    world.position.set(sway,1.008,0);
    world.rotation.set(pitch,-turnY+handYaw,0);
    duplicate.position.copy(world.position);
    duplicate.rotation.copy(world.rotation);
    camera.position.set(.02+.04*Math.sin(turnY),1.27-.045*push,track(dolly,x)*cameraFit);
    camera.lookAt(0,1.05,0);
    camera.updateMatrixWorld();
    world.updateMatrixWorld();
    placeHitZone();
    heel.set(sway,0,0).project(camera);
    polished.uniforms.heel.value.set(heel.x*.5+.5,heel.y*.5+.5);
    frontGlass.uniforms.studioExposure.value=reveal;
    for(let i=0;i<lights.length;i++){
      lights[i].lamp.intensity=lights[i].power*reveal;
      mapped[i].lamp.intensity=mapped[i].power*reveal*.9;
    }
    scene.environmentIntensity=reflected.environmentIntensity=reveal*.65;
    const displayGain=screenReady?near(x,2.69,3.04):0;
    display.color.setScalar(displayGain**2.2);
    frontGlass.uniforms.displayGain.value=displayGain;
    if(!staticScenery){
      renderer.setRenderTarget(rt);
      renderer.render(reflected,camera);
      renderer.setRenderTarget(null);
    }
    renderer.render(scene,camera);
  }

  function draw(now){
    id=0;
    if(!visible||!width||!height||gone)return;
    const first=!last;
    const time=signal(now);
    const x=time.t;
    if(guideKind&&!preview?.isWelcome())stopGuide();
    if(guideStarted){
      const progress=cap((now-guideStarted)/guideSteps[guideKind].motion,0,1);
      displayCue.paint(progress===1?-1:progress);
      if(progress===1){
        guideStarted=0;
        delete stage.dataset.displayCue;
          }
    }
    paint(x);
    if(stage.dataset.device!=='ready'){
      stage.dataset.device='ready';
      delete stage.dataset.posterPreview;
    }
    if(first)last=performance.now();
    const facing=Math.cos(world.rotation.y)*Math.cos(world.rotation.x);
    const end=topNormal.set(0,1,0).applyQuaternion(world.quaternion).z;
    const side=end>.86?'top':end<-.86?'bottom':facing<-.18?'rear':facing>.18?'front':'edge';
    if(stage.dataset.side!==side)stage.dataset.side=side;
    if(settled)finishIntro();
    preview?.facing(interactive()&&facing>.35&&!dragged?.moved,interactive());
    if(time.playing||reset||guideStarted||(Math.abs(velocity)>.006&&!dragged)||Math.abs(aimYaw-handYaw)>.0015||Math.abs(aimPitch-pitch)>.0015)request();
  }

  stage.addEventListener('hadithly:replay-splash',()=>{
    if(!interactive()||rotationLocked||calm.matches||dragged)return;
    beginIntro();
    syncRotationLock();
  });

  stage.addEventListener('pointerdown',event=>{
    if(!interactive()||dragged||event.button!==0||!event.isPrimary||(event.target!==canvas&&event.target!==stage&&event.target!==hitZone))return;
    stopGuide(true);
    if(!rotationLocked)haltReturn();
    const touch=event.pointerType==='touch';
    const turnDistance=cap(width*.54,200,390);
    dragged={id:event.pointerId,x:event.clientX,y:event.clientY,time:performance.now(),moved:false,tilt:!touch||event.target===hitZone,turnPerPixel:1.55/turnDistance,pitchPerPixel:.82/cap(height*.42,190,380)};
    stage.setPointerCapture(event.pointerId);
    request();
  });
  stage.addEventListener('pointermove',event=>{
    if(!dragged||event.pointerId!==dragged.id)return;
    const now=performance.now();
    if(!dragged.moved){
      if(Math.hypot(event.clientX-dragged.x,event.clientY-dragged.y)<7)return;
      dragged.moved=true;
      if(!rotationLocked)stage.dataset.dragging='';
    }
    if(rotationLocked)return;
    const step=(event.clientX-dragged.x)*dragged.turnPerPixel;
    aimYaw=cap(aimYaw+step,-maxYaw(),maxYaw());
    if(dragged.tilt)aimPitch=cap(aimPitch+(event.clientY-dragged.y)*dragged.pitchPerPixel,-maxPitch(),maxPitch());
    velocity=calm.matches?0:cap(step/Math.max(.016,(now-dragged.time)/1000),-.38,.38);
    dragged.x=event.clientX;dragged.y=event.clientY;dragged.time=now;
    request();
  });
  function release(event){
    if(!dragged||dragged.id!==event.pointerId)return;
    if(event.type!=='pointerup'||performance.now()-dragged.time>65)velocity=0;
    if(event.type==='pointerup'&&!dragged.moved)tapScreen(event);
    clearDrag();
    scheduleReturn();
    if(preview?.isWelcome())queueGuide('start',4700);
    request();
  }
  stage.addEventListener('pointerup',release);
  stage.addEventListener('pointercancel',release);
  stage.addEventListener('lostpointercapture',release);
  stage.addEventListener('keydown',event=>{
    if(event.target!==stage||!['ArrowLeft','ArrowRight','ArrowUp','ArrowDown','Home'].includes(event.key))return;
    if(!interactive()||rotationLocked||dragged)return;
    event.preventDefault();
    stopGuide(true);
    if(reset)haltReturn();
    else{clearIdle();velocity=0;}
    const turnStep=Math.PI/(event.shiftKey?4:12);
    if(event.key==='ArrowLeft')aimYaw-=turnStep;
    if(event.key==='ArrowRight')aimYaw+=turnStep;
    if(event.key==='ArrowUp')aimPitch-=turnStep;
    if(event.key==='ArrowDown')aimPitch+=turnStep;
    if(event.key==='Home'){
      aimYaw=handYaw+relativeYaw(-handYaw);
      aimPitch=pitch+relativeYaw(-pitch);
    }
    aimYaw=cap(aimYaw,-maxYaw(),maxYaw());
    aimPitch=cap(aimPitch,-maxPitch(),maxPitch());
    scheduleReturn();
    if(preview?.isWelcome())queueGuide('start',4700);
    request();
  });
  calm.addEventListener('change',()=>{
    if(calm.matches){
      stopGuide();
      if(rotationLocked)startReturn();
      else haltReturn();
      if(!readySent){
        t=duration;
        settled=true;
      }
    }else {
      scheduleReturn();
      if(preview?.isWelcome())queueGuide('start',4700);
    }
    request();
  });
  document.addEventListener('visibilitychange',()=>{
    last=0;
    if(document.hidden){
      stopGuide();
      clearIdle();
      cancelAnimationFrame(id);
      id=0;
    }else{
      if(!reset)scheduleReturn();
      if(preview?.isWelcome())queueGuide('start',4700);
      request();
    }
  });
  canvas.addEventListener('webglcontextlost',()=>{
    gone=true;
    unregisterLock();
    unmountLock();
    stopGuide();
    preview?.active(false);
    clearDrag();
    haltReturn();
    cancelAnimationFrame(id);
    id=0;
    stage.dataset.device='fallback';
    void localizeWelcomePoster(stage,handset);
    stage.removeAttribute('tabindex');
    stage.removeAttribute('aria-label');
    syncRotationLock();
    finishIntro(true);
  },{once:true});
  const size=new ResizeObserver(resize);
  size.observe(stage);
  if(image)welcomeReady(image).then(()=>{
    screenReady=true;
    face.needsUpdate=true;
    request();
  }).catch(()=>{});
  resize();
  if(width&&height){
    await Promise.all([renderer.compileAsync(scene,camera),renderer.compileAsync(reflected,camera)]);
  }
  return {
    active(enabled,{intro=true}={}){
      if(visible===enabled)return;
      visible=enabled;
      preview?.active(enabled&&!gone);
      if(enabled){
        if(gone){
          readySent=false;
          finishIntro(true);
        }else{
          if(!entered&&intro)beginIntro();
          else{
            t=duration;
            settled=true;
            readySent=false;
            last=0;
          }
          entered=true;
          resize();
        }
      }else{
        stopGuide();
        clearDrag();
        clearIdle();
        velocity=0;
        if(!reset){
          aimYaw=handYaw;
          aimPitch=pitch;
        }
        cancelAnimationFrame(id);
        id=0;
        stage.removeAttribute('aria-busy');
      }
      syncRotationLock();
    }
  };
}
