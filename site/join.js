import {translate} from './site-language.js?v=regional-order-1';
import {websiteEvent} from './website-events.js';
import {clearGlassError,signalGlassError} from './glass-edge.js?v=3';
const reduceMotion = matchMedia('(prefers-reduced-motion: reduce)');
const forcedColors = matchMedia('(forced-colors: active)');

function showReceipt(join, form, confirmation, restoreFocus) {
  const capsule = form.parentElement;
  const from = capsule.getBoundingClientRect().height;
  join.style.setProperty('--join-reserved-height', `${join.getBoundingClientRect().height}px`);
  const animate = from > 0 && !reduceMotion.matches && !forcedColors.matches
    && typeof confirmation.animate === 'function';
  const finish = () => {
    form.hidden = true;
    form.reset();
    capsule.style.removeProperty('height');
    delete join.dataset.morph;
  };

  form.inert = true;
  confirmation.inert = false;
  if (animate) {
    capsule.style.height = `${from}px`;
    join.dataset.morph = '';
  }
  join.dataset.state = 'done';

  if (!animate) {
    finish();
  } else {
    const to = confirmation.getBoundingClientRect().height;
    const easing = getComputedStyle(join).getPropertyValue('--reveal-ease').trim() || 'ease';
    const outgoing = form.animate([
      { opacity: 1, transform: 'translateY(0)' },
      { opacity: 0, transform: 'translateY(-3px)' }
    ], { duration: 240, easing, fill: 'both' });
    const incoming = confirmation.animate([
      { opacity: 0, transform: 'translateY(5px) scale(.986)', filter: 'blur(5px)' },
      { opacity: .55, transform: 'translateY(2px) scale(.994)', filter: 'blur(2px)', offset: .40 },
      { opacity: 1, transform: 'none', filter: 'none' }
    ], { duration: 570, delay: 85, easing, fill: 'both' });
    const motion = [outgoing, incoming];
    if (Math.abs(to - from) > 2) {
      motion.push(capsule.animate([{ height: `${from}px` }, { height: `${to}px` }],
        { duration: 555, delay: 85, easing, fill: 'both' }));
    }
    const settle = () => {
      finish();
      for (const effect of motion) effect.cancel();
      reduceMotion.removeEventListener('change', settle);
    };
    reduceMotion.addEventListener('change', settle, { once: true });
    Promise.allSettled(motion.map(effect => effect.finished)).then(settle);
  }
  if (restoreFocus) confirmation.focus({ preventScroll: true });
}

export function startWaitlist(){
  const config=window.HADITHLY_WAITLIST;
  const form=document.querySelector('#waitlist-form');
  const join=document.querySelector('#join');
  const confirmation=document.querySelector('#join-done');
  const message=document.querySelector('#join-status');
  const button=document.querySelector('#join-button');
  const email=form.elements.email;
  const emailError=document.querySelector('#join-email-error');
  const check=document.querySelector('#join-check');
  const retryCheck=document.querySelector('#join-check-retry');
  const slot=check.parentElement;
  const target=join.closest('[data-page]');
  if(!config?.enabled||typeof config.endpoint!=='string')return;
  const endpoint=new URL(config.endpoint,location.origin);
  const local=['localhost','127.0.0.1','[::1]'].includes(location.hostname)&&config.preview===true&&endpoint.origin===location.origin;
  if(!local&&(endpoint.protocol!=='https:'||!config.turnstileSiteKey))return;
  const simulate=local && config.simulate===true;
  let token='';
  let widget;
  let widgetSize;
  let challengeScript;
  let widgetGeneration=0;
  let challengeExpired=false;
  let pendingEmail;
  let sending=false;
  let joined=false;
  let count=null;
  let countCopy='';
  function renderCount(){
    if(!count)return;
    const previous=countCopy;
    const number=new Intl.NumberFormat(document.documentElement.lang).format(count);
    countCopy=translate('{count} readers on the waitlist').replace('{count}',number);
    if(!sending&&!joined&&!challengeNotice&&(!message.textContent||message.textContent===previous))
      message.textContent=countCopy;
  }
  window.addEventListener('hadithly:language',renderCount);
  let challengeNotice=false;
  const clear=()=>{token='';ready();};

  function ready(){
    button.setAttribute('aria-disabled',String(sending||joined));
  }

  function showChallenge(visible){
    if(!visible&&slot.contains(document.activeElement)){
      const next=token?button:email;
      next.focus({preventScroll:true});
    }
    slot.inert=!visible;
    slot.toggleAttribute('data-open',visible);
  }

  function checkFailed(){
    pendingEmail=undefined;
    clear();
    showChallenge(false);
    retryCheck.hidden=false;
    challengeNotice=true;
    message.textContent='The spam check didn’t finish. Try again.';
  }

  const challengeSize=()=>check.clientWidth<300?'compact':'flexible';

  function renderChallenge(){
    widgetSize=challengeSize();
    challengeExpired=false;
    const generation=++widgetGeneration;
    const current=handler=>(...args)=>{
      if(generation===widgetGeneration&&!joined)return handler(...args);
    };
    widget=window.turnstile.render(check,{
      sitekey:config.turnstileSiteKey,action:'waitlist',theme:'dark',appearance:'always',
      size:widgetSize,
      'before-interactive-callback':current(()=>{
        showChallenge(true);
        challengeNotice=true;
        message.textContent='Complete the spam check to join.';
      }),
      'expired-callback':current(()=>{
        challengeExpired=true;
        pendingEmail=undefined;
        clear();
        showChallenge(false);
        if(challengeNotice)message.textContent=countCopy;
        challengeNotice=false;
      }),
      'timeout-callback':current(checkFailed),
      'error-callback':current(checkFailed),
      callback:current(value=>{
        token=value;
        challengeExpired=false;
        retryCheck.hidden=true;
        ready();
        showChallenge(false);
        if(challengeNotice)message.textContent=countCopy;
        challengeNotice=false;
        const requested=pendingEmail;
        pendingEmail=undefined;
        if(requested===email.value&&!target.hidden)form.requestSubmit();
      })
    });
  }

  function setupChallenge(){
    retryCheck.hidden=true;
    if(widget!=null){challengeExpired=false;window.turnstile.reset(widget);return;}
    if(window.turnstile){renderChallenge();return;}
    if(challengeScript)return;
    const script=document.createElement('script');
    script.src='https://challenges.cloudflare.com/turnstile/v0/api.js?render=explicit';
    script.async=true;
    challengeScript=script;
    script.onload=()=>{challengeScript=null;renderChallenge();};
    script.onerror=()=>{challengeScript=null;script.remove();checkFailed();};
    document.head.append(script);
  }

  let emailShake;
  email.addEventListener('invalid',event=>{
    event.preventDefault();
    email.setAttribute('aria-invalid','true');
    emailError.textContent=email.validity.valueMissing?'Enter your email address.':'Enter a valid email address.';
    email.focus({preventScroll:true});
    signalGlassError(form);
    if(reduceMotion.matches||forcedColors.matches)return;
    emailShake?.cancel();
    emailShake=form.animate(
      ['0','-6px','5px','-3px','2px','0'].map(translate=>({translate})),
      {duration:280,easing:'cubic-bezier(.22,.61,.36,1)'}
    );
  });
  email.addEventListener('input',()=>{
    if(pendingEmail!==email.value)pendingEmail=undefined;
    email.removeAttribute('aria-invalid');
    emailError.textContent='';
    clearGlassError(form);
    emailShake?.cancel();
  });
  reduceMotion.addEventListener('change',()=>emailShake?.cancel());
  retryCheck.addEventListener('click',setupChallenge);
  if(!local){
    new ResizeObserver(([entry])=>{
      if(!entry.contentRect.width||widget==null||token||sending||joined)return;
      const size=challengeSize();
      if(size===widgetSize||(size==='flexible'&&slot.hasAttribute('data-open')))return;
      const previous=widget;
      widget=undefined;
      ++widgetGeneration;
      showChallenge(false);
      window.turnstile.remove(previous);
      renderChallenge();
    }).observe(check);
  }

  function loadCount(){
    const countURL=new URL('/waitlist/count',endpoint);
    fetch(countURL,{signal:AbortSignal.timeout(5000)}).then(async response=>{
      if(response.status!==200)return;
      const result=await response.json();
      if(!Number.isSafeInteger(result.count)||result.count<=100)return;
      count=result.count;
      renderCount();
    }).catch(()=>{});
  }

  if(!local){
    new MutationObserver(()=>{if(target.hidden)pendingEmail=undefined;})
      .observe(target,{attributes:true,attributeFilter:['hidden']});
    // Keep the challenge out of passive visits. Start it as soon as someone
    // begins the form, including keyboard focus and browser autofill.
    const startChallenge=()=>{
      for(const type of ['focusin','input','pointerdown'])form.removeEventListener(type,startChallenge);
      if(widget==null&&retryCheck.hidden)setupChallenge();
    };
    for(const type of ['focusin','input','pointerdown'])form.addEventListener(type,startChallenge);
    if(email.value)startChallenge();
  }
  const onVisible=new MutationObserver(()=>{
    if(target.hidden)return;
    onVisible.disconnect();
    if(!local)loadCount();
  });
  if(target.hidden)onVisible.observe(target,{attributes:true,attributeFilter:['hidden']});
  else if(!local)loadCount();
  form.hidden=false;
  button.disabled=false;
  message.textContent=simulate?'Local preview · No email will be sent.':'';
  ready();

  form.addEventListener('submit',async event=>{
    event.preventDefault();
    if(sending||joined)return;
    if(!local&&!token){
      pendingEmail=email.value;
      challengeNotice=true;
      message.textContent='Complete the spam check to join.';
      if(widget==null||challengeExpired||!retryCheck.hidden)setupChallenge();
      return;
    }
    if(simulate){
      joined=true;
      confirmation.querySelector('span').textContent='Preview complete';
      message.textContent='No address was saved. Join at hadithly.app.';
      showReceipt(join,form,confirmation,form.contains(document.activeElement));
      return;
    }
    sending=true;
    challengeNotice=false;
    join.dataset.state='sending';
    form.setAttribute('aria-busy','true');
    ready();
    message.textContent='Submitting…';
    const data=new FormData(form);
    try{
      const response=await fetch(endpoint,{
        method:'POST',
        headers:{'Content-Type':'application/json'},
        body:JSON.stringify({email:data.get('email'),website:data.get('website'),token,consent:'beta-launch-v2'}),
        signal:AbortSignal.timeout(12000)
      });
      if(response.status===202){
        websiteEvent('web_waitlist_joined');
        const focus=form.contains(document.activeElement);
        joined=true;
        retryCheck.hidden=true;
        showChallenge(false);
        message.textContent='JazakAllahu khayran. No further action is needed.';
        showReceipt(join,form,confirmation,focus);
      }else{
        message.textContent=response.status===429?'Too many attempts. Try again later.':'Couldn’t join the waitlist. Please try again.';
      }
    }catch{
      message.textContent='Couldn’t reach the waitlist. Try again.';
    }finally{
      sending=false;
      form.removeAttribute('aria-busy');
      if(!joined){
        delete join.dataset.state;
        if(widget!=null){clear();window.turnstile.reset(widget);}
      }
      ready();
    }
  });
}
