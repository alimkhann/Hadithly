import { rasterParticleBrush } from './waitlist-particles-cpu.js';

const particleInk = import('./assets/hadithly-particle-ink.js').catch(() => null);

const lifetime = 2380;
const splashScale = 2.5;
const pointerScale = 2;
const optics = { warpScale: 1.48, pointerFalloff: 4.2, evacuationGain: .58 };
const method = { alpha: true, premultipliedAlpha: true, antialias: false, depth: false, stencil: false, preserveDrawingBuffer: false };
const vertex = `#version 300 es
precision highp float;

in vec2 origin;
in vec3 ink;
in vec4 chance;
uniform vec2 view;
uniform float size;
uniform float time;
uniform float dpr;
uniform float grainScale;
uniform vec3 touch;
uniform vec2 pointerOptics;
out vec3 color;
out float light;
out float fuzz;

mat2 rotate(float a) {
  float c = cos(a), s = sin(a);
  return mat2(c, s, -s, c);
}

vec2 unit(vec2 v) { return v / max(length(v), .001); }

void main() {
  vec2 p = origin;
  float grain = chance.x, wind = chance.y, fall = chance.z, phase = chance.w;
  float mark = smoothstep(.39, .82, ink.g) * smoothstep(.24, .61, ink.b);
  float hue = .5 + .5 * sin(p.x * 6.2 + p.y * 4.8);
  float gather = smoothstep(grain * .25, .46 + grain * .19, time);
  float breath = sin(time * 2.3 + phase * 6.28) * .006;
  vec2 approach = rotate((wind - .5) * 2.2) * (p * 1.6 + vec2(wind - .5, fall - .6));
  p += (1.0 - gather) * (approach + vec2(-.14, .4)) + breath * vec2(.6, 1.0);

  float leave = .94 + .18 * hue + .14 * wind + .19 * mark;
  float release = clamp((time - leave) / (.77 + .24 * wind), 0.0, 1.0);
  float opening = smoothstep(0.0, .60, release);
  float flight = pow(release, 1.18);
  vec2 pivot = vec2(.05 + .14 * release, .02 + .13 * release);
  vec2 from = origin - pivot;
  float a = atan(from.y, from.x);
  float wobble = .57 * sin(a * 2.0 + 1.1) + .24 * sin(a * 3.0 - .4) + .24 * (phase - .5);
  vec2 drift = rotate(-flight * (1.09 + wobble * .54) - .06 * opening) * from;
  drift += unit(drift) * flight * (.52 + .96 * wind + .74 * phase);
  vec2 plume = vec2(.50 + .11 * sin(origin.y * 11.0), -.25 + .53 * sin(a + 1.0)) * flight;
  drift = pivot + drift * vec2(1.17, .82) + plume;
  p = mix(p, drift, opening);
  p += sin(vec2(p.y * 12.0, p.x * 7.8) + vec2(time * 5.0, -time * 4.2)) * flight * (.052 + grain * .045);

  float tears = smoothstep(1.24, 1.63, time) * (1.0 - smoothstep(1.85, 2.15, time));
  vec2 voidAt = vec2(.135, .05) + vec2(.27, .26) * smoothstep(1.3, 1.95, time);
  vec2 rel = p - voidAt;
  vec2 warp = rel * vec2(1.04, 1.41);
  float ay = atan(warp.y, warp.x);
  float border = tears * ${optics.warpScale.toFixed(2)} * (.36 + .09 * sin(ay * 2.0 + .65) + .06 * cos(ay * 3.0 + time * 2.1) + .039 * sin(ay * 5.0 - 1.7));
  float pocket = max(0.0, border - length(warp));
  p += rotate(.40 + .52 * sin(ay - .40)) * unit(warp) * pocket * (1.24 + .29 * wind);
  p += vec2(-warp.y, warp.x) * tears * .40 * exp(-dot(warp, warp) * 5.7);

  vec2 hand = p - touch.xy;
  float reach = touch.z * exp(-dot(hand, hand) * pointerOptics.y);
  float pressure = .29 + .71 * max(release, 1.0 - gather);
  float cut = touch.z * pointerOptics.x * pressure * ${optics.evacuationGain.toFixed(2)};
  float range = length(hand);
  float pressureNoise = .96 + wind * .58 + .14 * sin(atan(hand.y, hand.x) * 3.0 + phase);
  float escape = cut * (1.0 - smoothstep(cut, max(.001, cut * 2.16), range)) * pressureNoise;
  p += unit(hand) * escape + rotate(.84) * hand * reach * .26 * pressure;

  float forming = smoothstep(grain * .28, .46 + grain * .21, time);
  float thinning = 1.0 - smoothstep(.22 + grain * .09, .95 + fall * .05, release);
  float brightness = .72 + .28 * sin(fall * 17.0 + flight * 8.0 + grain * 10.0);
  float heat = smoothstep(.05, .31, release) * (1.0 - smoothstep(.81, 1.0, release));
  float chimney = .58 + .42 * sin(phase * 17.0 + time * 5.1);
  float sand = smoothstep(.21, .9, ink.r) * (1.0 - mark);
  float glint = smoothstep(-.12, .47, origin.x) * (1.0 - smoothstep(-.44, -.10, origin.y)) * sand;
  vec3 dunes = clamp(ink * vec3(1.11, 1.13, .94), 0.0, 1.0);
  vec3 hotRim = vec3(1.0, mix(.58, .87, clamp(ink.g * 1.3, 0.0, 1.0)), .007);
  vec3 core = mix(mix(dunes, hotRim, glint * .56), vec3(1.0, .986, .95), mark);
  vec3 ember = mix(vec3(.98, .095, .003), vec3(1.0, .62, .032), clamp(chimney * .74 + mark * .13, 0.0, 1.0));
  color = mix(core, ember, heat * (.82 - mark * .56));
  color = mix(color, vec3(1.0, .78, .19), pow(fall, 8.0) * heat * .64);
  light = forming * thinning * mix(.73 + .27 * brightness, .99, mark * (1.0 - .62 * release)) * (1.0 - smoothstep(2.08, 2.38, time));
  fuzz = heat + glint * (1.0 - release) * .42;
  vec2 ndc = p * size * 2.0 / view;
  gl_Position = vec4(ndc.x, -ndc.y, 0.0, 1.0);
  gl_PointSize = dpr * grainScale * ((1.02 + fall * .73 + .29 * mark + glint * .31) * (1.0 - release * .39) + heat * pow(chimney, 4.0) * .98);
}`;

const fragment = `#version 300 es
precision mediump float;

in vec3 color;
in float light;
in float fuzz;
out vec4 pixel;

void main() {
  float radius = length(gl_PointCoord * 2.0 - 1.0);
  float core = 1.0 - smoothstep(.27, 1.0, radius);
  float halo = (1.0 - smoothstep(.13, 1.0, radius)) * .24 * fuzz;
  float alpha = clamp((core + halo) * light, 0.0, 1.0);
  if (alpha < .014) discard;
  pixel = vec4(color * alpha, alpha);
}`;

function compile(gl, type, source) {
  const shader = gl.createShader(type);
  gl.shaderSource(shader, source);
  gl.compileShader(shader);
  if (gl.getShaderParameter(shader, gl.COMPILE_STATUS)) return shader;
  gl.deleteShader(shader);
  return null;
}

function connect(gl) {
  const vert = compile(gl, gl.VERTEX_SHADER, vertex);
  const frag = compile(gl, gl.FRAGMENT_SHADER, fragment);
  if (!vert || !frag) {
    gl.deleteShader(vert);
    gl.deleteShader(frag);
    return null;
  }
  const program = gl.createProgram();
  gl.attachShader(program, vert);
  gl.attachShader(program, frag);
  gl.linkProgram(program);
  gl.deleteShader(vert);
  gl.deleteShader(frag);
  if (gl.getProgramParameter(program, gl.LINK_STATUS)) return program;
  gl.deleteProgram(program);
  return null;
}

function cloud({ dimension, colors, image }, mobile) {
  const pixels = atob(image);
  const edge = mobile ? 292 : 380;
  const buffer = new Float32Array(edge * edge * 9);
  let seed = 47219;
  const chance = () => ((seed = (Math.imul(seed, 1664525) + 1013904223) >>> 0) / 4294967296);
  let length = 0;
  for (let row = 0; row < edge; row++) {
    for (let column = 0; column < edge; column++) {
      const u = (column + .06 + chance() * .88) / edge;
      const v = (row + .06 + chance() * .88) / edge;
      const radius = Math.hypot(Math.max(Math.abs(u - .5) - .285, 0), Math.max(Math.abs(v - .5) - .285, 0));
      if (radius > .215 - chance() * .012) continue;
      const i = pixels.charCodeAt(Math.floor(v * dimension) * dimension + Math.floor(u * dimension)) * 3;
      buffer.set([u - .5, v - .5, colors[i] / 255, colors[i + 1] / 255, colors[i + 2] / 255, chance(), chance(), chance(), chance()], length);
      length += 9;
    }
  }
  return buffer.subarray(0, length);
}

export function waitlistDust(canvas, start) {
  const motion = matchMedia('(prefers-reduced-motion: reduce)');
  if (!canvas || motion.matches) return { stop() {}, ready: Promise.resolve(false) };
  let gl;

  let buffer;
  let program;
  let raster;
  let frame = 0;
  let stopped = false;
  let size = 145;
  let rect;
  let cursor;
  let pointerX = 0;
  let pointerY = 0;
  let pointerWeight = 0;
  let last = start;
  let width = 0;
  let height = 0;
  let dpr = 1;

  const move = event => {
    if (!rect || event.pointerType === 'touch') return;
    cursor = [(event.clientX - rect.left - rect.width / 2) / size, (event.clientY - rect.top - rect.height / 2) / size];
  };
  const leave = () => { cursor = null; };
  const motionChange = () => { if (motion.matches) stop(); };
  const stop = () => {
    if (stopped) return;
    stopped = true;
    cancelAnimationFrame(frame);
    window.removeEventListener('pointermove', move);
    window.removeEventListener('blur', leave);
    document.removeEventListener('pointerleave', leave);
    motion.removeEventListener('change', motionChange);
    canvas.removeEventListener('webglcontextlost', stop);
    delete canvas.dataset.drawing;
    delete canvas.dataset.renderer;
    canvas.style.removeProperty('width');
    canvas.style.removeProperty('height');
    raster?.clear();
    if (gl) gl.clear(gl.COLOR_BUFFER_BIT);
    if (buffer) gl.deleteBuffer(buffer);
    if (program) gl.deleteProgram(program);
  };
  const failed = () => { stop(); return false; };

  const ready = particleInk.then(ink => {
    if (stopped || !ink) return failed();
    const mobile = innerWidth < 620;
    width = Math.min(innerWidth, 1920);
    height = Math.min(innerHeight, 1000);
    const formerSize = (mobile ? Math.max(104, Math.min(132, width * .30)) : Math.max(132, Math.min(158, width * .18))) * Math.min(1, height / 475);
    size = Math.min(formerSize * splashScale, width * .86, height * .80);
    const ratio = size / formerSize;
    const grainScale = Math.sqrt(ratio);
    const cursorOptics = {
      ...optics,
      pointerRadius: formerSize * .15 * pointerScale / size,
      pointerFalloff: optics.pointerFalloff * (ratio / pointerScale) ** 2
    };
    dpr = Math.min(devicePixelRatio || 1, 1.75, Math.sqrt(3600000 / (width * height)));

    const fit = () => {
      canvas.style.width = `${width}px`;
      canvas.style.height = `${height}px`;
      canvas.width = Math.round(width * dpr);
      canvas.height = Math.round(height * dpr);
    };
    fit();
    try { gl = canvas.getContext('webgl2', method); } catch {}
    if (gl && !gl.isContextLost() && performance.now() - start < 1400) program = connect(gl);

    let paint;
    if (program) {
      const vertices = cloud(ink, mobile);
      gl.viewport(0, 0, canvas.width, canvas.height);
      gl.clearColor(0, 0, 0, 0);
      gl.enable(gl.BLEND);
      gl.blendFunc(gl.ONE, gl.ONE_MINUS_SRC_ALPHA);
      gl.useProgram(program);
      buffer = gl.createBuffer();
      gl.bindBuffer(gl.ARRAY_BUFFER, buffer);
      gl.bufferData(gl.ARRAY_BUFFER, vertices, gl.STATIC_DRAW);
      for (const [name, count, offset] of [['origin', 2, 0], ['ink', 3, 8], ['chance', 4, 20]]) {
        const location = gl.getAttribLocation(program, name);
        gl.enableVertexAttribArray(location);
        gl.vertexAttribPointer(location, count, gl.FLOAT, false, 36, offset);
      }
      const elapsedUniform = gl.getUniformLocation(program, 'time');
      const touchUniform = gl.getUniformLocation(program, 'touch');
      gl.uniform2f(gl.getUniformLocation(program, 'view'), width, height);
      gl.uniform1f(gl.getUniformLocation(program, 'size'), size);
      gl.uniform1f(gl.getUniformLocation(program, 'dpr'), dpr);
      gl.uniform1f(gl.getUniformLocation(program, 'grainScale'), grainScale);
      gl.uniform2f(gl.getUniformLocation(program, 'pointerOptics'), cursorOptics.pointerRadius, cursorOptics.pointerFalloff);
      paint = (time, x, y, weight) => {
        gl.clear(gl.COLOR_BUFFER_BIT);
        gl.uniform3f(touchUniform, x, y, weight);
        gl.uniform1f(elapsedUniform, time);
        gl.drawArrays(gl.POINTS, 0, vertices.length / 9);
      };
    }
    if (!program || performance.now() - start >= 1750) {
      if (gl) {
        if (buffer) gl.deleteBuffer(buffer);
        if (program) gl.deleteProgram(program);
        const spare = canvas.cloneNode(false);
        canvas.replaceWith(spare);
        canvas = spare;
        gl = buffer = program = null;
        fit();
      }
      dpr = Math.min(dpr, mobile ? 1.45 : 1.30);
      fit();
      raster = rasterParticleBrush(canvas, ink, width, height, size, dpr, mobile, cursorOptics, grainScale);
      if (!raster) return failed();
      paint = raster.paint;
    }

    canvas.dataset.renderer = raster ? 'raster' : 'gpu';
    canvas.dataset.drawing = '';
    rect = canvas.getBoundingClientRect();
    window.addEventListener('pointermove', move, { passive: true });
    window.addEventListener('blur', leave);
    document.addEventListener('pointerleave', leave);
    canvas.addEventListener('webglcontextlost', stop, { once: true });
    motion.addEventListener('change', motionChange);

    const originTime = performance.now();
    last = originTime;
    const draw = now => {
      const elapsed = now - originTime;
      if (stopped || elapsed >= lifetime) { stop(); return; }
      const weight = 1 - Math.exp(-Math.max(0, now - last) / 86);
      last = now;
      pointerWeight += ((cursor ? 1 : 0) - pointerWeight) * weight;
      if (cursor) {
        pointerX += (cursor[0] - pointerX) * weight;
        pointerY += (cursor[1] - pointerY) * weight;
      }
      paint(elapsed / 1000, pointerX, pointerY, pointerWeight);
      frame = requestAnimationFrame(draw);
    };
    frame = requestAnimationFrame(draw);
    return true;
  }).catch(failed);

  return { stop, ready };
}
