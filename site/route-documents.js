import {watchLanguageCopy} from './site-language.js?v=regional-order-1';
const pendingScripts=new Map();
const watchedAnalytics=new WeakSet();

function load(src){
  if(!pendingScripts.has(src))pendingScripts.set(src,new Promise((resolve,reject)=>{
    const script=document.createElement('script');
    script.src=src;
    script.onload=resolve;
    script.onerror=reject;
    document.head.append(script);
  }).catch(error=>{pendingScripts.delete(src);throw error;}));
  return pendingScripts.get(src);
}

async function bindAnalytics(root){
  if(!window.hadithlyBindWebsiteAnalyticsPreference)await load('/vercel-analytics.js?v=route-flow-1');
  window.hadithlyBindWebsiteAnalyticsPreference?.(root);
  const controls=root.querySelector('#website-analytics-opt-out')?.parentElement;
  if(controls&&!watchedAnalytics.has(controls)){
    watchedAnalytics.add(controls);
    watchLanguageCopy(controls);
  }
}

async function bindDiagnostics(root){
  if(!root.querySelector('#page-error-consent'))return;
  if(!window.HadithlyDiagnostics?.bindConsentControl){
    await load('/diagnostics-config.js');
    await load('/diagnostics-release.js');
    await load('/diagnostics.js?v=route-flow-1');
  }
  window.HadithlyDiagnostics?.bindConsentControl(root);
}

export function bindLegalRoute(route,root){
  if(route==='privacy')return Promise.allSettled([bindAnalytics(root),bindDiagnostics(root)]);
  if(['home','waitlist','notes'].includes(route))return Promise.allSettled([bindAnalytics(root)]);
}
