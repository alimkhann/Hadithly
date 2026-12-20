import {readPublicAsset} from './public-media.js?v=r2-1';

function studioGlass(THREE){
  return new THREE.ShaderMaterial({
    transparent:true,depthWrite:false,
    uniforms:{
      studioExposure:{value:0},displayGain:{value:0},
      panelOrigins:{value:Array.from({length:3},()=>new THREE.Vector3())},
      panelRights:{value:Array.from({length:3},()=>new THREE.Vector3())},
      panelUps:{value:Array.from({length:3},()=>new THREE.Vector3())},
      panelSizes:{value:Array.from({length:3},()=>new THREE.Vector2())},
      panelColors:{value:Array.from({length:3},()=>new THREE.Color())},
      panelGlare:{value:[0,0,0]}
    },
    vertexShader:`
      varying vec3 glassPoint;
      varying vec3 glassNormal;
      void main(){
        vec4 world=modelMatrix*vec4(position,1.);
        glassPoint=world.xyz;
        glassNormal=normalize(mat3(modelMatrix)*normal);
        gl_Position=projectionMatrix*viewMatrix*world;
      }
    `,
    fragmentShader:`
      uniform float studioExposure;
      uniform float displayGain;
      uniform vec3 panelOrigins[3];
      uniform vec3 panelRights[3];
      uniform vec3 panelUps[3];
      uniform vec2 panelSizes[3];
      uniform vec3 panelColors[3];
      uniform float panelGlare[3];
      varying vec3 glassPoint;
      varying vec3 glassNormal;
      float panelSample(vec3 ray,vec3 origin,int i){
        vec3 axis=normalize(cross(panelRights[i],panelUps[i]));
        float facing=dot(ray,axis);
        float travel=dot(panelOrigins[i]-origin,axis)/max(facing,.004);
        vec3 hit=origin+ray*travel-panelOrigins[i];
        vec2 coordsOnPanel=abs(vec2(dot(hit,panelRights[i]),dot(hit,panelUps[i])));
        vec2 halfSize=panelSizes[i];
        vec2 rolloff=halfSize*vec2(.37,.29);
        vec2 mask=1.-smoothstep(halfSize-rolloff,halfSize+rolloff,coordsOnPanel);
        return mask.x*mask.y*step(.004,facing)*step(.008,travel);
      }
      void main(){
        vec3 p=glassPoint,n=normalize(glassNormal),eye=cameraPosition;
        if(p.y<0.){p.y=-p.y;n.y=-n.y;eye.y=-eye.y;}
        vec3 view=normalize(eye-p);
        vec3 reflected=reflect(-view,n);
        vec3 lightColor=vec3(0.);
        float amount=0.;
        for(int i=0;i<3;i++){
          float hit=panelSample(reflected,p,i)*panelGlare[i];
          amount+=hit;
          lightColor+=panelColors[i]*hit;
        }
        float grazing=pow(1.-max(0.,dot(view,n)),3.);
        float alpha=studioExposure*amount*(.88+grazing*.23)*(1.-displayGain*.34);
        gl_FragColor=vec4(lightColor/max(amount,.001),min(alpha,.57));
        #include <colorspace_fragment>
      }
    `
  });
}

const models={
  android:{url:'/assets/handsets/samsung-galaxy-s26-ultra.glb',title:'Samsung Galaxy S26 Ultra preview, not endorsed by Samsung',axis:'z',direction:1},
  iphone:{url:'/assets/handsets/iphone-18-pro-max.glb',title:'iPhone 18 Pro Max preview, not endorsed by Apple',axis:'y',direction:-1}
};

let chosen;
export function preparePhone(device){
  const source=models[device];
  if (!source) return;
  if (chosen?.device === device) return chosen.pending;
  const pending=Promise.all([
    import('./assets/three/loaders/GLTFLoader.js'),
    import('./assets/meshopt/decoder.js'),
    readPublicAsset(source.url,response=>response.arrayBuffer(),{signal:AbortSignal.timeout(10000),priority:'high'})
  ]);
  chosen={device,pending};
  return pending;
}

export async function downloadedPhone(THREE, device, screenTexture){
  const source=models[device];
  if(!source)return null;
  try{
    const [{GLTFLoader},{MeshoptDecoder},bytes]=await preparePhone(device);
    chosen=null;
    if(!bytes)return null;
    const {scene:asset}=await new GLTFLoader().setMeshoptDecoder(MeshoptDecoder).parseAsync(bytes,location.origin+'/');
    const screen=asset.getObjectByName('Display');
    if(!screen?.isMesh||!screen.geometry?.attributes?.uv)throw Error('No supported display mesh');
    const box=new THREE.Box3().setFromObject(asset,true);
    const height=box.max.y-box.min.y;
    if(!Number.isFinite(height)||height<=0)throw Error('Invalid handset bounds');
    const scale=2/height;
    const center=box.getCenter(new THREE.Vector3());
    const shell=new THREE.Group();
    shell.name=device==='android'?'samsung-galaxy-s26-ultra':'iphone-18-pro-max';
    asset.scale.multiplyScalar(scale);
    asset.position.addScaledVector(center,-scale);
    shell.add(asset);

    if(screenTexture)screenTexture.flipY=false;
    screen.material=new THREE.MeshBasicMaterial({color:0x000000,map:screenTexture,toneMapped:false});
    screen.name='display';
    const reflectedGlass=new THREE.Mesh(screen.geometry,studioGlass(THREE));
    reflectedGlass.name='front-glass-reflection';
    reflectedGlass.position.copy(screen.position);
    reflectedGlass.quaternion.copy(screen.quaternion);
    reflectedGlass.scale.copy(screen.scale);
    reflectedGlass.position[source.axis]+=.000065*source.direction/scale;
    reflectedGlass.renderOrder=2;
    screen.parent.add(reflectedGlass);
    return {shell,title:source.title};
  }catch(error){
    console.warn('Handset unavailable:',error.message);
    return null;
  }
}
