import {websiteEvent} from './website-events.js';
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
  const check=document.querySelector('#join-check');
  const retryCheck=document.querySelector('#join-check-retry');
  const slot=check.parentElement;
  if(!config?.enabled||typeof config.endpoint!=='string')return;
  const endpoint=new URL(config.endpoint,location.origin);
  const local=['localhost','127.0.0.1','[::1]'].includes(location.hostname)&&config.preview===true&&endpoint.origin===location.origin;
  if(!local&&(endpoint.protocol!=='https:'||!config.turnstileSiteKey))return;
  const simulate=local && config.simulate===true;
  let token='';
  let widget;
  let sending=false;
  let joined=false;
  let count='';
  let challengeNotice=false;
  const clear=()=>{token='';ready();};

  function ready(){
    button.disabled=!local&&!token;
    button.setAttribute('aria-disabled',String(sending||joined));
  }

  function showChallenge(visible){
    slot.toggleAttribute('data-open',visible);
    slot.inert=!visible;
  }

  function checkFailed(){
    clear();
    showChallenge(false);
    retryCheck.hidden=false;
    challengeNotice=true;
    message.textContent='The spam check didn’t finish. Try again.';
  }

  function setupChallenge(){
    const render=()=>{
      widget=window.turnstile.render(check,{
        sitekey:config.turnstileSiteKey,action:'waitlist',theme:'dark',appearance:'interaction-only',
        size:slot.clientWidth < 300 ? 'compact' : 'flexible',
        'before-interactive-callback':()=>{
          showChallenge(true);
          challengeNotice=true;
          message.textContent='Complete the spam check to join.';
        },
        'expired-callback':()=>{clear();showChallenge(false);},
        'timeout-callback':checkFailed,
        'error-callback':checkFailed,
        callback:value=>{
          token=value;
          retryCheck.hidden=true;
          showChallenge(false);
          if(challengeNotice)message.textContent=count;
          challengeNotice=false;
          ready();
        }
      });
    };
    retryCheck.hidden=true;
    if(widget!=null){window.turnstile.reset(widget);return;}
    if(window.turnstile){render();return;}
    const script=document.createElement('script');
    script.src='https://challenges.cloudflare.com/turnstile/v0/api.js?render=explicit';
    script.async=true;
    script.onload=render;
    script.onerror=()=>{script.remove();checkFailed();};
    document.head.append(script);
  }

  retryCheck.addEventListener('click',setupChallenge);

  function loadCount(){
    const countURL=new URL('/waitlist/count',endpoint);
    fetch(countURL,{signal:AbortSignal.timeout(5000)}).then(async response=>{
      if(response.status!==200)return;
      const result=await response.json();
      if(!Number.isSafeInteger(result.count)||result.count<=100)return;
      count=new Intl.NumberFormat(document.documentElement.lang).format(result.count)+' readers on the waitlist';
      if(!sending&&!joined&&!challengeNotice&&!message.textContent)message.textContent=count;
    }).catch(()=>{});
  }

  const target=join.closest('[data-page]');
  const onVisible=new MutationObserver(()=>{
    if(target.hidden)return;
    onVisible.disconnect();
    if(!local)loadCount();
    if(!local)setupChallenge();
  });
  if(target.hidden)onVisible.observe(target,{attributes:true,attributeFilter:['hidden']});
  else{
    if(!local)loadCount();
    if(!local)setupChallenge();
  }
  form.hidden=false;
  message.textContent=simulate?'Local preview · No email will be sent.':'';
  ready();

  form.addEventListener('submit',async event=>{
    event.preventDefault();
    if(sending||joined||(!local&&!token))return;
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
