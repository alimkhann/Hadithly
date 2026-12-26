function webAnalyticsSuppressed(){
  return location.hostname!=='hadithly.app'||navigator.globalPrivacyControl||navigator.doNotTrack==='1';
}
function webAnalyticsAllowed(){
  if(webAnalyticsSuppressed())return false;
  try{return localStorage.getItem('hadithly.website-analytics')!=='off';}catch{return true;}
}
let analyticsStarted=false;
function startWebAnalytics(){
  if(analyticsStarted||!webAnalyticsAllowed())return;
  analyticsStarted=true;
  window.va=window.va||function(){(window.vaq=window.vaq||[]).push(arguments);};
  window.va('beforeSend',event=>{
    if(!webAnalyticsAllowed())return null;
    const url=new URL(event.url,location.origin);
    if(url.origin!==location.origin||!['/','/waitlist','/release-notes'].includes(url.pathname.replace(/\/$/,'')||'/'))return null;
    url.search='';url.hash='';
    const next={...event,url:url.href};
    if(typeof next.referrer==='string'&&next.referrer){
      try{next.referrer=new URL(next.referrer).origin;}catch{delete next.referrer;}
    }
    return next;
  });
  const script=document.createElement('script');
  script.src='/_vercel/insights/script.js';
  script.defer=true;document.head.append(script);
}
startWebAnalytics();
const boundAnalyticsControls=new WeakSet();
window.hadithlyBindWebsiteAnalyticsPreference=function(root=document){
  const analyticsToggle=root.querySelector('#website-analytics-opt-out');
  const status=root.querySelector('#website-analytics-opt-out-status');
  if(!analyticsToggle||!status||boundAnalyticsControls.has(analyticsToggle))return;
  boundAnalyticsControls.add(analyticsToggle);
  function update(){
    const allowed=webAnalyticsAllowed();
    analyticsToggle.disabled=webAnalyticsSuppressed();
    analyticsToggle.setAttribute('aria-pressed',String(!allowed));
    status.textContent=navigator.globalPrivacyControl||navigator.doNotTrack==='1'
      ?'Analytics is off because of your browser privacy preference.'
      :allowed?'Website analytics is on in this browser.':'Website analytics is off in this browser.';
  }
  analyticsToggle.addEventListener('click',()=>{
    if(webAnalyticsSuppressed()){update();return;}
    try{localStorage.setItem('hadithly.website-analytics',webAnalyticsAllowed()?'off':'on');update();startWebAnalytics();}
    catch{status.textContent='This browser did not let us save your preference.';}
  });
  update();
};
window.hadithlyBindWebsiteAnalyticsPreference();
