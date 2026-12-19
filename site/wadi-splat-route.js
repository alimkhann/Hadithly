const body = document.body;
const root = document.documentElement;
const forcedColors = matchMedia('(forced-colors: active)');
const mainRoutes = new Set(['waitlist', 'notes']);
const sceneOnly = body.hasAttribute('data-splat-lab');
const plain = new URLSearchParams(location.search).get('bg') === 'black';
let controller;
let pending;
let frame;

function isSettled() {
  if (forcedColors.matches || plain) return false;
  if (sceneOnly) return true;
  const { view } = body.dataset;
  if (!mainRoutes.has(view) || !body.hasAttribute('data-experience-ready')) return false;
  const panel = document.querySelector(`[data-page="${view}"]`);
  return panel && !panel.matches('[data-enter],[data-particle-pending]');
}

function sync() {
  const active = isSettled();
  if (frame) frame.toggleAttribute('data-active', active);
  controller?.setActive(active);
  if (!active || pending) return;
  frame = document.createElement('div');
  frame.className = 'wadi-splat-frame';
  frame.setAttribute('aria-hidden', 'true');
  frame.setAttribute('data-active', '');
  body.prepend(frame);
  pending = import('./wadi-splat.js?v=bedrock').then(({ initWadiSplat }) => {
    controller = initWadiSplat(frame);
    controller?.setActive(isSettled());
  }).catch(() => frame.remove());
}

new MutationObserver(sync).observe(root, {
  subtree: true,
  attributes: true,
  attributeFilter: ['data-view','data-enter','data-particle-pending','data-experience-ready']
});
forcedColors.addEventListener('change', sync);
sync();
