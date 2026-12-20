const optedOut=()=>{
  if(navigator.globalPrivacyControl||navigator.doNotTrack==='1')return true;
  try{return localStorage.getItem('hadithly.website-analytics')==='off';}catch{return false;}
};
const allow=new Set(['web_waitlist_viewed','web_waitlist_joined','web_phone_preview_opened']);
const sent=new Set();
let visit;
export function websiteEvent(name){
  if(location.hostname!=='hadithly.app'||optedOut()||!allow.has(name)||sent.has(name))return;
  try{
    visit??=crypto.randomUUID();
    sent.add(name);
    const device=matchMedia('(pointer:coarse)').matches?'touch':'pointer';
    void fetch('/api/website-events',{
      method:'POST',headers:{'Content-Type':'application/json'},credentials:'omit',
      referrerPolicy:'no-referrer',keepalive:true,
      body:JSON.stringify({event:name,device,visit})
    }).catch(()=>{});
  }catch{}
}
