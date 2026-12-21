import {publicAssetHashes} from './public-media-index.js?v=r2-1';

const enabled=document.querySelector('meta[name="hadithly-public-media"][content="r2-v1"]')!==null;

export function publicAssetURL(path){
  if(!enabled)return null;
  const source=new URL(path,location.href);
  if(source.origin!==location.origin)return null;
  const hash=publicAssetHashes[source.pathname];
  return hash?new URL('/v1/'+hash+source.pathname,'https://assets.hadithly.app').href:null;
}

const cdnIdleTimeoutMs=3000;
const timedOut=()=>new DOMException('Media request timed out','TimeoutError');

async function readMedia(url,read,{cdn,signal,timeoutMs,priority}){
  if(signal?.aborted)throw signal.reason;
  if(timeoutMs!==undefined&&timeoutMs<=0)throw timedOut();
  const attempt=new AbortController();
  const cancel=()=>attempt.abort(signal.reason);
  const timeout=()=>attempt.abort(timedOut());
  const deadline=timeoutMs===undefined?null:setTimeout(timeout,timeoutMs);
  let idle;
  function progress(){
    clearTimeout(idle);
    idle=setTimeout(timeout,cdnIdleTimeoutMs);
  }
  signal?.addEventListener('abort',cancel,{once:true});
  if(cdn)progress();
  try{
    const response=await fetch(url,{
      mode:cdn?'cors':'same-origin',credentials:cdn?'omit':'same-origin',
      redirect:cdn?'error':'follow',signal:attempt.signal,priority
    });
    if(!response.ok)throw Error('Media unavailable');
    if(!cdn||!response.body)return await read(response);
    progress();
    const monitored=response.body.pipeThrough(new TransformStream({
      transform(chunk,controller){
        if(chunk.byteLength)progress();
        controller.enqueue(chunk);
      }
    }));
    return await read(new Response(monitored,{headers:response.headers,status:response.status,statusText:response.statusText}));
  }finally{
    clearTimeout(idle);
    clearTimeout(deadline);
    signal?.removeEventListener('abort',cancel);
  }
}

export async function readPublicAsset(path,read,{signal,timeoutMs,priority='auto'}={}){
  const started=performance.now();
  const remaining=()=>timeoutMs===undefined?undefined:timeoutMs-(performance.now()-started);
  const cdn=publicAssetURL(path);
  const connection=navigator.connection;
  const knownSlow=connection?.saveData||connection?.downlink>0&&connection.downlink<3;
  if(cdn&&(timeoutMs===undefined||!knownSlow)){
    try{
      const budget=remaining();
      return await readMedia(cdn,read,{cdn:true,signal,
        timeoutMs:budget===undefined?undefined:budget/2,priority});
    }catch{
      if(signal?.aborted)throw signal.reason;
    }
  }
  return readMedia(path,read,{cdn:false,signal,timeoutMs:remaining(),priority});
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
