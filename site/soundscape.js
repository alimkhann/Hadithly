import {pulse} from './tactile.js?v=route-settle-1';

const sound = document.createElement('button');
sound.type='button';
sound.className='optical-button home-sound';
sound.setAttribute('aria-pressed','false');
sound.setAttribute('aria-label','Ambient sound');
sound.innerHTML='<svg viewBox="0 0 28 28" aria-hidden="true"><g class="levels"><path d="M4 12v4"/><path d="M9 8v12"/><path d="M14 4v20"/><path d="M19 9v10"/><path d="M24 12v4"/></g><path class="slash" d="M4 4l20 20"/></svg>';
document.querySelector('.island').append(sound);
const AudioContextClass = window.AudioContext || window.webkitAudioContext;
const audioURL = new URL('./assets/audio/hadithly-ambiment.m4a', import.meta.url);
const bedDuration = 1024 * 4219 / 24000;
const studioLevel = 1.68;
const motionPreference = matchMedia('(prefers-reduced-motion: reduce)');
const soundPreference = 'hadithly.ambient-sound';

if (AudioContextClass) {
  const button=sound;
  let wanted=false;
  let preference;
  try { preference=localStorage.getItem(soundPreference); } catch {}
  const bars=[...button.querySelectorAll('.levels path')];
  let analyser, samples, meter=0;
  const levels=bars.map(()=>.46);
  let context;
  let master;
  let bed;
  let buffer;
  let loading;
  let pauseTimer;
  let envelope = { from: 0, to: 0, at: 0, time: 1.4 };

  const inside = () => !document.hidden;
  const running = () => context?.state === 'running';
  const playing = () => wanted && inside() && running() && !!buffer;

  function fade(to) {
    if (envelope.to === to) return;
    const at = context.currentTime;
    const elapsed = Math.max(0, at - envelope.at);
    const from = envelope.to + (envelope.from - envelope.to) * Math.exp(-elapsed / envelope.time);
    const time = to > 0 ? 1.4 : .142;
    envelope = { from, to, at, time };
    master.gain.cancelScheduledValues(at);
    master.gain.setValueAtTime(from, at);
    master.gain.setTargetAtTime(to, at, time);
  }

  function updateMeter() {
    meter=0;
    if (!playing() || motionPreference.matches) return;
    analyser.getFloatTimeDomainData(samples);
    const width=Math.floor(samples.length/bars.length);
    bars.forEach((bar,i)=>{
      let low=0, high=0;
      for (let j=i*width;j<(i+1)*width;j++) {
        const value=samples[j];
        low=Math.min(low,value);
        high=Math.max(high,value);
      }
      const height=.23+.77*Math.min(1,Math.sqrt(Math.max(0,high-low-.0001)/.018));
      levels[i]+=(height-levels[i])*(height>levels[i]?.65:.32);
      bar.style.transform='scaleY('+levels[i].toFixed(3)+')';
    });
    meter=setTimeout(updateMeter,42);
  }

  function refreshMeter(on) {
    if (on && !motionPreference.matches) {
      if (!meter) updateMeter();
    } else {
      clearTimeout(meter);
      meter=0;
      bars.forEach(bar=>bar.style.removeProperty('transform'));
    }
  }

  function refresh() {
    const on = playing();
    if (on && !bed) {
      bed = context.createBufferSource();
      bed.buffer = buffer;
      bed.loop = true;
      bed.loopEnd = Math.min(buffer.duration, bedDuration);
      bed.connect(master);
      bed.start();
    }
    refreshMeter(on);
    button.setAttribute('aria-pressed', String(on));
    button.toggleAttribute('data-pending', wanted && !on);
    button.disabled = wanted && !on;
    button.title = on ? 'Mute ambient sound' : wanted ? 'Starting ambient sound' : 'Play ambient sound';
    if (!context) return;
    if (wanted && inside()) {
      clearTimeout(pauseTimer);
      pauseTimer = undefined;
    } else if (running() && !pauseTimer) {
      pauseTimer = setTimeout(() => {
        pauseTimer = undefined;
        if (!wanted || !inside()) context.suspend().then(() => {
          if (wanted && inside()) enable();
        }).catch(() => {});
      }, 880);
    }
    fade(on ? studioLevel : 0);
  }

  function load() {
    if (!wanted || !inside() || !running() || loading || buffer) return;
    loading = fetch(audioURL, {signal: AbortSignal.timeout(8000)})
      .then(response => {
        if (!response.ok) throw Error('Ambient sound unavailable');
        return response.arrayBuffer();
      })
      .then(bytes => context.decodeAudioData(bytes))
      .then(result => { buffer = result; refresh(); })
      .catch(() => {wanted=false;refresh();})
      .finally(() => { loading = undefined; });
  }

  function stateChange() {
    load();
    refresh();
  }

  function makeContext() {
    try {
      return new AudioContextClass({ sampleRate: 24000 });
    } catch {
      return new AudioContextClass();
    }
  }

  function enable() {
    if (!wanted || !inside()) return;
    try {
      if (!context) {
        context = makeContext();
        master = context.createGain();
        master.gain.value = 0;
        analyser=context.createAnalyser();
        analyser.fftSize=2048;
        samples=new Float32Array(analyser.fftSize);
        master.connect(analyser);
        analyser.connect(context.destination);
        context.addEventListener('statechange', stateChange);
      }
      if (!running()) context.resume().then(stateChange).catch(() => {wanted=false;refresh();});
      else stateChange();
    } catch {wanted=false;refresh();}
  }

  function sync() {
    if (wanted && inside()) enable();
    else refresh();
  }

  button.addEventListener('click', e => {
    if (e.detail) pulse('light');
    wanted = !wanted;
    preference=wanted?'on':'off';
    try { localStorage.setItem(soundPreference,preference); } catch {}
    sync();
  });

  function startAmbient(event) {
    if(!event.isTrusted || !inside() || event.defaultPrevented ||
      event.target.closest?.('.optical-button, input, textarea, select, [contenteditable]') ||
      (event.type==='keydown' && (event.repeat || !['Enter',' '].includes(event.key)))) return;
    document.removeEventListener('click',startAmbient,true);
    document.removeEventListener('keydown',startAmbient,true);
    if(preference==='off'||wanted)return;
    wanted=true;
    enable();
  }
  document.addEventListener('click',startAmbient,true);
  document.addEventListener('keydown',startAmbient,true);
  motionPreference.addEventListener('change',()=>refreshMeter(playing()));
  // Only start on load when the browser explicitly says audible Web Audio is allowed.
  if(preference!=='off' && navigator.getAutoplayPolicy?.('audiocontext')==='allowed') wanted=true;
  document.addEventListener('visibilitychange',sync);
  window.addEventListener('pagehide',()=>context?.suspend().catch(()=>{}));
  window.addEventListener('pageshow',sync);
  sync();
} else {
  sound.disabled=true;
  sound.title='Ambient sound unavailable';
}
