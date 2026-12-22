import {localizeWelcomePoster} from './preview-start-copy.js?v=full-1';
import {localize,startSiteLanguage,translate,watchLanguageCopy} from './site-language.js?v=regional-order-1';
import {dismissPreloader,finishPreloader} from './home-preloader.js?v=canonical-mark-1';
import {websiteEvent} from './website-events.js';
import {startWaitlist} from './join.js?v=first-paint-1';
import {placeCornerControls,registerCreditsGlass,registerWaitlistGlass,registerOpticalButton} from './glass.js?v=cold-intro-1';
import {prepareHandset,handset} from './device.js?v=preview-first-2';
import {bindLegalRoute} from './route-documents.js?v=language-toggle-1';
import {startRoadmap} from './roadmap.js?v=route-flow-1';
import {beginHandoff,revealAfterPreloader,wordmarkLanding,wordmarkMotion} from './route-handoff.js?v=wordmark-then-card-1';
import {pulse} from './tactile.js?v=route-settle-1';

const root=document.documentElement;
root.style.setProperty('--route-wordmark-rise-time',`${wordmarkMotion.duration}ms`);
root.style.setProperty('--route-wordmark-rise-ease',wordmarkMotion.easing);
const main=document.querySelector('#main');
const pages=new Map([...main.querySelectorAll('[data-page]')].map(el=>[el.dataset.page,el]));
const dock=document.querySelector('.dock');
const links=[...dock.querySelectorAll('a')];
const introTargets=[dock.closest('.island'),main,document.querySelector('.skip')].filter(Boolean);
const routes=new Map([['/','home'],['/waitlist/','waitlist'],['/release-notes/','notes'],
  ['/terms/','terms'],['/privacy/','privacy'],['/credits/','credits']]);
const titles={home:'Hadithly',waitlist:'Waitlist',notes:'Release notes',privacy:'Privacy',terms:'Terms of use',credits:'Credits'};
const legal=new Set(['terms','privacy','credits']);
const reduce=matchMedia('(prefers-reduced-motion: reduce)');
const initial=new URL(location.href);
if(initial.searchParams.get('bg')!=='black')root.dataset.homeScenery='wadi';
let current, player, phoneLoad, timer, ticket=0, request, destination, coldPage, coldReveal, handoff=null, initialized=false;
let phase='idle';
let languageReturn;
const pendingLoads=new Map();
function refreshTitle(name){
  document.title=name==='home'?titles[name]:(name==='language'?pages.get(name).querySelector('h2').textContent:translate(titles[name]))+' · Hadithly';
}
window.addEventListener('hadithly:language',()=>{if(current)refreshTitle(current);});
function nameOf(url){
  return routes.get(url.pathname.replace(/\/+$/,'')+'/');
}
function keepOptions(url){
  for(const key of ['device','bg','picker']){
    if(initial.searchParams.has(key))url.searchParams.set(key,initial.searchParams.get(key));
  }
  return url;
}
function setupCore(){
  if(initialized||!pages.has('home'))return;
  initialized=true;
  const stage=pages.get('home').querySelector('#phone-stage');
  stage.addEventListener('phone-intro-ready',showControls);
  watchLanguageCopy(pages.get('home'));
  registerWaitlistGlass(pages.get('waitlist').querySelector('#waitlist-form'));
  startWaitlist();
  watchLanguageCopy(pages.get('waitlist').querySelector('#join'));
  startRoadmap();
}
async function fetchRoute(name,url){
  if(pages.has(name))return;
  const target=new URL(legal.has(name)?url.pathname:'/',location.origin);
  const response=await fetch(target,{signal:AbortSignal.timeout(8000)});
  if(!response.ok)throw Error('Page unavailable');
  const doc=new DOMParser().parseFromString(await response.text(),'text/html');
  const views=[...doc.querySelectorAll('#main > [data-page]')];
  if(!views.some(view=>view.dataset.page===name))throw Error('Page unavailable');
  for(const view of views){
    if(pages.has(view.dataset.page))continue;
    view.hidden=view.inert=true;
    main.append(view);
    localize(view);
    pages.set(view.dataset.page,view);
  }
  setupCore();
}
function finishHome(){
  clearTimeout(timer);
  delete root.dataset.homeUi;
  for(const target of introTargets)target.inert=false;
}
function showControls(){
  if(current!=='home'||root.dataset.homeUi!=='intro')return;
  finishHome();
  if(!reduce.matches){
    root.dataset.homeUi='reveal';
    timer=setTimeout(finishHome,1000);
  }
}
function enterPhone(intro){
  const stage=pages.get('home').querySelector('#phone-stage');
  const homeReady=intro?finishPreloader():Promise.resolve();
  if(intro){
    root.dataset.homeUi='intro';
    for(const target of introTargets)target.inert=true;
    timer=setTimeout(()=>{
      if(stage.dataset.phase==='intro')return;
      if(!stage.dataset.device)stage.dataset.posterPreview='';
      showControls();
    },12000);
  }
  if(player){player.active(true,{intro});return;}
  if(phoneLoad)return;
  prepareHandset(stage);
  void import('./phone-model.js?v=r2-1').then(({preparePhone})=>preparePhone(handset)).catch(()=>{});
  phoneLoad=import('./phone-scene.js?v=cold-intro-1')
    .then(({createPhoneScene})=>createPhoneScene(stage)).catch(()=>null).then(async scene=>{
      player=scene;
      await homeReady;
      if(current!=='home')return;
      if(player)player.active(true,{intro:intro&&ticket===1&&root.dataset.homeUi==='intro'});
      if(!player){
        delete stage.dataset.posterPreview;
        stage.dataset.device='fallback';
        void localizeWelcomePoster(stage,handset);
        stage.removeAttribute('tabindex');
        stage.removeAttribute('aria-label');
        showControls();
      }
    });
}
function stopMotion(){
  handoff?.finish();
  if(coldPage){
    coldPage.removeAttribute('data-route-waiting');
    coldPage=null;
    dismissPreloader();
  }
  coldReveal?.remove();
  coldReveal=null;
}
function revealColdPage(page){
  page.removeAttribute('data-route-waiting');
  coldPage=null;
  if(reduce.matches||current!==page.dataset.page||phase!=='idle')return;
  const reveal=revealAfterPreloader(main,page);
  coldReveal=reveal;
  void reveal.finished.then(()=>{
    if(coldReveal!==reveal)return;
    reveal.remove();
    coldReveal=null;
  });
}
function scrollToAnchor(url){
  const raw=url.hash.slice(1);
  let id=raw;
  try{id=decodeURIComponent(raw);}catch{}
  document.getElementById(id)?.scrollIntoView({block:'start'});
}
function selectDock(name){
  for(const link of links){
    if(link.dataset.route===name)link.setAttribute('aria-current','page');
    else if(link.hasAttribute('aria-current'))link.removeAttribute('aria-current');
  }
}
function updatePage(nav,first=false,deferAnchor=false){
  const {name,url,focus,keyboard}=nav;
  const previous=current;
  const previousView=pages.get(previous);
  const focusLost=previousView?.contains(document.activeElement);
  finishHome();
  if(previous==='home'&&name!=='home')player?.active(false);
  current=name;
  ticket++;
  document.body.dataset.view=name;
  placeCornerControls(name==='home'?pages.get('home'):null);
  if(previous==='language'&&name!=='language')languageReturn=null;
  for(const cls of ['document-body','legal-document'])document.body.classList.toggle(cls,legal.has(name));
  document.body.classList.toggle('credits-document',name==='credits');
  root.toggleAttribute('data-return',!first);
  for(const [key,view] of pages){
    view.hidden=view.inert=key!==name;
  }
  if(first)dock.dataset.routeTarget=name;
  selectDock(name);
  refreshTitle(name);
  window.scrollTo(0,0);
  if(name==='waitlist')websiteEvent('web_waitlist_viewed');
  if(name==='home')enterPhone(first&&!reduce.matches);
  if(name==='credits')registerCreditsGlass(pages.get(name));
  void Promise.resolve(bindLegalRoute(name,pages.get(name))).then(()=>localize(pages.get(name)));
  document.body.dataset.visit=String(ticket);
  window.dispatchEvent(new CustomEvent('hadithly:view',{detail:{next:name,old:previous,keyboard}}));
  if(nav.focusTarget)nav.focusTarget.focus({preventScroll:true});
  else if(url.hash&&!deferAnchor&&!nav.transient)scrollToAnchor(url);
  else if((focus||focusLost)&&!first)main.focus({preventScroll:true});
}
function preload(nav){
  if(!pendingLoads.has(nav.name)){
    const work=fetchRoute(nav.name,nav.url).then(()=>true,()=>false);
    pendingLoads.set(nav.name,work);
    void work.then(()=>pendingLoads.delete(nav.name));
  }
  return pendingLoads.get(nav.name);
}
function clearHandoff(){
  handoff?.remove();
  handoff=null;
}
async function navigate(nav){
  const pending=request??destination;
  if(nav.push&&pending?.name===nav.name&&pending.url.href===nav.url.href)return;
  request={...nav,loaded:preload(nav)};
  dock.dataset.routeTarget=nav.name;
  if(phase!=='idle'){
    if(phase==='exit')handoff.continueExit(nav.name!==current);
    if(phase==='enter'&&nav.name!==current&&handoff){
      phase='redirect';
      handoff.redirect();
    }
    return;
  }
  phase='loading';
  try{
    while(request){
      if(!handoff&&request.name!==current&&!reduce.matches){
        stopMotion();
        const page=pages.get(current);
        page.removeAttribute('data-route-waiting');
        handoff=beginHandoff(main,page);
        if(handoff){
          phase='exit';
          const completed=await handoff.exit();
          phase='loading';
          if(!completed){clearHandoff();continue;}
        }
      }
      const target=request;
      const loaded=await target.loaded;
      if(request!==target)continue;
      request=null;
      destination=target;
      if(!loaded){location.assign(target.url.href);break;}
      if(target.push&&target.url.href!==location.href)history.pushState({},'',target.url.href);
      const changed=target.name!==current;
      const animate=!!handoff&&!reduce.matches;
      if(changed)updatePage(target,false,animate);
      if(animate){
        phase='enter';
        await handoff.enter(pages.get(current));
        if(phase==='redirect'){phase='loading';continue;}
      }
      if(!request&&target.restoreScroll!==undefined){
        window.scrollTo(0,target.restoreScroll);
        target.returnFocus?.focus({preventScroll:true});
      }else if(target.url.hash&&!target.transient&&!request&&(animate||!changed))scrollToAnchor(target.url);
      clearHandoff();
      phase='loading';
    }
  }finally{
    clearHandoff();
    destination=null;
    phase='idle';
  }
}
document.addEventListener('click',event=>{
  const link=event.target.closest('a[href]');
  if(!link||event.defaultPrevented||event.button!==0||event.metaKey||event.ctrlKey||event.shiftKey||event.altKey||
    link.hasAttribute('download')||(link.target&&link.target!=='_self'))return;
  const url=new URL(link.href);
  if(url.origin!==location.origin||link.getAttribute('href').startsWith('#'))return;
  const name=nameOf(url);
  if(!name)return;
  event.preventDefault();
  keepOptions(url);
  const drag=link.hasAttribute('data-drag-commit');
  const keyboard=event.detail===0&&!drag;
  if(!keyboard&&!drag&&name!==current)pulse();
  void navigate({name,url,push:true,focus:!link.closest('.dock'),keyboard});
});
window.addEventListener('popstate',()=>{
  const url=new URL(location.href);
  const name=nameOf(url);
  if(name)void navigate({name,url,focus:true,keyboard:true});
});
document.addEventListener('keydown',event=>{if(event.key==='Escape')stopMotion();});
main.addEventListener('focusin',()=>{if(phase==='idle')stopMotion();});
reduce.addEventListener('change',()=>{
  if(reduce.matches){stopMotion();finishHome();}
});

startSiteLanguage(registerOpticalButton,{
  dropdown:initial.searchParams.get('picker')!=='page',
  mount(page){main.append(page);pages.set('language',page);},
  open(trigger,close){
    if(!current||current==='language'||request?.name==='language'||destination?.name==='language')return;
    languageReturn={name:current,url:new URL(location.href),restoreScroll:scrollY,returnFocus:trigger};
    void navigate({name:'language',url:new URL(location.href),focusTarget:close,transient:true});
  },
  close(){
    if(current!=='language'||!languageReturn)return;
    const target=languageReturn;
    void navigate({...target,transient:true});
  }
});
setupCore();
const first=nameOf(initial);
updatePage({name:first,url:initial},true);
delete root.dataset.routePending;
document.body.dataset.experienceReady='';
if(first!=='home'){
  const page=pages.get(first);
  if(!initial.hash&&!reduce.matches&&wordmarkLanding(page)){
    coldPage=page;
    page.setAttribute('data-route-waiting','');
    void finishPreloader({
      target:()=>coldPage===page?wordmarkLanding(page):null,
      timing:wordmarkMotion,
      reveal:()=>{if(coldPage===page)revealColdPage(page);},
    }).finally(()=>{if(coldPage===page)revealColdPage(page);});
  }else void finishPreloader();
}
