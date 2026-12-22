import {focusGlassEdge,isTabFocus} from './glass-edge.js?v=3';
import {orderPickerLanguages} from './locale-policy.mjs?v=regional-order-1';

const labels={
  en:'English', ar:'العربية', bn:'বাংলা', de:'Deutsch', es:'Español (España)',
  'es-419':'Español (Latinoamérica)', fr:'Français', hi:'हिन्दी', id:'Bahasa Indonesia',
  it:'Italiano', ja:'日本語', kk:'Қазақша', ko:'한국어', ky:'Кыргызча', ms:'Bahasa Melayu', nl:'Nederlands', 'pt-BR':'Português (Brasil)', ru:'Русский',
  sw:'Kiswahili', tr:'Türkçe', uk:'Українська', ur:'اردو', uz:'O‘zbekcha', 'yue-Hant':'廣東話（繁體）', 'zh-Hans':'简体中文'
};
const headings={
  en:'Website language', ar:'لغة الموقع', bn:'ওয়েবসাইটের ভাষা',
  de:'Sprache der Website', es:'Idioma del sitio',
  fr:'Langue du site', hi:'वेबसाइट की भाषा',
  id:'Bahasa situs', it:'Lingua del sito', ja:'サイトの言語', kk:'Сайт тілі',
  ko:'웹사이트 언어', ky:'Сайттын тили', ms:'Bahasa laman', nl:'Taal van de website', 'pt-BR':'Idioma do site', ru:'Язык сайта',
  sw:'Lugha ya tovuti', tr:'Site dili', uk:'Мова сайту',
  ur:'ویب سائٹ کی زبان', uz:'Sayt tili', 'yue-Hant':'網站語言', 'zh-Hans':'网站语言'
};

const pickerCopy={"yue-Hant":["揀選語言","搜尋","關閉","冇搜尋結果"],"en":["Choose your language","Search","Close","No results"],"ar":["اختر لغتك","بحث","إغلاق","لا توجد نتائج"],"ru":["Выберите язык","Поиск","Закрыть","Нет результатов"],"kk":["Тіліңізді таңдаңыз","Іздеу","Жабу","Нәтиже жоқ"],"uz":["Tilingizni tanlang","Qidirish","Yopish","Natija yoʻq"],"tr":["Dilinizi seçin","Ara","Kapat","Sonuç yok"],"id":["Pilih bahasa Anda","Cari","Tutup","Tidak ada hasil"],"ur":["اپنی زبان منتخب کریں","تلاش","بند کریں","کوئی نتیجہ نہیں"],"ky":["Тилиңизди тандаңыз","Издөө","Жабуу","Натыйжа жок"],"fr":["Choisissez votre langue","Rechercher","Fermer","Aucun résultat"],"es-419":["Elige tu idioma","Buscar","Cerrar","Sin resultados"],"pt-BR":["Escolha seu idioma","Buscar","Fechar","Nenhum resultado"],"sw":["Chagua lugha yako","Tafuta","Funga","Hakuna matokeo"],"hi":["अपनी भाषा चुनें","खोजें","बंद करें","कोई परिणाम नहीं"],"bn":["আপনার ভাষা বেছে নিন","অনুসন্ধান","বন্ধ করুন","কোনো ফলাফল নেই"],"de":["Sprache auswählen","Suchen","Schließen","Keine Ergebnisse"],"it":["Scegli la lingua","Cerca","Chiudi","Nessun risultato"],"ja":["言語を選択","検索","閉じる","結果がありません"],"ko":["언어 선택","검색","닫기","결과 없음"],"ms":["Pilih bahasa anda","Cari","Tutup","Tiada hasil"],"nl":["Kies je taal","Zoeken","Sluiten","Geen resultaten"],"uk":["Виберіть мову","Пошук","Закрити","Немає результатів"],"zh-Hans":["选择语言","搜索","关闭","无结果"],"es":["Elige tu idioma","Buscar","Cerrar","Sin resultados"]};

const searchKey=text=>text.normalize('NFKD').replace(/\p{M}/gu,'').toLowerCase().trim();
const latinNames=new Intl.DisplayNames(['en'],{type:'language'});

const flags={
  en:'🇬🇧',ar:'🇸🇦',bn:'🇧🇩',de:'🇩🇪',es:'🇪🇸','es-419':'🌎',fr:'🇫🇷',hi:'🇮🇳',
  id:'🇮🇩',it:'🇮🇹',ja:'🇯🇵',kk:'🇰🇿',ko:'🇰🇷',ky:'🇰🇬',ms:'🇲🇾',nl:'🇳🇱','pt-BR':'🇧🇷',
  ru:'🇷🇺',sw:'🇹🇿',tr:'🇹🇷',uk:'🇺🇦',ur:'🇵🇰',uz:'🇺🇿','yue-Hant':'🇭🇰','zh-Hans':'🇨🇳'
};

export function addLanguageControl(island,register,select,pageMode) {
  const trigger=document.createElement('button');
  trigger.type='button';
  trigger.className='optical-button language-trigger';
  trigger.setAttribute('translate','no');
  const dropdown=Boolean(pageMode?.dropdown);
  const isRoute=Boolean(pageMode&&!dropdown);
  if(!isRoute)trigger.setAttribute('aria-haspopup','dialog');
  trigger.setAttribute('aria-expanded','false');
  trigger.setAttribute('aria-controls','site-language-panel');
  trigger.innerHTML='<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.55" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M3 5h11M8.5 3v2m3.8 0c-.7 5-4.2 8.3-9.3 10.3M5.5 8.2c1 2.2 2.8 4 5.7 5.4M13 21l4.2-10 4.3 10m-6.9-3.6h5.3"/></svg>';

  const panel=document.createElement(isRoute?'section':dropdown?'div':'dialog');
  panel.id='site-language-panel';
  panel.className='language-panel';
  if(dropdown){
    panel.classList.add('language-dropdown');
    panel.setAttribute('popover','auto');
    trigger.setAttribute('popovertarget',panel.id);
    panel.setAttribute('role','dialog');
  }
  if(isRoute){
    panel.classList.add('view','card-view','language-route');
    panel.dataset.page='language';
    panel.hidden=panel.inert=true;
  }
  panel.setAttribute('aria-labelledby','site-language-title');
  panel.setAttribute('translate','no');
  panel.innerHTML=`
    <section class="sheet language-card">
      <header class="language-header">
        <h2 id="site-language-title" tabindex="-1" autofocus></h2>
        <button type="button" class="language-close">
          <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" aria-hidden="true"><path d="m6.75 6.75 10.5 10.5m0-10.5-10.5 10.5"/></svg>
        </button>
      </header>
      <div class="language-search language-field">
        <input type="text" role="searchbox" inputmode="search" autocomplete="off" spellcheck="false">
      </div>
      <div class="language-wheel">
        <div class="language-options"></div>
        <p class="language-empty" role="status" hidden></p>
      </div>
    </section>`;
  if(dropdown){
    const surface=document.createElement('div');
    surface.className='language-dropdown-surface';
    surface.setAttribute('aria-hidden','true');
    panel.querySelector('.language-card').prepend(surface);
  }
  if(isRoute){
    const card=panel.querySelector('.language-card');
    const mark=document.createElement('div');
    mark.className='route-mast language-mast';
    mark.innerHTML='<span class="brand-name">HADITHLY</span>';
    card.prepend(mark);
  }
  const title=panel.querySelector('h2');
  const close=panel.querySelector('.language-close');
  const search=panel.querySelector('input');
  register(close,{optical:false,stretch:.09,travel:.65});
  register(search.parentElement,{optical:false,stretch:.018,travel:.3,pointerFocus:'input'});
  const list=panel.querySelector('.language-options');
  const empty=panel.querySelector('.language-empty');
  const choices=new Map();
  let effective='en';
  let displayOrder=[];
  let restoringFocus=false;
  const preferredChoice=()=>choices.get(effective);
  function arrange(around){
    let order=displayOrder.map(tag=>choices.get(tag));
    if(around&&isDial()){
      const index=order.indexOf(around);
      const start=(index-Math.floor(order.length/2)+order.length)%order.length;
      order=order.slice(start).concat(order.slice(0,start));
    }
    if(order.some((button,index)=>list.children[index]!==button)){
      const focused=list.contains(document.activeElement)?document.activeElement:null;
      list.append(...order);
      if(focused){
        restoringFocus=true;
        focused.focus({preventScroll:true});
        restoringFocus=false;
      }
    }
  }
  const linear=matchMedia('(prefers-reduced-motion: reduce), (forced-colors: active), (max-height: 440px)');
  let centered, frame=0, settleTimer=0, userScroll=false, inset=0;
  let wheelFrame=0, wheelDelta=0, driftFrame=0, virtualTop, pan, tapBlockedUntil=0;
  let paintedRows=new Set();
  const isDial=()=>list.hasAttribute('data-dial');
  const rowStep=()=>list.querySelector('.language-option').offsetHeight+parseFloat(getComputedStyle(list).rowGap);
  const visibleChoices=()=>[...list.children].filter(button=>!button.hidden);
  function stopScrollIntent(){
    userScroll=false;
    clearTimeout(settleTimer);
    if(wheelFrame)cancelAnimationFrame(wheelFrame);
    if(driftFrame)cancelAnimationFrame(driftFrame);
    wheelFrame=wheelDelta=driftFrame=0;
    virtualTop=undefined;
  }
  function wrapPosition(position){
    const rows=visibleChoices();
    if(position>=5&&position<=rows.length-6)return position;
    const nearest=Math.round(position);
    const index=((nearest%rows.length)+rows.length)%rows.length;
    arrange(rows[index]);
    return Math.floor(rows.length/2)+position-nearest;
  }
  function advance(distance){
    const step=rowStep();
    virtualTop=wrapPosition(((virtualTop??list.scrollTop)+distance)/step)*step;
    list.scrollTo({top:virtualTop,behavior:'instant'});
    if(frame)cancelAnimationFrame(frame);
    paint();
  }
  function advanceWheel(){
    wheelFrame=0;
    const distance=wheelDelta;
    wheelDelta=0;
    advance(distance);
    settleWhenIdle();
  }
  function paint(){
    frame=0;
    if(!isDial()||!list.clientHeight)return;
    const step=rowStep();
    const index=list.scrollTop/step;
    const rows=visibleChoices();
    const nearest=rows[Math.round(index)];
    if(centered!==nearest){
      centered?.removeAttribute('data-centered');
      nearest?.setAttribute('data-centered','');
      centered=nearest;
    }
    const nearby=new Set();
    for(let i=Math.max(0,Math.floor(index)-4);i<=Math.min(rows.length-1,Math.ceil(index)+4);i++){
      const button=rows[i];
      const units=Math.abs(i-index);
      const horizon=Math.min(1,units/4.5);
      nearby.add(button);
      button.style.setProperty('--dial-scale',1-Math.min(.31,units*.075));
      button.style.setProperty('--dial-opacity',1-.43*horizon);
      button.style.setProperty('--dial-blur',Math.max(0,horizon-.58)*7+'px');
    }
    for(const button of paintedRows){
      if(nearby.has(button))continue;
      for(const property of ['--dial-scale','--dial-opacity','--dial-blur'])button.style.removeProperty(property);
    }
    paintedRows=nearby;
  }

  function center(button,behavior='instant'){
    if(isDial()&&list.clientHeight)list.scrollTo({top:visibleChoices().indexOf(button)*rowStep(),behavior});
    else if(button&&!button.hidden)list.scrollTop=button.offsetTop;
    if(!frame)frame=requestAnimationFrame(paint);
  }
  function sizeWheel(){
    if(!isDial()||!list.clientHeight)return;
    const next=Math.max(0,(list.clientHeight-visibleChoices()[0].offsetHeight)/2);
    if(inset===next)return;
    inset=next;
    list.style.setProperty('--dial-inset',next+'px');
  }
  new ResizeObserver(()=>requestAnimationFrame(sizeWheel)).observe(list);
  function resetDial(target=preferredChoice()){
    stopScrollIntent();
    arrange(target);
    if(isDial())sizeWheel();
    center(target);
  }
  function settleWhenIdle(){
    clearTimeout(settleTimer);
    if(pan?.drag||driftFrame||!isDial())return;
    settleTimer=setTimeout(()=>{
      const commit=userScroll;
      stopScrollIntent();
      paint();
      if(!centered)return;
      if(commit){
        if(centered!==preferredChoice())centered.click();
        else center(centered,'smooth');
      }
    },155);
  }
  list.addEventListener('scroll',()=>{
    if(!frame)frame=requestAnimationFrame(paint);
    settleWhenIdle();
  },{passive:true});
  list.addEventListener('wheel',event=>{
    const mode=event.deltaMode;
    if(!isDial()||event.ctrlKey||event.shiftKey||Math.abs(event.deltaX)>Math.abs(event.deltaY)||!event.deltaY)return;
    event.preventDefault();
    if(driftFrame){cancelAnimationFrame(driftFrame);driftFrame=0;}
    userScroll=true;
    wheelDelta+=event.deltaY*(mode===1?rowStep():mode===2?list.clientHeight:1);
    if(!wheelFrame)wheelFrame=requestAnimationFrame(advanceWheel);
  },{passive:false});
  list.addEventListener('pointerdown',event=>{
    if(event.pointerType!=='touch'||!event.isPrimary||!isDial())return;
    stopScrollIntent();
    tapBlockedUntil=0;
    pan={id:event.pointerId,x:event.clientX,y:event.clientY,last:event.clientY,time:performance.now(),speed:0,drag:false};
  });
  list.addEventListener('pointermove',event=>{
    if(pan?.id!==event.pointerId||!isDial())return;
    const vertical=Math.abs(event.clientY-pan.y);
    if(!pan.drag){
      if(vertical<7||vertical<Math.abs(event.clientX-pan.x))return;
      pan.drag=true;
      list.setPointerCapture(event.pointerId);
    }
    const now=performance.now();
    const delta=pan.last-event.clientY;
    const speed=delta/Math.max(8,now-pan.time);
    pan.speed=pan.speed*.35+speed*.65;
    pan.last=event.clientY;
    pan.time=now;
    userScroll=true;
    advance(delta);
  });
  function finishPan(event){
    if(pan?.id!==event.pointerId||(event.type==='lostpointercapture'&&event.target!==list))return;
    const ended=pan;
    pan=null;
    if(!ended.drag)return;
    tapBlockedUntil=performance.now()+380;
    let time=performance.now();
    let speed=event.type==='pointerup'&&time-ended.time<120?Math.max(-5,Math.min(5,ended.speed)):0;
    function coast(now){
      const elapsed=Math.min(32,now-time);
      time=now;
      speed*=Math.exp(-elapsed/145);
      driftFrame=0;
      if(Math.abs(speed)<.055){settleWhenIdle();return;}
      advance(speed*elapsed);
      driftFrame=requestAnimationFrame(coast);
    }
    if(Math.abs(speed)>.15)driftFrame=requestAnimationFrame(coast);
    else settleWhenIdle();
  }
  for(const event of ['pointerup','pointercancel','lostpointercapture'])list.addEventListener(event,finishPan);
  list.addEventListener('click',event=>{
    if(event.detail&&performance.now()<tapBlockedUntil){
      event.preventDefault();
      event.stopImmediatePropagation();
    }
  },true);
  list.addEventListener('focusin',event=>{
    if(event.target.matches('.language-option')&&isTabFocus()){
      if(!restoringFocus)stopScrollIntent();
      focusGlassEdge(event.target,true);
    }
  });
  list.addEventListener('focusout',event=>{
    if(event.target.matches('.language-option'))focusGlassEdge(event.target,false);
  });
  for(const [locale,label] of Object.entries(labels)){
    const button=document.createElement('button');
    button.type='button';
    button.className='language-option';
    const text=document.createElement('span');
    text.textContent=label;
    text.lang=locale;
    text.dir='auto';
    const flag=document.createElement('span');
    flag.className='language-flag';
    flag.setAttribute('aria-hidden','true');
    flag.textContent=flags[locale];
    button.append(flag,text);
    register(button,{optical:false,stretch:.03,travel:.65,bendFactor:.004,focus:false,releaseOnVerticalPan:true});
    button.addEventListener('click',()=>{
      stopScrollIntent();
      if(search.value.trim()){
        search.value='';
        filter(false);
        resetDial(button);
      }else center(button,isDial()?'smooth':'instant');
      select(locale);
    });
    choices.set(locale,button);
    list.append(button);
  }
  function filter(reset=true){
    const query=searchKey(search.value);
    const localizedNames=new Intl.DisplayNames([effective],{type:'language'});
    list.toggleAttribute('data-dial',!query&&!linear.matches);
    if(!isDial()){
      centered?.removeAttribute('data-centered');
      centered=null;
      arrange();
    }
    let visible=0;
    for(const [id,button] of choices){
      const values=[labels[id],latinNames.of(id),localizedNames.of(id),id,...(id==='yue-Hant'?['Cantonese','粵語','香港','澳門']:[])];
      button.hidden=query!==''&&!values.some(value=>value&&searchKey(value).includes(query));
      if(!button.hidden)visible++;
    }
    empty.hidden=visible>0;
    if(reset){
      stopScrollIntent();
      if(query)list.scrollTop=0;
      else resetDial();
    }
    if(!frame)frame=requestAnimationFrame(paint);
  }
  linear.addEventListener('change',()=>{if(isOpen())filter();});
  search.addEventListener('focus',stopScrollIntent);
  search.addEventListener('input',()=>filter());
  search.addEventListener('keydown',event=>{
    if(event.key==='ArrowDown'){
      event.preventDefault();
      list.querySelector('button:not([hidden])')?.focus();
    }else if(event.key==='Enter'){
      event.preventDefault();
      const result=[...choices.values()].filter(button=>!button.hidden);
      if(result.length===1)result[0].click();
    }
  });
  const scrim=dropdown?document.createElement('div'):null;
  let openingFrame=0;
  const isOpen=()=>isRoute?!panel.hidden:dropdown?panel.matches(':popover-open'):panel.open;
  function setDropdownPainted(on){
    panel.toggleAttribute('data-picker-painted',on);
    scrim?.toggleAttribute('data-picker-visible',on);
  }
  function clearDropdownPaint(){
    cancelAnimationFrame(openingFrame);
    openingFrame=0;
    setDropdownPainted(false);
  }
  function positionDropdown(){
    const viewport=window.visualViewport;
    const top=trigger.offsetTop+trigger.offsetHeight;
    const keyboard=viewport&&isOpen()&&document.activeElement===search
      &&matchMedia('(pointer: coarse)').matches&&Math.abs(viewport.scale-1)<.01&&innerHeight-viewport.height>100;
    panel.style.setProperty('--picker-trigger-top',trigger.offsetTop+'px');
    panel.style.setProperty('--picker-trigger-bottom',top+'px');
    if(keyboard)panel.style.setProperty('--picker-visible-height',viewport.height+'px');
    else panel.style.removeProperty('--picker-visible-height');
    panel.style.setProperty('--picker-trigger-center-right',Math.max(0,innerWidth-trigger.offsetLeft-trigger.offsetWidth/2)+'px');
  }
  const dismiss=()=>{
    stopScrollIntent();
    if(isRoute)pageMode.close();
    else if(dropdown){
      clearDropdownPaint();
      panel.hidePopover();
      trigger.focus({preventScroll:true});
    }
    else panel.close();
  };
  trigger.addEventListener('click',event=>{
    if(dropdown)event.preventDefault();
    if(isOpen()){dismiss();return;}
    search.value='';
    filter();
    if(isRoute)pageMode.open(trigger,panel.querySelector('#site-language-title'));
    else if(dropdown){
      positionDropdown();
      panel.showPopover({source:trigger});
      resetDial();
      if(reduceMotion.matches)setDropdownPainted(true);
      else openingFrame=requestAnimationFrame(()=>{
        openingFrame=requestAnimationFrame(()=>{
          openingFrame=0;
          if(isOpen())setDropdownPainted(true);
        });
      });
    }else {
      panel.showModal();
      resetDial();
      trigger.setAttribute('aria-expanded','true');
    }
  });
  close.addEventListener('click',dismiss);
  panel.addEventListener('click',event=>{if(event.target===panel)dismiss();});
  panel.addEventListener('keydown',event=>{
    if(event.key!=='Escape')return;
    event.preventDefault();
    event.stopPropagation();
    dismiss();
  });
  panel.addEventListener('close',()=>{
    trigger.setAttribute('aria-expanded','false');
    trigger.focus({preventScroll:true});
  });
  if(isRoute){
    pageMode.mount(panel);
    document.addEventListener('keydown',event=>{
      if(event.key!=='Escape'||event.defaultPrevented||!isOpen())return;
      event.preventDefault();
      dismiss();
    });
    window.addEventListener('hadithly:view',event=>{
      const open=event.detail.next==='language';
      trigger.setAttribute('aria-expanded',String(open));
      if(open)resetDial();
      else stopScrollIntent();
    });
  }else document.body.append(panel);
  if(dropdown){
    scrim.className='language-dropdown-scrim';
    scrim.setAttribute('aria-hidden','true');
    document.body.append(scrim);
    panel.addEventListener('beforetoggle',event=>{
      if(event.newState==='closed')clearDropdownPaint();
    });
    panel.addEventListener('toggle',()=>{
      const open=isOpen();
      trigger.setAttribute('aria-expanded',String(open));
      if(!open){
        clearDropdownPaint();
        stopScrollIntent();
        }
    });
    const reposition=()=>{if(isOpen())positionDropdown();};
    window.addEventListener('resize',reposition);
    window.visualViewport?.addEventListener('resize',reposition);
  }
  island.insertBefore(trigger,island.querySelector('.corner-controls-toggle'));
  register(trigger);

  const reduceMotion=matchMedia('(prefers-reduced-motion: reduce)');
  const mirrorMotion=new Map();
  function captureMirror(direction){
    if(panel.dir===direction||!panel.dir||!isOpen()||reduceMotion.matches)return null;
    const viewport=list.getBoundingClientRect();
    const inView=visibleChoices().filter(row=>{
      const box=row.getBoundingClientRect();
      return box.bottom>viewport.top&&box.top<viewport.bottom;
    });
    const parts=[panel.querySelector('.language-mast'),title,close,empty,
      ...inView.flatMap(row=>[row,...row.children].filter(el=>el.matches('button, span')))];
    const positions=parts.filter(el=>el?.getClientRects().length).map(el=>{
      const rect=el.getBoundingClientRect();
      return [el,rect.left+rect.width/2,el.parentElement.closest('.language-option')];
    });
    for(const animation of mirrorMotion.values())animation.cancel();
    mirrorMotion.clear();
    return positions;
  }
  function animateMirror(positions){
    if(!positions)return;
    const options={duration:320,easing:'cubic-bezier(.22,.61,.36,1)'};
    const offsets=new Map(positions.flatMap(([el,from,row])=>{
      const rect=el.getBoundingClientRect();
      return rect.width?[[el,{x:from-(rect.left+rect.width/2),row}]]:[];
    }));
    for(const [el,{x,row}] of offsets){
      const scale=Number.parseFloat(row?.style.getPropertyValue('--dial-scale'))||1;
      const delta=(x-(offsets.get(row)?.x||0))/(isDial()?scale:1);
      if(Math.abs(delta)<1)continue;
      mirrorMotion.set(el,el.animate([{translate:delta+'px 0'},{translate:'0 0'}],options));
    }
    mirrorMotion.set(search,search.animate([{opacity:.25},{opacity:1}],{duration:220,easing:options.easing}));
  }

  function update(locale,automatic){
    const previous=effective;
    effective=locale;
    const heading=headings[locale==='es-419'?'es':locale]||headings.en;
    const [choose,find,dismiss,notFound]=pickerCopy[locale]||pickerCopy.en;
    const direction=locale==='ar'||locale==='ur'?'rtl':'ltr';
    const positions=captureMirror(direction);
    panel.lang=locale;
    panel.dir=direction;
    title.textContent=choose;
    search.placeholder=find;
    search.setAttribute('aria-label',find);
    close.setAttribute('aria-label',dismiss);
    empty.textContent=notFound;
    trigger.setAttribute('aria-label',heading);
    for(const [id,button] of choices){
      button.setAttribute('aria-pressed',String(id===locale));
    }
    if(isOpen()){
      filter(false);
      if(automatic&&isDial()&&!userScroll&&previous!==locale&&centered===choices.get(previous))resetDial(preferredChoice());
    }
    animateMirror(positions);
  }
  update.order=suggestions=>{
    const next=orderPickerLanguages(labels,suggestions,suggestions[0]||'en');
    if(next.join()===displayOrder.join())return;
    displayOrder=next;
    if(isOpen()&&!search.value.trim())resetDial();
    else arrange();
  };
  return update;
}
