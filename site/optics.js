const fragment=`#version 300 es
precision highp float;
uniform sampler2D scene,waves,glyphs;
uniform vec4 bounds,rail;
uniform vec2 resolution,crop,simSize,drift;
uniform float radius,kind,lift,clarity,screenScale,pressure,scenery;
out vec4 pixel;
float luminance(vec2 pt,float lod){
  vec2 uv=(pt/resolution-.5)*crop+.5;
  return scenery*dot(textureLod(scene,clamp(uv,0.,1.),lod).rgb,vec3(.213,.715,.072));
}
float field(vec2 p){return texture(waves,clamp(p,0.,1.)).r;}
float ink(vec2 p){
  vec2 uv=(p-rail.xy)/rail.zw;
  return texture(glyphs,clamp(uv,0.,1.)).a;
}
void main(){
  vec2 xy=vec2(gl_FragCoord.x,resolution.y-gl_FragCoord.y);
  vec2 size=bounds.zw*.5;
  vec2 local=xy-bounds.xy-size;
  float r=min(radius,min(size.x,size.y));
  vec2 q=local-clamp(local,r-size,size-r);
  float inside=r-length(q);
  bool lens=kind==2.;
  float alpha=smoothstep(-.9,.9,inside)*clarity;
  if(alpha<.001){
    if(lens && inside>-6.*screenScale){
      pixel=vec4(0,0,0,.16*clarity*exp(inside/(2.4*screenScale)));
      return;
    }
    discard;
  }
  bool bar=kind==1.;
  vec2 uv=.5+.5*local/size;
  vec2 d=1./simSize;
  vec2 slope=vec2(0.);
  if(pressure>.001){
    slope=vec2(field(uv+vec2(d.x,0))-field(uv-vec2(d.x,0)),
               field(uv+vec2(0,d.y))-field(uv-vec2(0,d.y)))*pressure;
  }
  float depth=clamp(inside/r,0.,1.);
  float shoulder=pow(1.-depth,3.);
  vec2 curved=q/r;
  vec2 Nxy=curved*shoulder*(lens?1.34:.89)+slope*1.35;
  Nxy+=local/size*(lens ? .47+.35*lift : .091);
  vec3 transmitted=refract(vec3(0,0,-1),normalize(vec3(Nxy,1.)),1./1.46);
  vec2 ray=transmitted.xy/max(.25,-transmitted.z);
  vec2 through=xy+ray*(lens?1.18:.74)*r;
  float backing=luminance(through,(lens?2.05:3.66));
  vec2 stepSize=vec2(7.,4.)*screenScale;
  vec2 side=vec2(-stepSize.y,stepSize.x);
  float diffuse=.25*(luminance(xy+stepSize,4.)+luminance(xy-stepSize,4.)+
                     luminance(xy+side,4.)+luminance(xy-side,4.));
  float light=mix(backing,diffuse,lens?.23:.69);
  float tone=.078+light*.256+.013*(1.-uv.y);
  tone+=.007*shoulder+.019*pressure*exp(-abs(inside-screenScale)/screenScale);
  if(lens){
    vec2 platePoint=xy+ray*(.86+.16*lift)*r/(1.+1.45*shoulder);
    float glyph=ink(platePoint-drift*screenScale*.33);
    vec2 plate=abs(platePoint-rail.xy-rail.zw*.5);
    float plateR=rail.z*.5;
    float boundary=plateR-length(vec2(plate.x,max(0.,plate.y-rail.w*.5+plateR)));
    float transmission=smoothstep(-2.*screenScale,2.*screenScale,boundary);
    float focused=luminance(through,.45);
    float behind=mix(focused,.74*light+.26*focused,transmission);
    // Keep rest and tab travel neutral. At press, let the light through the lifted lens.
    float held=clamp(lift,0.,1.);
    float rest=.246+.038*behind+.012*(1.-uv.y);
    float lifted=.179+.345*behind+.071*held+.026*(1.-uv.y);
    lifted+=.025*transmission+.015*shoulder;
    tone=mix(rest,lifted,held);
    tone-=.086*exp(-abs(boundary)/(screenScale*2.75))*lift;
    tone+=.029*slope.y;
    tone=mix(min(tone,.426),1.,glyph);
  }else{
    tone+=.070*pressure;
    tone=min(tone,.38);
    if(bar)tone=mix(tone,.925,ink(xy));
  }
  pixel=vec4(vec3(tone)*alpha,alpha);
}`;
const vertex=`#version 300 es
in vec2 corner;
uniform vec2 resolution;
uniform vec4 bounds;
void main(){
  vec2 c=bounds.xy-10.+(bounds.zw+20.)*corner;
  gl_Position=vec4(c/resolution*vec2(2.,-2.)+vec2(-1.,1.),0,1);
}`;

// Damped wave equation on the fluid surface. Gradient in the shader changes the surface normal.
function liquid(){
  const width=24,height=56,N=width*height;
  let a=new Float32Array(N),b=new Float32Array(N),work=new Float32Array(N);
  const bytes=new Uint8Array(N).fill(128);
  let time=0,until=0;
  function poke(u,v,strength){
    const x=u*(width-1),y=v*(height-1);
    for(let j=1;j<height-1;j++)for(let i=1;i<width-1;i++){
      const r=((i-x)**2)*.128+((j-y)**2)*.062;
      if(r<6)a[j*width+i]+=strength*Math.exp(-r);
    }
    const now=performance.now();
    if(now>=until)time=now-10;
    until=now+840;
  }
  function integrate(now){
    if(!until)return false;
    if(now>until){a.fill(0);b.fill(0);bytes.fill(128);until=0;return true;}
    time=Math.max(now-48,time);
    while(time+8<=now){
      time+=8;
      for(let y=1;y<height-1;y++)for(let i=y*width+1;i<(y+1)*width-1;i++){
        const lap=a[i-1]+a[i+1]+a[i-width]+a[i+width]-4*a[i];
        work[i]=(a[i]+(a[i]-b[i])*.898+.276*lap)*.996;
        bytes[i]=Math.max(0,Math.min(255,Math.round(128+work[i]*128)));
      }
      [a,b,work]=[work,a,b];
    }
    return true;
  }
  return {poke,integrate,width,height,bytes};
}

function drawRailIcons(bar){
  const bitmap=document.createElement('canvas');
  bitmap.width=200;bitmap.height=552;
  const context=bitmap.getContext('2d');
  context.scale(4,4);
  context.strokeStyle=context.fillStyle='#fff';
  bar.querySelectorAll('a svg').forEach((icon,index)=>{
    context.save();
    context.translate(25,25+44*index);
    context.scale(17/24,17/24);context.translate(-12,-12);
    context.lineWidth=Number(icon.getAttribute('stroke-width')||1);
    context.lineCap=icon.getAttribute('stroke-linecap')||'butt';
    for(const child of icon.children){
      const path=child.localName==='rect'?new Path2D():new Path2D(child.getAttribute('d'));
      if(child.localName==='rect'){
        path.roundRect(...['x','y','width','height','rx'].map(k=>Number(child.getAttribute(k))));
      }
      context.lineJoin=child.getAttribute('stroke-linejoin')||'miter';
      if(child.hasAttribute('fill'))context.fill(path);
      else context.stroke(path);
    }
    context.restore();
  });
  return bitmap;
}

export function makeOptics({bar,lens,audio,motion}){
  const none=matchMedia('(prefers-reduced-transparency:reduce), (forced-colors:active)');
  const calm=matchMedia('(prefers-reduced-motion:reduce)');
  const root=document.documentElement;
  const canvas=document.createElement('canvas');
  canvas.className='optics';canvas.ariaHidden='true';document.body.prepend(canvas);
  const wave=liquid();
  let gl,program,values={},tex,water,icons,source,callback,request,dirty=true;
  let pressure=0,amount=0,selected=null,drift=[0,0],decay=0,failed=false;
  let sceneBlend=0,blendFrom=0,blendStart=0,blendGoal=0;
  function shader(type,source){
    const sh=gl.createShader(type);
    gl.shaderSource(sh,source);gl.compileShader(sh);
    if(!gl.getShaderParameter(sh,gl.COMPILE_STATUS))throw Error(gl.getShaderInfoLog(sh));
    gl.attachShader(program,sh);gl.deleteShader(sh);
  }
  function init(){
    gl=canvas.getContext('webgl2',{antialias:false,alpha:true,depth:false,stencil:false,premultipliedAlpha:true,powerPreference:'low-power'});
    if(!gl)return false;
    program=gl.createProgram();
    shader(gl.VERTEX_SHADER,vertex);shader(gl.FRAGMENT_SHADER,fragment);
    gl.linkProgram(program);
    if(!gl.getProgramParameter(program,gl.LINK_STATUS))throw Error(gl.getProgramInfoLog(program));
    gl.useProgram(program);
    const verts=gl.createBuffer();gl.bindBuffer(gl.ARRAY_BUFFER,verts);
    gl.bufferData(gl.ARRAY_BUFFER,new Float32Array([0,0,1,0,0,1,1,1]),gl.STATIC_DRAW);
    const attr=gl.getAttribLocation(program,'corner');
    gl.enableVertexAttribArray(attr);gl.vertexAttribPointer(attr,2,gl.FLOAT,false,0,0);
    for(const n of 'scene waves glyphs resolution crop bounds rail simSize radius kind pressure lift clarity screenScale drift scenery'.split(' '))values[n]=gl.getUniformLocation(program,n);
    tex=gl.createTexture();water=gl.createTexture();
    icons=gl.createTexture();
    [tex,water,icons].forEach((texture,i)=>{
      gl.activeTexture(gl.TEXTURE0+i);gl.bindTexture(gl.TEXTURE_2D,texture);
      for (const axis of [gl.TEXTURE_WRAP_S,gl.TEXTURE_WRAP_T])gl.texParameteri(gl.TEXTURE_2D,axis,gl.CLAMP_TO_EDGE);
      gl.texParameteri(gl.TEXTURE_2D,gl.TEXTURE_MAG_FILTER,gl.LINEAR);
      gl.texParameteri(gl.TEXTURE_2D,gl.TEXTURE_MIN_FILTER,i?gl.LINEAR:gl.LINEAR_MIPMAP_LINEAR);
    });
    gl.activeTexture(gl.TEXTURE0);
    gl.texImage2D(gl.TEXTURE_2D,0,gl.RGBA,1,1,0,gl.RGBA,gl.UNSIGNED_BYTE,new Uint8Array([0,0,0,255]));
    gl.activeTexture(gl.TEXTURE2);
    gl.uniform1i(values.scene,0);gl.uniform1i(values.waves,1);gl.uniform1i(values.glyphs,2);
    gl.texImage2D(gl.TEXTURE_2D,0,gl.RGBA,gl.RGBA,gl.UNSIGNED_BYTE,drawRailIcons(bar));
    gl.generateMipmap(gl.TEXTURE_2D);
    gl.texParameteri(gl.TEXTURE_2D,gl.TEXTURE_MIN_FILTER,gl.LINEAR_MIPMAP_LINEAR);
    gl.activeTexture(gl.TEXTURE1);
    gl.uniform2f(values.simSize,wave.width,wave.height);
    gl.texImage2D(gl.TEXTURE_2D,0,gl.R8,wave.width,wave.height,0,gl.RED,gl.UNSIGNED_BYTE,wave.bytes);
    gl.enable(gl.BLEND);gl.blendFunc(gl.ONE,gl.ONE_MINUS_SRC_ALPHA);
    return true;
  }
  function clear(){
    root.removeAttribute('data-optics');canvas.hidden=true;
  }
  function draw(now){
    request=0;
    if(none.matches||document.hidden||failed)return clear();
    if(!gl&&!init()){failed=true;return clear();}
    const ratio=Math.min(devicePixelRatio,1.65,Math.sqrt(1950000/(innerWidth*innerHeight)));
    const w=Math.ceil(innerWidth*ratio),h=Math.ceil(innerHeight*ratio);
    if(canvas.width!==w||canvas.height!==h){canvas.width=w;canvas.height=h;}
    canvas.hidden=false;
    const sw=source?.videoWidth||source?.naturalWidth||w,sh=source?.videoHeight||source?.naturalHeight||h;
    const mix=calm.matches?1:Math.min(1,Math.max(0,(now-blendStart)/420));
    sceneBlend=blendFrom+(blendGoal-blendFrom)*(1-(1-mix)**2);
    gl.uniform1f(values.scenery,sceneBlend);
    if(mix<1&&blendFrom!==blendGoal)schedule();
    const cover=Math.max(w/sw,h/sh);
    gl.viewport(0,0,w,h);gl.clearColor(0,0,0,0);gl.clear(gl.COLOR_BUFFER_BIT);
    gl.uniform2f(values.resolution,w,h);gl.uniform2f(values.crop,w/(sw*cover),h/(sh*cover));
    gl.uniform1f(values.screenScale,ratio);
    if(dirty&&source){
      gl.activeTexture(gl.TEXTURE0);
      gl.texImage2D(gl.TEXTURE_2D,0,gl.RGBA,gl.RGBA,gl.UNSIGNED_BYTE,source);
      gl.generateMipmap(gl.TEXTURE_2D);dirty=false;
    }
    if(wave.integrate(now)){
      gl.activeTexture(gl.TEXTURE1);
      gl.texSubImage2D(gl.TEXTURE_2D,0,0,0,wave.width,wave.height,gl.RED,gl.UNSIGNED_BYTE,wave.bytes);
      if(!calm.matches)schedule();
    }
    const flex=calm.matches?0:Math.max(pressure,Math.max(0,(decay-now)/560));
    const boxRail=bar.getBoundingClientRect();
    gl.uniform4f(values.rail,boxRail.x*ratio,boxRail.y*ratio,boxRail.width*ratio,boxRail.height*ratio);
    function layer(el,kind){
      if(!el||el.hidden||getComputedStyle(el).visibility==='hidden')return;
      let alpha=1;
      for(let owner=el;owner && owner!==document.body;owner=owner.parentElement){
        alpha*=Number(getComputedStyle(owner).opacity);
      }
      if(alpha<.001)return;
      const box=el.getBoundingClientRect();
      if(box.width<1||box.height<1||box.bottom<=0||box.top>=innerHeight)return;
      const active=el===selected||(selected===bar&&el===lens);
      const radius=Math.min(box.width,box.height)*.5;
      gl.uniform4f(values.bounds,box.left*ratio,box.top*ratio,box.width*ratio,box.height*ratio);

      gl.uniform1f(values.radius,(radius||22)*ratio);
      gl.uniform1f(values.kind,kind);
      gl.uniform1f(values.lift,el===lens||el===bar?amount:active?flex*.6:0);
      gl.uniform1f(values.pressure,active?flex:0);
      gl.uniform1f(values.clarity,alpha);
      gl.uniform2f(values.drift,active?drift[0]:0,active?drift[1]:0);
      gl.drawArrays(gl.TRIANGLE_STRIP,0,4);
    }
    if(!document.body.hasAttribute('data-keyboard')){
      layer(bar,1);layer(lens,2);layer(audio,4);layer(motion,4);
    }
    if(!root.hasAttribute('data-optics'))root.dataset.optics='live';
    if(now<decay)schedule();
  }
  function schedule(){
    if(!request&&!failed)request=requestAnimationFrame(now=>{
      try{draw(now);}catch(error){failed=true;clear();console.warn('Using translucent fallback',error.message);}
    });
  }
  let sampleTime=-Infinity;
  function unhook(){
    if(callback&&source?.cancelVideoFrameCallback)source.cancelVideoFrameCallback(callback);
    else if(callback)clearTimeout(callback);
    callback=null;
  }
  function watch(){
    if(!source?.videoWidth||none.matches||failed)return;
    const tick=()=>{
      const now=performance.now();
      // The 24 fps movie always plays natively. Reuse the texture between changes in the light.
      if(!document.hidden && now-sampleTime>(source.loop?135:65)){
        dirty=true;sampleTime=now;schedule();
      }
      watch();
    };
    if(source.requestVideoFrameCallback)callback=source.requestVideoFrameCallback(tick);
    else callback=setTimeout(tick,1000/24);
  }
  document.addEventListener('canyon:media',event=>{
    unhook();source=event.detail;dirty=true;
    const next=Number(!!source);
    if(next!==blendGoal){
      blendFrom=sceneBlend;blendGoal=next;blendStart=performance.now();
    }
    schedule();watch();
  });
  canvas.addEventListener('webglcontextlost',e=>{e.preventDefault();failed=true;unhook();clear();});
  canvas.addEventListener('webglcontextrestored',()=>{gl=null;failed=false;dirty=true;schedule();watch();});
  none.addEventListener('change',()=>{unhook();schedule();watch();});
  window.addEventListener('resize',schedule);
  window.addEventListener('scroll',schedule,{passive:true});
  window.addEventListener('hadithly:view',()=>{
    schedule();
  });
  // Glass is drawn behind the DOM. Follow each element's actual opacity and bounds
  // through the staggered entry, even on a paused movie or a static poster.
  let until=0;
  function animateFor(ms){
    const now=performance.now(), running=now<until;
    until=Math.max(until,now+ms);
    if(running)return;
    const tick=()=>{schedule();if(performance.now()<until)requestAnimationFrame(tick);};
    tick();
  }
  document.addEventListener('animationstart',e=>{
    if(/^(route-|wordmark-|timeline-)/.test(e.animationName))animateFor(730);
  });
  document.addEventListener('animationend',schedule);
  window.visualViewport?.addEventListener('resize',schedule);
  document.addEventListener('visibilitychange',schedule);
  const ro=new ResizeObserver(schedule);
  for(const el of [bar,lens,audio,motion])if(el)ro.observe(el);
  return {
    refresh:schedule,
    render(lift,shift=0){amount=lift;drift=[0,shift];schedule();},
    press(el,x,y,power){
      if(calm.matches||none.matches)return;
      selected=el;pressure=power;
      decay=performance.now()+(power?0:395);
      wave.poke(x,y,power ? .146 : -.08);schedule();
    },
    follow(x,y){if(pressure)wave.poke(x,y,.032);schedule();}
  };
}
