import {finishPreloader} from './home-preloader.js?v=loader-pace-1';
import {websiteEvent} from './website-events.js';
import {startWaitlist} from './join.js?v=verify-1';
import {handset} from './device.js?v=r2-1';
import {pulse} from './tactile.js?v=route-settle-1';

const root = document.documentElement;
const pages = new Map(Array.from(document.querySelectorAll('[data-page]'), el => [el.dataset.page,el]));
const links = Array.from(document.querySelectorAll('.dock a'));
const phoneStage = document.querySelector('#phone-stage');
const reduce = matchMedia('(prefers-reduced-motion: reduce)');
const initial = new URL(location.href);
let current, player, pending, timer, ticket=0;
for (const a of document.querySelectorAll('a[data-route]')) {
  const url = new URL(a.href);
  for (const key of ['device','bg']) {
    if (initial.searchParams.has(key)) url.searchParams.set(key,initial.searchParams.get(key));
  }
  a.href=url.href;
}
function finishEntry(){
  pages.get(current)?.removeAttribute('data-enter');
}

function playEntry(view){
  const mast = view.querySelector('.route-mast');
  const rect = mast.getBoundingClientRect();
  mast.style.setProperty('--wordmark-travel', `${Math.max(0, window.innerHeight * .42 - rect.top - rect.height / 2)}px`);
  const rows = view.querySelectorAll('.timeline > .milestone');
  rows.forEach((row, index) => row.style.setProperty('--row', index));
  view.style.setProperty('--rows', rows.length);
  view.setAttribute('data-enter','');
}

document.addEventListener('animationend', event => {
  if (event.animationName !== 'route-entry-end' || event.target.closest('[data-page]') !== pages.get(current)) return;
  if (current === 'home') finishHome();
  else finishEntry();
});
document.addEventListener('focusin', event => {
  if (event.target.closest('[data-page][data-enter]')) finishEntry();
  if (root.dataset.homeUi === 'reveal' && event.target.matches('a,.home-sound')) finishHome();
});
document.addEventListener('keydown', event => {
  if (event.key === 'Escape') finishEntry();
});
reduce.addEventListener('change', () => { if (reduce.matches) { finishEntry(); finishHome(); } });

function finishHome() {
  clearTimeout(timer);
  delete root.dataset.homeUi;
}
function showControls() {
  if (current!=='home'||root.dataset.homeUi!=='intro') return;
  finishHome();
  if (!reduce.matches) {
    root.dataset.homeUi='reveal';
    timer=setTimeout(finishHome, 1100);
  }
}
phoneStage.addEventListener('phone-intro-ready',showControls);
function enterPhone(keyboard) {
  if (!reduce.matches && !keyboard) {
    root.dataset.homeUi='intro';
    timer=setTimeout(showControls,10800);
  }
  if (player) { player.active(true); return; }
  if (!pending) {
    import('./phone-model.js?v=r2-1').then(({preparePhone})=>preparePhone(handset)).catch(()=>{});
    pending=import('./phone-scene.js?v=r2-1').then(({createPhoneScene})=>createPhoneScene(phoneStage))
      .then(async scene=>{
        player=scene;
        await finishPreloader();
        if (scene) scene.active(current==='home');
        else showControls();
      }).catch(async()=>{
        await finishPreloader();
        phoneStage.dataset.device='fallback';
        phoneStage.removeAttribute('tabindex');
        phoneStage.removeAttribute('aria-label');
        showControls();
      });
  } else pending.then(()=>{if(!player)showControls();});
}
function route(){
  const path=location.pathname.replace(/\/+$/,'');
  return path==='/waitlist'?'waitlist':path==='/release-notes'?'notes':'home';
}
function show(next,{focus=false,keyboard=false}={}){
  if(current===next)return;
  const old=current;
  finishEntry();
  finishHome();
  current=next;
  const active=pages.get(next);
  document.body.dataset.view=next;
  root.toggleAttribute('data-return',!!old);
  for(const [name,view] of pages){
    view.hidden=view.inert=name!==next;
    view.getAnimations().forEach(m=>m.cancel());
  }
  for(const a of links){
    if(a.dataset.route===next)a.setAttribute('aria-current','page');
    else a.removeAttribute('aria-current');
  }
  document.title=next==='home'?'Hadithly':(next==='notes'?'Release notes':'Waitlist')+' · Hadithly';
  window.scrollTo(0,0);
  if(focus || (old && !document.activeElement?.isConnected))document.querySelector('#main').focus({preventScroll:true});
  if(next==='waitlist')websiteEvent('web_waitlist_viewed');
  if(next==='home') enterPhone(keyboard);
  else{
    player?.active(false);
    if(!keyboard&&!reduce.matches&&!location.hash&&(old||root.hasAttribute('data-route-pending')))playEntry(active);
  }
  document.body.dataset.visit=String(++ticket);
  window.dispatchEvent(new CustomEvent('hadithly:view',{detail:{next,old,keyboard}}));
}
document.addEventListener('click',event=>{
  const link=event.target.closest('a[data-route]');
  if(!link||event.defaultPrevented||event.button!==0||event.metaKey||event.ctrlKey||event.shiftKey||event.altKey)return;
  event.preventDefault();
  const next=link.dataset.route;
  if(next===current)return;
  const keyboard=event.detail===0&&!link.hasAttribute('data-drag-commit');
  if(!keyboard&&!link.hasAttribute('data-drag-commit'))pulse();
  history.pushState({},'',link.href);
  show(next,{focus:keyboard && !link.closest('.dock'),keyboard});
});
window.addEventListener('popstate',()=>show(route(),{focus:true}));

show(route());
delete root.dataset.routePending;
document.body.dataset.experienceReady='';
startWaitlist();
