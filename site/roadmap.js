export function startRoadmap() {
  const roadmap = document.querySelector('.roadmap');
  if (!roadmap) return;
  const trigger = roadmap.querySelector('.roadmap-trigger');
  const reveal = roadmap.querySelector('.roadmap-reveal');

  trigger.addEventListener('click', () => {
    const expanded = trigger.getAttribute('aria-expanded') !== 'true';
    if (!expanded && reveal.contains(document.activeElement)) trigger.focus({ preventScroll: true });
    trigger.setAttribute('aria-expanded', String(expanded));
    roadmap.toggleAttribute('data-expanded', expanded);
    reveal.inert = !expanded;
  });
}
