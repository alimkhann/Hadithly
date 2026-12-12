(() => {
  if ('FontFace' in window) {
    const book = new FontFace('Literata', 'url(/assets/literata.woff2) format("woff2")', {
      weight: '200 900',
      display: 'swap',
    });
    document.fonts.add(book);
  }

  const preview = document.querySelector('dialog');
  const video = preview.querySelector('video');
  const play = document.querySelector('.play');
  if (preview.showModal) {
    play.addEventListener('click', event => {
      if (event.metaKey || event.ctrlKey || event.shiftKey || event.defaultPrevented) return;
      event.preventDefault();
      preview.showModal();
      video.play().catch(() => {});
    });
    preview.addEventListener('click', event => {
      if (event.target === preview) preview.close();
    });
    preview.addEventListener('close', () => {
      video.pause();
      video.currentTime = 0;
    });
  }

  const screens = document.querySelectorAll('.switcher a');
  function selectScreen() {
    const current = [...screens].find(link => link.hash === location.hash) || screens[0];
    for (const link of screens) {
      if (link === current) link.setAttribute('aria-current', 'location');
      else link.removeAttribute('aria-current');
    }
  }

  selectScreen();
  window.addEventListener('hashchange', selectScreen);

  const calm = matchMedia('(prefers-reduced-motion: reduce)');
  const solid = matchMedia('(forced-colors: active), (prefers-contrast: more), (prefers-reduced-transparency: reduce)');
  const landscape = document.querySelector('.landscape');
  const sand = document.querySelector('.sand');
  const controls = [...document.querySelectorAll('.glass, .switcher')];
  const clamp = x => Math.max(-1, Math.min(1, x));

  function refract(button) {
    const scene = button.matches('.switcher') ? sand : landscape;
    if (solid.matches || !scene.naturalWidth || !scene.clientWidth) return;
    const lens = button.querySelector('canvas') || document.createElement('canvas');
    const ctx = lens.getContext('2d', { willReadFrequently: true });
    if (!ctx) return;
    const box = button.getBoundingClientRect();
    const photo = scene.getBoundingClientRect();
    const density = Math.min(devicePixelRatio, 2);
    const width = lens.width = Math.round(box.width * density);
    const height = lens.height = Math.round(box.height * density);
    if (!width || !height) return;
    const zoom = Math.max(photo.width / scene.naturalWidth, photo.height / scene.naturalHeight);
    const [u, v] = getComputedStyle(scene).objectPosition.split(' ').map(value => parseFloat(value) / 100);
    const left = photo.left - box.left + (photo.width - scene.naturalWidth * zoom) * u;
    const top = photo.top - box.top + (photo.height - scene.naturalHeight * zoom) * v;
    ctx.drawImage(scene, left * density, top * density, scene.naturalWidth * zoom * density, scene.naturalHeight * zoom * density);
    const source = new Uint32Array(ctx.getImageData(0, 0, width, height).data.buffer);
    const result = ctx.createImageData(width, height);
    const pixels = new Uint32Array(result.data.buffer);
    const radius = Math.min(width, height) / 2;
    const rim = Math.min(14 * density, radius);
    const half = width / 2 - radius;
    for (let y = 0; y < height; y++) {
      const dy = y + .5 - height / 2;
      for (let x = 0; x < width; x++) {
        const dx = x + .5 - width / 2;
        const nx = dx - Math.max(-half, Math.min(half, dx));
        const length = Math.sqrt(nx * nx + dy * dy);
        const depth = radius - length;
        if (depth < 0) continue;
        if (depth >= rim) {
          pixels[y * width + x] = source[y * width + x];
          continue;
        }
        const sine = 1 - depth / rim;
        const angle = Math.asin(sine) - Math.asin(sine / 1.5);
        const bend = Math.tan(angle) * rim * .8 / length;
        pixels[y * width + x] = source[Math.round(y - dy * bend) * width + Math.round(x - nx * bend)];
      }
    }
    ctx.putImageData(result, 0, 0);
    if (!lens.parentElement) {
      lens.setAttribute('aria-hidden', 'true');
      button.prepend(lens);
    }
  }

  function attachSpring(control) {
    const values = [0, 0, 0];
    const velocity = [0, 0, 0];
    const goal = [0, 0, 0];
    let origin;
    let frame;
    let last;
    let moved = false;

    function tick(time) {
      const dt = Math.min((time - last) / 1000, .032);
      last = time;
      let active = false;
      for (let i = 0; i < values.length; i++) {
        const error = goal[i] - values[i];
        velocity[i] += (338 * error - 26 * velocity[i]) * dt;
        values[i] += velocity[i] * dt;
        if (Math.abs(error) + Math.abs(velocity[i]) > .002) active = true;
      }
      const [x, y, pressure] = values;
      const scale = 1 + pressure * .055;
      control.style.transform = active || origin
        ? `perspective(420px) translate(${x * 7}px, ${y * 5}px) rotateX(${-y * 9}deg) rotateY(${x * 8}deg) scale(${scale})`
        : '';
      frame = active ? requestAnimationFrame(tick) : 0;
    }

    function wake() {
      if (frame || calm.matches) return;
      last = performance.now();
      frame = requestAnimationFrame(tick);
    }

    function track(event) {
      if (calm.matches || !event.isPrimary) return;
      const box = control.getBoundingClientRect();
      const x = clamp(2 * (event.clientX - box.left) / box.width - 1);
      const y = clamp(2 * (event.clientY - box.top) / box.height - 1);
      control.style.setProperty('--x', `${50 + x * 50}%`);
      control.style.setProperty('--y', `${50 + y * 50}%`);
      if (!origin) return;
      const dx = event.clientX - origin.x;
      const dy = event.clientY - origin.y;
      if (Math.hypot(dx, dy) > 12) moved = true;
      goal[0] = clamp(x * .5 + dx / 45);
      goal[1] = clamp(y * .5 + dy / 32);
      wake();
    }

    function release() {
      origin = null;
      goal.fill(0);
      control.style.removeProperty('--x');
      control.style.removeProperty('--y');
      wake();
    }

    control.addEventListener('pointerdown', event => {
      moved = false;
      if (event.button !== 0 || !event.isPrimary || calm.matches) return;
      origin = { x: event.clientX, y: event.clientY };
      event.target.closest('a')?.setPointerCapture(event.pointerId);
      goal[2] = 1;
      track(event);
    });
    control.addEventListener('dragstart', event => event.preventDefault());
    control.addEventListener('click', event => {
      if (moved && event.detail) event.preventDefault();
    }, true);
    control.addEventListener('pointermove', track);
    control.addEventListener('lostpointercapture', release);
    control.addEventListener('pointerup', release);
    control.addEventListener('pointercancel', release);
    calm.addEventListener('change', () => {
      cancelAnimationFrame(frame);
      frame = 0;
      velocity.fill(0);
      values.fill(0);
      control.style.transform = '';
      release();
    });
    control.addEventListener('pointerleave', () => {
      if (!origin) release();
    });
  }

  controls.forEach(attachSpring);
  const refresh = () => controls.forEach(refract);
  for (const image of [landscape, sand]) {
    if (!image.complete) image.addEventListener('load', refresh, { once: true });
  }
  document.fonts.ready.then(refresh);
  solid.addEventListener('change', refresh);
  if ('ResizeObserver' in window) {
    const observer = new ResizeObserver(refresh);
    [landscape, sand, ...controls].forEach(item => observer.observe(item));
  }
})();
