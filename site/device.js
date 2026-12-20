import {loadPublicImage} from './public-media.js?v=r2-1';

const explicit=new URL(location.href).searchParams.get('device')?.toLowerCase();
const platform=navigator.userAgentData?.platform?.toLowerCase();
export const handset=explicit==='android'||explicit==='samsung'?'android'
  :explicit==='ios'||explicit==='iphone'?'iphone'
  :platform==='android'||/android/i.test(navigator.userAgent)?'android':'iphone';

document.documentElement.dataset.handset=handset;
const stage=document.querySelector('#phone-stage');
if(stage){
  stage.dataset.handset=handset;
  const image=stage.querySelector('.phone-fallback img');
  if(image){
    image.dataset.src='/assets/app-preview/'+handset+'-welcome.webp';
    if(/^\/?$/.test(location.pathname))loadPublicImage(image,image.dataset.src);
  }
}
