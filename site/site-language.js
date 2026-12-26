import {messages} from './site-translations.js';

import {browserLocale,locales} from './locale-policy.mjs?v=regional-order-1';
import {webPacks} from './web-language-packs.js';
import {addLanguageControl} from './language-control.js?v=quiet-close-1';

let language = 'en';
const extras=new Map();
const loadedPacks=new Map();
const version='full-1';

function loadExtra(locale) {
  const code=locale==='es-419'?'es':locale;
  if(code==='en'||extras.has(code))return Promise.resolve();
  if(!loadedPacks.has(code)){
    const request=fetch('/locales/'+code+'.json?v='+version,{signal:AbortSignal.timeout(2600)})
      .then(response=>response.ok?response.json():null)
      .then(pack=>{if(pack&&typeof pack==='object')extras.set(code,pack);})
      .catch(()=>{})
      .finally(()=>loadedPacks.delete(code));
    loadedPacks.set(code,request);
  }
  return loadedPacks.get(code);
}
const originals = new WeakMap();
const originalsByAttribute = new WeakMap();
const attributes = ['aria-label','title','placeholder','alt','content'];

function translation(locale,key) {
  const code=locale==='es-419'?'es':locale;
  const extra=extras.get(code);
  if(extra&&Object.hasOwn(extra,key))return extra[key];
  if ((locale==='ru'||locale==='kk')&&Object.hasOwn(messages,key))
    return messages[key][locale==='ru'?0:1];
  const pack=webPacks[code];
  return pack&&Object.hasOwn(pack,key)?pack[key]:key;
}

export function translate(key) { return translation(language,key); }

const languageMotion=matchMedia('(prefers-reduced-motion: reduce)');
const sweepEase='cubic-bezier(.25,.46,.3,1)';
const sweepDuration=690;
const reserveDuration=195;
const settleDuration=520;
const snapshotStyles=['color','fontFamily','fontSize','fontWeight','fontStyle','fontFeatureSettings',
  'fontVariant','lineHeight','letterSpacing','textAlign','textDecoration','textShadow','textTransform',
  'whiteSpace','overflowWrap','wordBreak','direction','unicodeBidi','padding'];
const moverSelector=['.join','#join-button','#email','.sheet-foot','.notes-footer',
  '.milestone-row','.milestone > .roadmap','.legal-copy > :not(h1)','.home-foot','#main :is(h1,h2,h3,p):not(#site-language-panel *)'].join(',');
const mutedText=new Set();
const movement=new Map();
let presentation,observedWave=false;

function visibleBox(element){
  const rect=element.getBoundingClientRect();
  return rect.width>0&&rect.height>0&&rect.bottom>0&&rect.top<innerHeight&&rect.right>0&&rect.left<innerWidth?rect:null;
}

function copyVisibleText(element,destination){
  for(const node of element.childNodes){
    if(node.nodeType===Node.TEXT_NODE){destination.append(document.createTextNode(node.data));continue;}
    if(node.nodeType!==Node.ELEMENT_NODE||node.matches('svg, img, script, style, input, textarea, [hidden], .sr, [aria-hidden="true"]'))continue;
    const css=getComputedStyle(node);
    if(css.display==='none'||css.visibility==='hidden')continue;
    const part=document.createElement(node.matches('br')?'br':'span');
    for(const name of snapshotStyles)part.style[name]=css[name];
    part.style.display=css.display.startsWith('inline')?'inline':'block';
    copyVisibleText(node,part);
    destination.append(part);
  }
}

function snapshot(element,rect){
  const placeholder=element.matches('input');
  if(placeholder&&(element.value||!element.placeholder))return null;
  const css=getComputedStyle(element);
  const opacity=Number(css.opacity);
  if(opacity<.06)return null;
  const copy=document.createElement('div');
  copy.className='language-wave-copy';
  copy.setAttribute('aria-hidden','true');
  copy.setAttribute('translate','no');
  copy.inert=true;
  for(const name of snapshotStyles)copy.style[name]=css[name];
  Object.assign(copy.style,{left:rect.left+'px',top:rect.top+'px',width:rect.width+'px',height:rect.height+'px',
    opacity:String(opacity),filter:css.filter,clipPath:css.clipPath});
  if(css.display.includes('flex'))Object.assign(copy.style,{display:css.display,justifyContent:css.justifyContent,
    alignItems:css.alignItems,columnGap:css.columnGap});
  if(placeholder){
    copy.textContent=element.placeholder;
    copy.style.color=getComputedStyle(element,'::placeholder').color||css.color;
    copy.style.display='flex';
    copy.style.alignItems='center';
  }else copyVisibleText(element,copy);
  if(!copy.textContent.trim())return null;
  return copy;
}

function unmuteText(){
  for(const element of mutedText)element.removeAttribute('data-language-copy-hidden');
  mutedText.clear();
}

function finishPresentation(){
  const previous=presentation;
  presentation=null;
  previous?.wave.cancel();
  previous?.layer.remove();
  unmuteText();
}

function cleanupWave(){
  finishPresentation();
  for(const animation of movement.values())animation.cancel();
  movement.clear();
}

function move(element,initial,reserved,prepare){
  const vector=([x,y])=>x+'px '+y+'px';
  const wait=(prepare?reserveDuration:0)+sweepDuration;
  const duration=wait+settleDuration;
  if([...initial,...reserved].every(value=>Math.abs(value)<.7))return;
  const frames=[{translate:vector(initial),easing:sweepEase,offset:0}];
  if(prepare)frames.push({translate:vector(reserved),offset:reserveDuration/duration});
  frames.push({translate:vector(reserved),offset:wait/duration,easing:sweepEase});
  frames.push({translate:'0 0',offset:1});
  const animation=element.animate(frames,{duration,fill:'both'});
  movement.set(element,animation);
  void animation.finished.catch(()=>{}).then(()=>{
    if(movement.get(element)!==animation)return;
    animation.cancel();
    movement.delete(element);
  });
}

function reserveFlow(before,after){
  const geometry=[...before].flatMap(([element,from])=>{
    const to=after.get(element);
    return to? [{element,from,to,top:from.top,height:Math.max(from.height,to.height)}] : [];
  }).sort((a,b)=>a.from.top-b.from.top||(a.element.contains(b.element)?-1:b.element.contains(a.element)?1:b.height-a.height));
  const intersects=(a,b)=>Math.min(a.right,b.right)-Math.max(a.left,b.left)>2;
  const placed=new Map();
  for(const entry of geometry){
    const {element,from,to}=entry;
    const parent=[...parents(element)].find(node=>placed.has(node));
    if(parent)entry.top+=placed.get(parent).top-before.get(parent).top;
    for(const prior of placed.values()){
      if(prior.element.contains(element)||element.contains(prior.element))continue;
      const oldGap=from.top-prior.from.bottom;
      const newGap=to.top-prior.to.bottom;
      if(oldGap<-.5||newGap<-.5||(!intersects(from,prior.from)&&!intersects(to,prior.to)))continue;
      const gap=Math.max(0,Math.min(8,oldGap,newGap));
      entry.top=Math.max(entry.top,prior.top+prior.height+gap);
    }
    placed.set(element,entry);
  }
  return placed;
}

function plane(className){
  const element=document.createElement('div');
  element.className=className;
  element.setAttribute('aria-hidden','true');
  element.inert=true;
  element.setAttribute('translate','no');
  return element;
}

function sweepParts(next){
  const elements=new Set();
  for(const root of document.querySelectorAll('#main, main:not(#main), .document-foot')){
    const walker=document.createTreeWalker(root,NodeFilter.SHOW_TEXT);
    for(let node;(node=walker.nextNode());){
      const owner=node.parentElement;
      if(!owner||owner.closest('[hidden], [inert], [aria-hidden="true"], [translate="no"], .sr, .sr-only, svg, script, style, option, textarea'))continue;
      const known=originals.get(node);
      const key=(known?.last===node.data?known.source:node.data).trim();
      if(!key||translation(language,key)===translation(next,key))continue;
      const element=owner.closest('h1, h2, h3, h4, p, li, a, label, button, summary, dt, dd')||owner;
      elements.add(element);
    }
  }
  for(const element of document.querySelectorAll('.language-route h2, .language-route input[placeholder], #email')){
    if(!element.matches('input')||!element.value)elements.add(element);
  }
  return [...elements].filter(element=>element.animate&&![...parents(element)].some(ancestor=>elements.has(ancestor)));
}

function* parents(element){
  for(let parent=element.parentElement;parent;parent=parent.parentElement)yield parent;
}

function replaceAlongDiagonal(next,apply){
  if(!observedWave){
    observedWave=true;
    window.addEventListener('hadithly:view',cleanupWave);
    window.addEventListener('scroll',cleanupWave,{passive:true});
    window.addEventListener('resize',cleanupWave);
    languageMotion.addEventListener('change',cleanupWave);
  }
  const elements=new Set([...mutedText,...sweepParts(next)]);
  const before=new Map([...elements].flatMap(element=>{
    const rect=visibleBox(element);
    return rect?[[element,rect]]:[];
  }));
  const movers=new Map([...before].filter(([element])=>!element.closest('#site-language-panel')));
  for(const element of document.querySelectorAll(moverSelector)){
    const rect=visibleBox(element);
    if(rect)movers.set(element,rect);
  }
  unmuteText();
  const older=plane('language-wave-old');
  const oldCopies=new Map();
  for(const [element,rect] of before){
    const copy=snapshot(element,rect);
    if(copy){
      oldCopies.set(element,copy);
      older.append(copy);
    }
  }
  apply();
  for(const animation of movement.values())animation.cancel();
  movement.clear();
  const after=new Map([...movers.keys()].flatMap(element=>{
    const rect=visibleBox(element);
    return rect?[[element,rect]]:[];
  }));
  const reserved=reserveFlow(movers,after);
  const prepare=[...reserved.values()].some(entry=>entry.top-entry.from.top>.7);
  const newer=plane('language-wave-new');
  for(const element of elements){
    const rect=after.get(element)||visibleBox(element);
    if(!rect)continue;
    const copy=snapshot(element,rect);
    if(!copy)continue;
    newer.append(copy);
    const previous=before.get(element);
    const top=reserved.get(element)?.top??previous?.top??rect.top;
    if(previous)copy.style.translate=(previous.left-rect.left)+'px '+(top-rect.top)+'px';
    const oldCopy=oldCopies.get(element);
    if(oldCopy&&top-previous.top>.7)oldCopy.animate(
      [{translate:'0 0'},{translate:'0 '+(top-previous.top)+'px'}],
      {duration:reserveDuration,easing:sweepEase,fill:'both'});
    mutedText.add(element);
    element.setAttribute('data-language-copy-hidden','');
  }
  if(!newer.childElementCount&&!older.childElementCount)return;
  const line=plane('language-wave-band');
  const layer=plane('language-wave-frame');
  layer.append(older,newer,line);
  document.body.append(layer);
  const wave=layer.animate([{'--locale-front':'-16%'},{'--locale-front':'116%'}],
    {duration:sweepDuration,delay:prepare?reserveDuration:0,easing:sweepEase,fill:'both'});
  const state={layer,wave,settled:null};
  presentation=state;
  state.settled=wave.finished.catch(()=>{}).then(()=>{if(presentation===state)finishPresentation();});
  for(const [element,{from,to,top}] of reserved){
    const parent=[...parents(element)].find(node=>reserved.has(node));
    const inherited=reserved.get(parent);
    const x=from.left-to.left-(inherited?inherited.from.left-inherited.to.left:0);
    const initialY=from.top-to.top-(inherited?inherited.from.top-inherited.to.top:0);
    const reservedY=top-to.top-(inherited?inherited.top-inherited.to.top:0);
    move(element,[x,initialY],[x,reservedY],prepare);
  }
}


export function localize(root) {
  for (const el of root.querySelectorAll('[data-site-locale]')) el.lang = language;
  const walker = document.createTreeWalker(root, NodeFilter.SHOW_TEXT);
  for (let node; (node = walker.nextNode());) {
    if (node.parentElement?.closest('script, style, option:not([value]), [translate="no"]')) continue;
    const prior = originals.get(node);
    const value = prior?.last === node.data ? prior.source : node.data;
    const key = value.trim();
    const copy = translate(key);
    if (copy === key && !prior) continue;
    const next = value.replace(key,copy);
    originals.set(node,{source:value,last:next});
    if (node.data !== next) node.data = next;
    if(node.parentElement?.closest('.legal-copy')&&(copy!==key||prior))
      node.parentElement.lang=copy!==key?language:'en';
  }
  for (const el of root.querySelectorAll('[aria-label], [title], [placeholder], img[alt], meta[name="description"]')) {
    if (el.closest('[translate="no"]')) continue;
    const known = originalsByAttribute.get(el) || {};
    for (const key of attributes) {
      const current = el.getAttribute(key);
      const source = known[key]?.last === current ? known[key].source : current;
      if (source === null) continue;
      const next = translate(source);
      if (next === source && !known[key]) continue;
      known[key] = {source,last:next};
      if (current !== next) el.setAttribute(key,next);
    }
    originalsByAttribute.set(el,known);
  }
}

function applyLanguage(next) {
  language = next;
  document.documentElement.lang = next;
  const direction=next==='ar'||next==='ur'?'rtl':'ltr';
  document.documentElement.dir=direction;
  const main=document.querySelector('#main');
  if(main)main.dir=direction;
  localize(document);
}

export function watchLanguageCopy(root) {
  if (!root) return;
  const observer = new MutationObserver(() => localize(root));
  observer.observe(root,{childList:true,characterData:true,subtree:true,attributes:true,attributeFilter:['aria-label','title']});
  localize(root);
}

export function startSiteLanguage(register,pageMode) {
  const island=document.querySelector('.island');
  const storageKey='hadithly.site-language';
  let override;
  try {
    const saved=localStorage.getItem(storageKey);
    if(locales.has(saved))override=saved;
  } catch {}
  const preferred=navigator.languages?.length?navigator.languages:[navigator.language];
  const browser=browserLocale(preferred);
  let automatic=browser||'en';
  let suggestions=[...new Set([automatic,...preferred.map(tag=>browserLocale([tag])).filter(Boolean),'en'])].slice(0,3);
  let generation=0;
  const render=async(animate=false)=>{
    const revision=++generation;
    const next=override||automatic;
    if(animate&&presentation)await presentation.settled;
    if(revision!==generation||animate&&next===language)return;
    await loadExtra(next);
    if(revision!==generation)return;
    const apply=()=>{
      applyLanguage(next);
      updateControl(language,!override);
      window.dispatchEvent(new Event('hadithly:language'));
    };
    if(animate&&!languageMotion.matches&&next!==language)replaceAlongDiagonal(next,apply);
    else apply();
  };
  const updateControl=island&&register?addLanguageControl(island,register,id=>{
    override=id;
    try {localStorage.setItem(storageKey,id);} catch {}
    void render(true);
  },pageMode):()=>{};
  updateControl(override||automatic);
  updateControl.order?.(suggestions);
  watchLanguageCopy(island);
  if(override){
    void render();
    if(!island||!register)return;
  }
  void fetch('/api/site-language',{signal:AbortSignal.timeout(1600),credentials:'omit'})
    .then(response => response.ok ? response.json() : null)
    .catch(()=>null)
    .then(result => {
      if(locales.has(result?.language)){
        automatic=result.countryFirst===true?result.language:(browser||result.language);
        const regional=Array.isArray(result.suggestions)?result.suggestions:[];
        suggestions=[...new Set([automatic,...regional,browser,result.language,'en'])]
          .filter(tag=>locales.has(tag)).slice(0,3);
        updateControl.order?.(suggestions);
      }
      if(!override)void render();
    });
}
