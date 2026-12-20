const reduceMotion = matchMedia('(prefers-reduced-motion: reduce)');
const body = document.body;
let frame = 0;

function paint() {
  frame = 0;
  const offset = window.scrollY;
  const extent = Math.max(1, Math.min(640, innerHeight * (['home', 'waitlist'].includes(body.dataset.view) ? .56 : .50)));
  const progress = Math.min(1, Math.max(0, offset / extent));
  const opacity = 1 - progress * progress * (3 - 2 * progress);
  const travel = reduceMotion.matches ? 0 : -extent * .48 * progress;
  const scale = reduceMotion.matches ? 1 : 1 + Math.min(.18, Math.max(0, -offset / extent) * .4);
  body.style.setProperty('--scenery-travel', `${travel}px`);
  body.style.setProperty('--scenery-scale', String(scale));
  body.style.setProperty('--scenery-opacity', String(opacity));
}

function schedule() {
  if (!frame) frame = requestAnimationFrame(paint);
}

window.addEventListener('scroll', schedule, { passive: true });
window.addEventListener('resize', schedule, { passive: true });
reduceMotion.addEventListener('change', schedule);
new MutationObserver(schedule).observe(body, { attributes: true, attributeFilter: ['data-view'] });
paint();
