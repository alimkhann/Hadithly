const ease = (from, to, value) => {
  const x = Math.min(1, Math.max(0, (value - from) / (to - from)));
  return x * x * (3 - 2 * x);
};

export function rasterParticleBrush(canvas, ink, width, height, size, dpr, small, { warpScale, pointerFalloff, pointerRadius, evacuationGain }, grainScale) {
  const drawing = canvas.getContext('2d');
  if (!drawing) return null;
  const source = atob(ink.image);
  let n = 4801;
  const random = () => ((n = (Math.imul(n, 1664525) + 1013904223) >>> 0) / 4294967296);
  const limit = small ? 198 : 232;
  const buckets = [];
  const count = ink.colors.length / 3;
  for (let c = 0; c < count; c++) {
    const [r, g, b] = ink.colors.slice(c * 3, c * 3 + 3);
    const mark = g > 140 && b > 92;
    const color = [Math.min(255, Math.round(r * 1.11)), Math.min(255, Math.round(g * 1.13)), Math.round(b * .94)];
    buckets.push({
      base: mark ? '#fffaf2' : `rgb(${color.join(' ')})`,
      mark,
      sand: ease(.21, .90, r / 255) * (mark ? 0 : 1),
      points: []
    });
    const rim = [255, Math.round(148 + 74 * Math.min(1, g * 1.3 / 255)), 2];
    buckets.push({ base: `rgb(${rim.join(' ')})`, mark: false, points: [] });
  }
  for (let row = 0; row < limit; row++) for (let col = 0; col < limit; col++) {
    const x = (col + .04 + random() * .92) / limit - .5;
    const y = (row + .04 + random() * .92) / limit - .5;
    if (Math.hypot(Math.max(Math.abs(x) - .285, 0), Math.max(Math.abs(y) - .285, 0)) > .211) continue;
    const i = Math.floor((y + .5) * ink.dimension) * ink.dimension + Math.floor((x + .5) * ink.dimension);
    const index = source.charCodeAt(i) * 2;
    const pigment = buckets[index];
    const heat = ease(-.12, .47, x) * (1 - ease(-.44, -.10, y)) * pigment.sand;
    const bucket = buckets[index + Number(random() < heat * .56)];
    const seed = random();
    const drift = random(), spice = random(), angle = Math.atan2(y, x);
    const leave = .94 + .18 * (.5 + .5 * Math.sin(x * 6.2 + y * 4.8)) + .14 * seed + .19 * Number(bucket.mark);
    bucket.points.push({ x, y, seed, drift, spice, leave, angle, wobble: .57 * Math.sin(angle * 2 + 1.1) + .24 * Math.sin(angle * 3 - .4) });
  }
  drawing.setTransform(dpr, 0, 0, dpr, width * dpr / 2, height * dpr / 2);
  const fire = ['#ff2d02', '#ff6d0a', '#ffb325'].map(ink => ({ ink, points: new Float32Array(limit * limit * 4), used: 0 }));
  const clear = () => drawing.clearRect(-width / 2, -height / 2, width, height);
  return {
    clear,
    paint(time, handX, handY, handWeight) {
      clear();
      const hole = ease(1.24, 1.63, time) * (1 - ease(1.85, 2.15, time));
      const flow = ease(1.30, 1.95, time);
      const fade = 1 - ease(2.08, 2.38, time);
      for (const layer of fire) layer.used = 0;
      for (const { base, mark, points } of buckets) {
        drawing.fillStyle = base;
        for (const p of points) {
          const gather = ease(p.seed * .25, .46 + p.seed * .19, time);
          const release = Math.min(1, Math.max(0, (time - p.leave) / (.77 + p.seed * .24)));
          const alpha = gather * (1 - ease(.22 + p.drift * .09, .95 + p.spice * .05, release)) * fade;
          if (alpha < .024) continue;
          let x = p.x + (1 - gather) * (p.x * 1.25 - .61 + p.seed);
          let y = p.y + (1 - gather) * (p.y * 1.25 + p.spice - .2);
          if (release > 0) {
            const grow = release ** 1.18;
            const opening = ease(0, .60, release);
            const dx = p.x - .05 - .14 * release, dy = p.y - .02 - .13 * release;
            const angle = Math.atan2(dy, dx) - grow * (1.09 + p.wobble * .54);
            const length = Math.sqrt(dx * dx + dy * dy) + grow * (.52 + .96 * p.seed + .74 * p.spice);
            x += (.05 + .14 * release + Math.cos(angle) * length * 1.17 + grow * .5 - x) * opening;
            y += (.02 + .13 * release + Math.sin(angle) * length * .82 + grow * (-.25 + .53 * Math.sin(p.angle + 1)) - y) * opening;
            x += Math.sin(y * 12 + time * 5) * grow * .052;
            y += Math.sin(x * 7.8 - time * 4.2) * grow * .065;
          }
          if (hole > .001) {
            const dx = (x - .135 - flow * .27) * 1.04, dy = (y - .05 - flow * .26) * 1.41;
            const theta = Math.atan2(dy, dx);
            const len = Math.sqrt(dx * dx + dy * dy);
            const edge = hole * warpScale * (.36 + .09 * Math.sin(theta * 2 + .65) + .06 * Math.cos(theta * 3 + time * 2.1) + .04 * Math.sin(theta * 5 - 1.7));
            const push = Math.max(0, edge - len) * (1.24 + p.seed * .29);
            x += Math.cos(theta + .4) * push;
            y += Math.sin(theta + .4) * push;
          }
          if (handWeight > .02) {
            const dx = x - handX, dy = y - handY;
            const len = dx * dx + dy * dy;
            if (len < 2.8 / pointerFalloff) {
              const range = Math.sqrt(len);
              const pressure = .29 + .71 * Math.max(release, 1 - gather);
              const cut = handWeight * pointerRadius * pressure * evacuationGain;
              const reach = handWeight * Math.exp(-len * pointerFalloff);
              const noise = .96 + p.seed * .58 + .14 * Math.sin(Math.atan2(dy, dx) * 3 + p.spice);
              const escape = cut * (1 - ease(cut, Math.max(.001, cut * 2.16), range)) * noise / Math.max(range, .003);
              x += dx * escape - dy * reach * .26 * pressure;
              y += dy * escape + dx * reach * .26 * pressure;
            }
          }
          const opacity = alpha * (mark ? .94 + p.seed * .06 : .63 + p.seed * .37);
          const radius = (.33 + p.spice * .48 + (mark ? .14 : 0)) * grainScale * (1 - release * .39);
          const left = x * size - radius, top = y * size - radius, width = radius * 2;
          if (release > .14 && p.spice > (mark ? .86 : .47)) {
            const layer = fire[p.drift > .84 ? 2 : p.drift > .45 ? 1 : 0];
            const at = layer.used;
            layer.points[at] = left;
            layer.points[at + 1] = top;
            layer.points[at + 2] = width;
            layer.points[at + 3] = opacity;
            layer.used += 4;
          } else {
            drawing.globalAlpha = opacity;
            drawing.fillRect(left, top, width, width);
          }
        }
      }
      for (const { ink, points, used } of fire) {
        drawing.fillStyle = ink;
        for (let i = 0; i < used; i += 4) {
          drawing.globalAlpha = points[i + 3];
          drawing.fillRect(points[i], points[i + 1], points[i + 2], points[i + 2]);
        }
      }
    }
  };
}
