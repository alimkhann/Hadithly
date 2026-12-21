import {startSiteLanguage,translate,watchLanguageCopy} from './site-language.js?v=regional-order-1';

const [title,brand]=document.title.split(' · ');
if(document.querySelector('.island .dock')){
  void import('./glass.js?v=cold-intro-1').then(({registerOpticalButton})=>startSiteLanguage(registerOpticalButton));
}else startSiteLanguage();
window.addEventListener('hadithly:language',()=>{
  document.title=[translate(title),brand].filter(Boolean).join(' · ');
});
watchLanguageCopy(document.querySelector('#main'));
