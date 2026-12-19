import * as THREE from './assets/three/three.module.min.js';
import { generateTerrain } from './wadi-terrain.js';
import { addSand } from './wadi-sand-renderer.js';

const vertex = `
  attribute vec3 tint;
  attribute float radius;
  attribute float seed;
  attribute vec3 surfaceNormal;
  attribute float seam;
  uniform float time;
  uniform float pixelRatio;
  uniform float viewportAspect;
  uniform float sway;
  uniform float revealAge;
  uniform vec3 hover;
  uniform vec3 pulse;
  varying vec3 ink;
  varying float density;
  varying float softEdge;
  varying float emission;
  varying vec2 tangentScreen;
  varying vec2 kernelAxes;

  void main() {
    vec3 point = position;
    float n = fract(seed * 57.13);
    float phase = point.x * .19 + point.z * .125 + point.y * .52;
    float field = sin(phase + time*.66 + sin(point.x*.23 - point.z*.15)*1.34);
    float pockets = pow(max(0., sin(point.x*.38 + point.z*.19 + point.y*.17) * .5 + .5), 2.);
    float breath = (.66 + .34 * field) * pockets;
    point.y += field * .056 * pockets * sway;
    vec4 view = modelViewMatrix * vec4(point, 1.);
    vec4 clip = projectionMatrix * view;
    float depth = -view.z;
    vec2 ratio = vec2(max(1., viewportAspect), max(1., 1. / viewportAspect));
    vec2 ndc = clip.xy / max(clip.w, .1);
    vec2 projected = ndc * ratio;
    float angle = atan(projected.y, projected.x);
    float spread = length(projected) / length(ratio);
    spread += sin(angle * 7. + spread * 9.) * .012 + sin(angle * 13. - spread * 7.) * .008;
    float sweepTime = clamp(revealAge / 1.95, 0., 1.);
    float front = -.065 + (1. - pow(1. - sweepTime, 1.16)) * 1.17;
    float separation = spread - front;
    float acquired = 1. - smoothstep(-.035, .034, separation);
    float pass = smoothstep(.025, .16, revealAge) * (1. - smoothstep(1.53, 1.95, revealAge));
    float spiral = angle + revealAge * 2.25 - .35;
    float head = pow(max(0., cos(spiral)), 9.);
    float echo = pow(max(0., cos(spiral + 2.68)), 15.);
    float crest = exp(-separation * separation / .00057) * pass * (.22 + .78*head + .53*echo);
    float filament = exp(-separation * separation / .000084) * pass * max(head, .69*echo);
    vec2 local = (ndc - hover.xy) * ratio;
    float distance = length(local);
    float well = exp(-distance*distance / .088) * hover.z;
    vec2 ripple = (ndc - pulse.xy) * ratio;
    float range = length(ripple);
    float ring = range - pulse.z * .54;
    float wave = exp(-ring*ring / .011) * exp(-pulse.z * 1.75);
    wave *= smoothstep(.01, .18, pulse.z) * (1. - smoothstep(1.2, 1.9, pulse.z));
    vec2 lift = (local / max(distance, .075) * well * .071
               + ripple / max(range, .075) * wave * .046) / ratio;
    lift += projected / max(length(projected), .06) * crest * .041 / ratio;
    lift.y += well * .022 / ratio.y;
    clip.xy += lift * clip.w;
    gl_Position = clip;

    float perspective = clamp(22. / max(depth, 1.), .68, 1.66);
    float haze = exp(-max(0., depth - 12.) * .017);
    float surface = dot(tint, vec3(.299, .587, .114));
    float struck = smoothstep(.20, .80, max(0., dot(surfaceNormal, vec3(-.518, .359, .777))));
    float rock = (1. - smoothstep(.53, .86, surfaceNormal.y)) * smoothstep(-.43, .34, point.y);
    float stratum = pow(.5 + .5*cos(point.y*9.7 + .42*sin(point.z*.28) + .22*sin(point.x*.32)), 5.);
    float facing = dot(surfaceNormal, normalize(cameraPosition - point));
    float frontFacing = mix(1., .13 + .87*smoothstep(-.17,.22,facing), rock);
    float bedding = rock * max(smoothstep(.045, .47, seam), .81*stratum*step(.64,n));
    float glint = smoothstep(.968, 1., n) * smoothstep(.06,.34,surface);
    float sweepGold = max(filament, crest*.32) * smoothstep(.41,.81,n);
    float tracing = max(glint*.72, sweepGold);
    float focus = max(bedding, tracing*.62);

    vec3 contour = vec3(surfaceNormal.z + .18*(1.-rock), 0., -surfaceNormal.x + .07*(1.-rock));
    contour = length(contour) > .07 ? normalize(contour) : vec3(1., 0., 0.);
    vec4 tangentClip = projectionMatrix * modelViewMatrix * vec4(contour, 0.);
    vec2 mapped = (tangentClip.xy - ndc*tangentClip.w) * ratio;
    tangentScreen = length(mapped) > .01 ? normalize(mapped) : vec2(1., 0.);

    vec3 copper = vec3(1., .405, .146);
    vec3 twilight = vec3(.116, .076, .177);
    float rockEdge = struck * smoothstep(.07,.32,surface) * smoothstep(.09,.47,seam);
    ink = mix(tint, twilight*.69, (1. - haze)*.55);
    ink *= (1.04 + .50*haze) * (.91 + .32*bedding + breath*.27*sway);
    ink += copper * rockEdge * (.16 + .27*focus) * haze;
    ink = mix(ink, copper, min(.77, glint*.23 + well*.15 + wave*.24));

    ink = mix(ink, vec3(1.36,.70,.19), sweepGold*.81);
    float visible = max(acquired, crest*.70);
    float holes = mix(.49 + .51*smoothstep(.13,.36,n), 1., max(bedding,rock*.49));
    float clarity = .71 + .20*haze + .21*focus + .14*glint + .05*rock;
    density = min(1., clarity * holes * (.77 + .23*stratum*rock + breath*.17*sway));
    density *= visible * frontFacing * (1. - .27*smoothstep(.44, 1., abs(ndc.y)));
    density = max(density, sweepGold*.91);
    softEdge = mix(4.1, 6.3, n);

    float stem = (1.42 + radius*.88 + .44*breath*sway + glint*.62) * perspective * pixelRatio;
    float foreground = 1. - smoothstep(8., 24., depth);
    float groundTaming = mix(1., .86, (1.-rock)*foreground);
    float longAxis = max(1.28, stem * groundTaming * (1.34 + .97*rock + 1.53*focus + .36*sweepGold));
    float width = mix(.87, .48, focus);
    float shortAxis = max(.95*pixelRatio, longAxis * width);
    float edgeGlow = smoothstep(.35,.81,rockEdge) * bedding * .61;
    float responsiveGlow = max(sweepGold*.88, wave*.42*smoothstep(.60,.88,n));
    emission = max(edgeGlow, responsiveGlow) * visible;
    float footprint = min(12.5, longAxis * (1. + emission*.57));
    kernelAxes = vec2(longAxis, shortAxis) / footprint;
    gl_PointSize = footprint;
  }
`;

const fragment = `
  varying vec3 ink;
  varying float density;
  varying float softEdge;
  varying float emission;
  varying vec2 tangentScreen;
  varying vec2 kernelAxes;
  void main() {
    vec2 local = (gl_PointCoord * 2. - 1.) * vec2(1., -1.);
    vec2 uv = vec2(dot(local, tangentScreen), dot(local, vec2(-tangentScreen.y, tangentScreen.x))) / kernelAxes;
    float r2 = dot(uv, uv);
    if (r2 > 1.62) discard;
    float core = exp(-r2 * softEdge) * (1. - smoothstep(.63, 1., r2)) * density;
    float halo = exp(-r2 * 2.05) * (1. - smoothstep(.69, 1.62, r2)) * emission * .16;
    float alpha = core + (1. - core)*halo;
    vec3 glow = vec3(.95, .245, .058);
    gl_FragColor = vec4(mix(ink, glow, halo / max(alpha, .001)), alpha);
    #include <colorspace_fragment>
  }
`;

const mouseExit = event => event.type === 'blur' || !event.relatedTarget;

export function initWadiSplat(host) {
  const motion = matchMedia('(prefers-reduced-motion: reduce)');
  const compact = matchMedia('(max-width: 740px), (pointer: coarse)').matches || (navigator.deviceMemory ?? 8) <= 4;
  const data = generateTerrain({ quality: compact ? 'low' : 'high' });
  const renderer = new THREE.WebGLRenderer({
    alpha: true,
    antialias: false,
    premultipliedAlpha: false,
    powerPreference: 'low-power',
  });
  renderer.setClearColor(0, 0);
  const canvas = renderer.domElement;
  canvas.style.cssText = 'display:block;width:100%;height:100%;pointer-events:none';
  canvas.setAttribute('aria-hidden', 'true');
  const camera = new THREE.PerspectiveCamera(47, 1, .15, 180);
  const scene = new THREE.Scene();
  const geometry = new THREE.BufferGeometry();
  const normal = data.normals ?? new Float32Array(data.positions.length);
  const seams = data.emission ?? new Float32Array(data.sizes.length);
  for (const [name, values, stride] of [
    ['position', data.positions, 3], ['tint', data.colors, 3],
    ['radius', data.sizes, 1], ['seed', data.seeds, 1],
    ['surfaceNormal', normal, 3], ['seam', seams, 1],
  ]) geometry.setAttribute(name, new THREE.BufferAttribute(values, stride));
  const uniforms = {
    time: { value: 0.7 },
    pixelRatio: { value: 1 },
    viewportAspect: { value: 1 },
    sway: { value: 1 },
    revealAge: { value: 3 },
    hover: { value: new THREE.Vector3(0, 0, 0) },
    pulse: { value: new THREE.Vector3(0, 0, 2) },
  };
  const removeSand = addSand(scene, uniforms, {compact});
  const material = new THREE.ShaderMaterial({
    uniforms,
    vertexShader: vertex,
    fragmentShader: fragment,
    transparent: true,
    depthWrite: false,
    depthTest: false,
    toneMapped: false,
  });
  const field = new THREE.Points(geometry, material);
  field.frustumCulled = false;
  scene.add(field);
  host.appendChild(canvas);

  let frame = 0, active = false, lost = false, disposed = false;
  let lastPaint = 0, elapsed = 0, last = 0;
  let revealAt;
  let w = 0, h = 0;
  let cursorX = 0, cursorY = 0, attention = 0;
  let panX = 0, panY = 0, pressAt = -1e4;
  const step = 1000 / (compact ? 30 : 60);

  function request() {
    if (!frame && active && !lost && !disposed && !document.hidden) {
      frame = requestAnimationFrame(draw);
    }
  }

  function stop() {
    cancelAnimationFrame(frame);
    frame = last = lastPaint = 0;
  }

  function resize() {
    const width = host.clientWidth, height = host.clientHeight;
    if (!width || !height) return;
    const ratio = Math.min(devicePixelRatio || 1, compact ? 1.0 : 1.33, 1800 / width, 1240 / height);
    if (width !== w || height !== h || ratio !== uniforms.pixelRatio.value) {
      w = width;
      h = height;
      renderer.setPixelRatio(ratio);
      renderer.setSize(w, h, false);
      uniforms.pixelRatio.value = ratio;
      camera.aspect = uniforms.viewportAspect.value = w / h;
      camera.fov = THREE.MathUtils.clamp(44 + Math.max(0, 1.28 - camera.aspect) * 35, 44, 74);
      camera.updateProjectionMatrix();
    }
    request();
  }

  function draw(now) {
    frame = 0;
    if (!active || lost || disposed || document.hidden || !w || !h) return;
    const calm = motion.matches;
    const delta = last ? Math.min((now - last) * .001, .1) : .016;
    last = now;
    elapsed += delta;
    if (!calm && lastPaint && now - lastPaint < step - 1.25) {
      request();
      return;
    }
    lastPaint = lastPaint ? now - (now - lastPaint) % step : now;

    const ease = 1. - Math.exp(-delta * 7.);
    const hover = uniforms.hover.value;
    if (calm) {
      hover.set(0, 0, 0);
      panX = panY = 0;
    } else {
      hover.x += (cursorX - hover.x) * ease;
      hover.y += (cursorY - hover.y) * ease;
      hover.z += (attention - hover.z) * ease;
      if (attention && now - pressAt > 550) attention *= Math.exp(-delta * .86);
      panX += (cursorX * hover.z - panX) * ease * .70;
      panY += (cursorY * hover.z - panY) * ease * .70;
    }
    uniforms.time.value = calm ? .7 : elapsed;
    uniforms.sway.value = calm ? 0 : 1;
    revealAt ??= now;
    uniforms.revealAge.value = calm ? 3 : Math.max(0, (now - revealAt) * .001);
    uniforms.pulse.value.z = calm ? 2 : (now - pressAt) * .001;
    camera.position.set(panX * .56, 3.2 + panY * .23, 12);
    camera.lookAt(panX * .10, 2.0 + panY * .045, -9);
    renderer.render(scene, camera);
    if (!host.hasAttribute('data-splat-ready')) {
      host.dataset.splatPoints = String(renderer.info.render.points);
      host.dataset.splatReady = '';
    }
    const mode = calm ? 'static' : 'animated';
    if (host.dataset.splatMode !== mode) host.dataset.splatMode = mode;
    if (!calm) request();
  }

  const canReact = () => active && !motion.matches && !lost && !document.hidden;
  function locate(event) {
    const bounds = host.getBoundingClientRect();
    if (!bounds.width || !bounds.height) return false;
    cursorX = THREE.MathUtils.clamp((event.clientX - bounds.left) * 2 / bounds.width - 1, -1, 1);
    cursorY = THREE.MathUtils.clamp(1 - (event.clientY - bounds.top) * 2 / bounds.height, -1, 1);
    return true;
  }

  function move(event) {
    if (canReact() && event.isPrimary && locate(event)) attention = event.pointerType === 'mouse' ? .72 : .59;
  }

  function press(event) {
    if (!canReact() || event.button !== 0 || !event.isPrimary) return;
    if (event.target instanceof Element && event.target.closest('.phone-stage,.dock,.sheet,button,a,input,textarea,select,summary')) return;
    if (!locate(event)) return;
    pressAt = performance.now();
    uniforms.pulse.value.set(cursorX, cursorY, 0);
    attention = 1;
  }

  function leave(event) {
    if (mouseExit(event)) attention = 0;
  }

  function release(event) {
    if (event.pointerType !== 'mouse') attention = 0;
  }

  function visibility() {
    if (document.hidden) stop();
    else request();
  }

  function contextLost(event) {
    event.preventDefault();
    lost = true;
    delete host.dataset.splatReady;
    stop();
  }

  function contextRestored() {
    lost = false;
    request();
  }

  const observer = new ResizeObserver(resize);
  observer.observe(host);
  window.addEventListener('pointermove', move, { capture: true, passive: true });
  window.addEventListener('pointerdown', press, { capture: true, passive: true });
  window.addEventListener('pointerout', leave, { passive: true });
  window.addEventListener('pointerup', release, { passive: true });
  window.addEventListener('pointercancel', release, { passive: true });
  window.addEventListener('blur', leave);
  document.addEventListener('visibilitychange', visibility);
  motion.addEventListener('change', request);
  canvas.addEventListener('webglcontextlost', contextLost);
  canvas.addEventListener('webglcontextrestored', contextRestored);
  resize();

  return {
    setActive(enabled) {
      const next = Boolean(enabled);
      if (disposed || next === active) return;
      active = next;
      if (active) { revealAt = undefined; resize(); request(); }
      else { stop(); attention = 0; }
    },
    dispose() {
      if (disposed) return;
      disposed = true;
      stop();
      observer.disconnect();
      window.removeEventListener('pointermove', move, true);
      window.removeEventListener('pointerdown', press, true);
      window.removeEventListener('pointerout', leave);
      window.removeEventListener('pointerup', release);
      window.removeEventListener('pointercancel', release);
      window.removeEventListener('blur', leave);
      document.removeEventListener('visibilitychange', visibility);
      motion.removeEventListener('change', request);
      canvas.removeEventListener('webglcontextlost', contextLost);
      canvas.removeEventListener('webglcontextrestored', contextRestored);
      removeSand();
      geometry.dispose();
      material.dispose();
      renderer.dispose();
      canvas.remove();
      delete host.dataset.splatReady;
      delete host.dataset.splatPoints;
      delete host.dataset.splatMode;
    },
  };
}
