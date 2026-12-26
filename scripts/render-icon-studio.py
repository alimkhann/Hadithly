#!/usr/bin/env python3
"""Render the icon studio's cropped handset from our licensed website models.

Uses only bundled Three.js, meshoptimizer and model assets. Requires Python
Playwright and Pillow; no network requests beyond an ephemeral loopback server.
Model source and modified-material credits: https://hadithly.app/credits/
"""
import io
import json
from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from threading import Thread

from PIL import Image
from playwright.sync_api import sync_playwright

ROOT = Path(__file__).resolve().parents[1]
W, H = 720, 1000
HTML = """<!doctype html><style>html,body {margin:0;background:transparent;overflow:hidden}</style>
<script type="module">
import * as T from '/site/assets/three/three.module.min.js';
import { GLTFLoader } from '/site/assets/three/loaders/GLTFLoader.js';
import { MeshoptDecoder } from '/site/assets/meshopt/decoder.js';
const path = new URLSearchParams(location.search).get('model');
const renderer = new T.WebGLRenderer({antialias:true,alpha:true,preserveDrawingBuffer:true});
renderer.setSize(720,1000);
renderer.setClearColor(0,0);
renderer.outputColorSpace=T.SRGBColorSpace;
renderer.toneMapping=T.ACESFilmicToneMapping;
renderer.toneMappingExposure=1.05;
document.body.appendChild(renderer.domElement);
const asset=(await new GLTFLoader().setMeshoptDecoder(MeshoptDecoder).loadAsync('/site/assets/handsets/'+path+'.glb')).scene;
const bounds=new T.Box3().setFromObject(asset,true);
const center=bounds.getCenter(new T.Vector3());
const scale=2/(bounds.max.y-bounds.min.y);
const phone=new T.Group();
asset.scale.multiplyScalar(scale);
asset.position.addScaledVector(center,-scale);
phone.add(asset);
const scene=new T.Scene();
scene.add(phone);
const c=document.createElement('canvas');c.width=512;c.height=256;
const ctx=c.getContext('2d');ctx.fillStyle='#141416';ctx.fillRect(0,0,512,256);
for(const [x,y,w,h,gain] of [[304,54,100,12,.96],[121,69,45,66,.42],[222,61,8,85,.88],[381,91,11,67,.58],[51,43,69,17,.40]]){
    ctx.save();ctx.translate(x,y);ctx.scale(w,h);
    const g=ctx.createRadialGradient(0,0,.05,0,0,1);
    g.addColorStop(0,'rgba(248,249,255,'+gain+')');g.addColorStop(.5,'rgba(248,249,255,'+gain*.46+')');g.addColorStop(1,'rgba(255,255,255,0)');
    ctx.fillStyle=g;ctx.fillRect(-1,-1,2,2);ctx.restore();
}
const env=new T.CanvasTexture(c);env.mapping=T.EquirectangularReflectionMapping;env.colorSpace=T.SRGBColorSpace;
const pmrem=new T.PMREMGenerator(renderer);scene.environment=pmrem.fromEquirectangular(env).texture;
asset.traverse(o=>{
    if(!o.isMesh)return;
    if(o.name==='Display'){
        // Dark, satin screen with a broad reflection; the icon row is rendered
        // separately by native UI and app icon changes need no new 3D image.
        o.material=new T.MeshPhysicalMaterial({color:0x1d1d20,metalness:0,roughness:.48,emissive:0x0c0c0e,emissiveIntensity:.8,clearcoat:.10,clearcoatRoughness:.4,envMapIntensity:.25,specularIntensity:.26});
        return;
    }
    for(const m of Array.isArray(o.material)?o.material:[o.material]){
        const name=(m.name||'').toLowerCase();
        if(!m.color)continue;
        if(name==='display_frame'){
            m.color.set(0x080809);m.metalness=.01;m.roughness=.4;m.envMapIntensity=.18;
        } else if(name.includes('metal')||name.includes('alum')||name.includes('body')||name.includes('frame')){
            m.color.set(0x707278);m.metalness=.85;m.roughness=.45;m.envMapIntensity=1.8;
        } else if(name.includes('glass') || name.includes('oled')){
            m.color.set(0x080809);m.roughness=.32;m.envMapIntensity=.18;
        } else if(name.includes('plastic')||name.includes('button')){
            m.color.set(0x141416);
        }
    }
});
const key=new T.DirectionalLight(0xeef0ff,1.45);key.position.set(-3,3,1.0);scene.add(key);
const fill=new T.DirectionalLight(0xfaf5eb,.35);fill.position.set(2,3,3);scene.add(fill);
scene.add(new T.HemisphereLight(0xdedfe4,0x222228,.24));
// Fit the actual perspective to the reference silhouette: the top edge
// descends approximately 9 degrees, the left rail remains nearly vertical,
// and the front camera falls outside the crop. Pitch and yaw create the
// perspective; rotating a flat image would incorrectly lean the rail.
const camera=new T.PerspectiveCamera(12.4,720/1000,.05,20);
camera.position.set(0,0,0);camera.lookAt(0,0,-1);
phone.rotation.set(-.498,.322,.028,"XYZ");
phone.position.set(.305,-.705,-2.421);
renderer.render(scene,camera);
const display=asset.getObjectByName('Display');
window.result={bounds:new T.Box3().setFromObject(phone,true).getSize(new T.Vector3()).toArray(), display:!!display, materials:[]};
asset.traverse(o=>{if(o.isMesh)window.result.materials.push(o.material.name||o.name)});
// The native carousel is masked by the very same projected display mesh.
// This keeps the optical spill off the hardware frame during scrolling.
window.renderDisplayMask=()=>{
    if(!display?.isMesh) throw new Error('Display mesh is unavailable');
    asset.traverse(o=>{if(o.isMesh) o.visible=(o===display)});
    display.material=new T.MeshBasicMaterial({color:0xffffff,side:T.DoubleSide});
    renderer.toneMapping=T.NoToneMapping;
    renderer.render(scene,camera);
};
window.ready=true;
</script>"""

class Handler(SimpleHTTPRequestHandler):
    def do_GET(self):
        if self.path.startswith("/icon-studio-render?"):
            data=HTML.encode()
            self.send_response(200)
            self.send_header("Content-Type","text/html")
            self.send_header("Content-Length",str(len(data)))
            self.end_headers()
            self.wfile.write(data)
        else:
            super().do_GET()
    def log_message(self,*args): pass

def main():
    server=ThreadingHTTPServer(("127.0.0.1",0),partial(Handler,directory=str(ROOT)))
    Thread(target=server.serve_forever,daemon=True).start()
    variants=[
        ("iphone-18-pro-max", ROOT/"ios/Hadithly/Resources/Assets.xcassets/IconStudioPhone.imageset/phone.png"),
        ("samsung-galaxy-s26-ultra",ROOT/"android/app/src/main/res/drawable-nodpi/icon_studio_phone.png")
    ]
    with sync_playwright() as player:
        browser=player.chromium.launch(headless=True,args=["--use-angle=swiftshader","--enable-unsafe-swiftshader"])
        page=browser.new_page(viewport={"width":W,"height":H})
        page.on("pageerror",lambda err: print(err))
        for model,destination in variants:
            page.goto(f"http://127.0.0.1:{server.server_port}/icon-studio-render?model={model}")
            page.wait_for_function("window.ready===true",timeout=30000)
            data=page.locator("canvas").screenshot(omit_background=True)
            img=Image.open(io.BytesIO(data)).convert("RGBA")
            assert img.getchannel("A").getextrema()==(0,255)
            destination.parent.mkdir(parents=True,exist_ok=True)
            img.save(destination,optimize=True)
            print(model,page.evaluate("window.result"),destination.stat().st_size)
            page.evaluate("window.renderDisplayMask()")
            mask=Image.open(io.BytesIO(page.locator("canvas").screenshot(omit_background=True))).convert("RGBA")
            assert mask.getchannel("A").getextrema()==(0,255)
            if model.startswith("iphone"):
                mask_path=destination.parent.parent/"IconStudioDisplayMask.imageset"/"mask.png"
            else:
                mask_path=destination.with_name("icon_studio_display_mask.png")
            mask_path.parent.mkdir(parents=True,exist_ok=True)
            mask.save(mask_path,optimize=True)
            if model.startswith("iphone"):
                (mask_path.parent/"Contents.json").write_text(json.dumps({"images":[{"filename":"mask.png","idiom":"universal"}],"info":{"author":"xcode","version":1}},indent=2)+"\n")
        browser.close()
    server.shutdown()
    p=variants[0][1].parent/"Contents.json"
    p.write_text(json.dumps({"images":[{"filename":"phone.png","idiom":"universal"}],"info":{"author":"xcode","version":1}},indent=2)+"\n")
if __name__=="__main__":
    main()
