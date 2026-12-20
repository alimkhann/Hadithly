import * as THREE from './assets/three/three.module.min.js';
import { cliffs, sand } from './wadi-terrain.js';

const vertex = `
  attribute float rockShade;
  varying vec3 surface;
  varying vec3 slope;
  varying vec4 projected;
  varying float shade;
  varying float range;

  void main() {
    surface = position;
    slope = normal;
    shade = rockShade;
    vec4 view = modelViewMatrix * vec4(position, 1.);
    range = -view.z;
    projected = projectionMatrix * view;
    gl_Position = projected;
  }
`;

const fragment = `
  uniform float viewportAspect;
  uniform float revealAge;
  varying vec3 surface;
  varying vec3 slope;
  varying vec4 projected;
  varying float shade;
  varying float range;

  void main() {
    vec2 ratio = vec2(max(1., viewportAspect), max(1., 1. / viewportAspect));
    vec2 p = (projected.xy / projected.w) * ratio;
    float distance = length(p) / length(ratio);
    float angle = atan(p.y, p.x);
    distance += sin(angle * 7. + distance * 9.) * .012
             + sin(angle * 13. - distance * 7.) * .008;
    float progress = clamp(revealAge / 1.95, 0., 1.);
    float front = -.065 + (1. - pow(1. - progress, 1.16)) * 1.17;
    float revealed = 1. - smoothstep(-.036, .025, distance - front);
    if (revealed <= .001) discard;

    float x = surface.x, z = surface.z;
    float ripple = z * 4.7 + x * 1.6 + 1.1*sin(x*.74-z*.34) + .26*sin(z*1.5+x*.4);
    float antialias = abs(fwidth(ripple));
    float grain = 1. - smoothstep(.52, 2.55, antialias);
    float bank = sin(x*.26+z*.17+.64*sin(x*.52));
    float rib = smoothstep(.28, .94, cos(ripple)) * grain;
    float trough = smoothstep(.56, 1., -cos(ripple + .22)) * grain;
    float direct = clamp(dot(normalize(slope), vec3(-.518,.359,.777)), 0., 1.);
    float flank = smoothstep(.23,.73,direct);
    float trailCenter = .48*sin(z*.16) + .20*sin(z*.31);
    float trailWidth = 1.35 + .34*sin(z*.10 + .7);
    float trail = 1. - smoothstep(trailWidth*.70,trailWidth*1.64,abs(x-trailCenter));
    float warmth = (.47 + .53*flank) * (1. - shade*.72);
    vec3 stone = mix(vec3(.011,.006,.011), vec3(.035,.014,.008), warmth);
    stone *= .77 + bank*.14 + flank*.25;
    stone *= 1. - trough*.26;
    stone += vec3(.016,.006,.0018) * rib * warmth * (.66 + .34*bank);
    stone *= 1. - trail*.53;

    float nearFade = smoothstep(.6, 2.2, range);
    float farFade = 1. - smoothstep(30., 107., range);
    float lateral = 1. - smoothstep(48., 67., abs(x));
    float alpha = .86 * nearFade * farFade * lateral * revealed;
    gl_FragColor = vec4(stone, alpha);
    #include <colorspace_fragment>
  }
`;

function projectShadows(x, z) {
  let glow = 1;
  for (const [cx, cz, rx, rz, h] of cliffs) {
    const reach = Math.min(11, h * .9);
    const dx = x - cx - reach * .52;
    const dz = z - cz + reach * .78;
    if (Math.abs(dx) > rx + reach || Math.abs(dz) > rz + reach) continue;
    const along = (dx * .555 - dz * .832) / (rz * .83 + reach * .72);
    const across = (dx * .832 + dz * .555) / (rx * .72);
    const length = across*across + along*along;
    const shadow = Math.exp(-length * 1.75);
    glow *= 1 - shadow * .80;
  }
  return 1 - glow;
}

export function addSand(scene, { revealAge, viewportAspect }, { compact = false } = {}) {
  const geometry = new THREE.PlaneGeometry(134, 138, compact ? 74 : 116, compact ? 82 : 128);
  geometry.rotateX(-Math.PI / 2);
  geometry.translate(0, 0, -57);
  const samples = geometry.attributes.position;
  const shadows = new Float32Array(samples.count);

  for (let i = 0; i < samples.count; i++) {
    const x = samples.getX(i), z = samples.getZ(i);
    samples.setY(i, sand(x, z) - .047);
    shadows[i] = projectShadows(x, z);
  }

  geometry.setAttribute('rockShade', new THREE.BufferAttribute(shadows, 1));
  geometry.computeVertexNormals();
  const material = new THREE.ShaderMaterial({
    uniforms: { revealAge, viewportAspect },
    vertexShader: vertex,
    fragmentShader: fragment,
    transparent: true,
    depthWrite: false,
    depthTest: false,
    toneMapped: false,
  });
  const floor = new THREE.Mesh(geometry, material);
  floor.renderOrder = -10;
  scene.add(floor);
  return () => {
    scene.remove(floor);
    geometry.dispose();
    material.dispose();
  };
}
