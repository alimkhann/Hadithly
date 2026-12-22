import {loadPublicImage} from './public-media.js?v=r2-1';

const explicit=new URL(location.href).searchParams.get('device')?.toLowerCase();
const platform=navigator.userAgentData?.platform?.toLowerCase();
export const handset=explicit==='android'||explicit==='samsung'?'android'
  :explicit==='ios'||explicit==='iphone'?'iphone'
  :platform==='android'||/android/i.test(navigator.userAgent)?'android':'iphone';

document.documentElement.dataset.handset=handset;
export function prepareHandset(stage){
  if(stage.dataset.handset===handset)return;
  stage.dataset.handset=handset;
  const image=stage.querySelector('.phone-fallback img');
  if(image){
    image.dataset.src='/assets/app-preview/'+handset+'-welcome.webp';
    loadPublicImage(image,image.dataset.src);
  }
}

export function welcomeReady(image){
  if(image.complete&&image.naturalWidth)return Promise.resolve();
  // The CDN may switch the src to its same-origin fallback after an error.
  return new Promise(resolve=>image.addEventListener('load',resolve,{once:true}));
}

// A direct Home visit can start the welcome image before the app and 3D graph.
const initialStage=document.body.dataset.view==='home'&&document.querySelector('#phone-stage');
if(initialStage)prepareHandset(initialStage);
