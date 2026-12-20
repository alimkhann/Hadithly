import {WebHaptics} from './assets/haptics/index.mjs';

const touch = matchMedia('(any-pointer:coarse)');
let engine;
let last = -Infinity;
export function pulse(kind = 'selection') {
  const now = performance.now();
  if (!WebHaptics.isSupported || !touch.matches || now - last < 90 || document.hidden) return;
  last = now;
  try {
    engine ??= new WebHaptics();
    // Send a single, brief pulse. The default presets split it into on/off fragments.
    const duration = kind === 'light' ? 20 : 14;
    engine.trigger([{duration, intensity: 1}]).catch(() => {});
  } catch {}
}
window.addEventListener('pagehide', () => {
  engine?.destroy();
  engine = null;
});
