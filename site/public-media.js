import {publicAssetHashes} from './public-media-index.js?v=r2-1';

const enabled=document.querySelector('meta[name="hadithly-public-media"][content="r2-v1"]')!==null;

export function publicAssetURL(path){
  if(!enabled)return null;
  const source=new URL(path,location.href);
  if(source.origin!==location.origin)return null;
  const hash=publicAssetHashes[source.pathname];
  return hash?new URL('/v1/'+hash+source.pathname,'https://assets.hadithly.app').href:null;
}

export async function readPublicAsset(path,read,{signal,priority='auto'}={}){
  const cdn=publicAssetURL(path);
  if(cdn){
    const attempt=new AbortController();
    const cancel=()=>attempt.abort(signal?.reason);
    const timer=setTimeout(cancel,3000);
    signal?.addEventListener('abort',cancel,{once:true});
    if(signal?.aborted)cancel();
    try{
      const response=await fetch(cdn,{
        credentials:'omit',mode:'cors',redirect:'error',signal:attempt.signal,priority
      });
      clearTimeout(timer);
      if(response.ok)return await read(response);
    }catch{}finally{
      clearTimeout(timer);
      signal?.removeEventListener('abort',cancel);
    }
  }
  const response=await fetch(path,{mode:'same-origin',signal,priority});
  if(!response.ok)throw Error('Media unavailable');
  return read(response);
}

export function loadPublicImage(image,path,onError=null){
  const cdn=publicAssetURL(path);
  if(cdn)image.crossOrigin='anonymous';
  image.onerror=cdn?()=>{
    image.onerror=onError;
    image.src=path;
  }:onError;
  image.src=cdn||path;
}
