const fragments = `
  if (uCtaPhase >= 0.0) {
    vec2 size = uCtaRect.zw * vec2(1.0,uScreenRatio);
    vec2 p = (vCtaUv-uCtaRect.xy)*vec2(1.0,uScreenRatio)-size*0.5;
    float radius = size.y*0.48;
    vec2 q = abs(p)-(size*0.5-vec2(radius));
    float edge = (length(max(q,0.0))+min(max(q.x,q.y),0.0)-radius)/size.y;
    float position = p.x/size.x + 0.5 + 0.22*p.y/size.y;
    float center = mix(-0.23,1.23,uCtaPhase);
    float sweep = 1.0-smoothstep(0.02,0.22,abs(position-center));
    float timing = smoothstep(0.0,0.17,uCtaPhase)*(1.0-smoothstep(0.79,1.0,uCtaPhase));
    float rim = 1.0-smoothstep(0.015,0.105,abs(edge));
    float halo = (1.0-smoothstep(0.025,0.21,abs(edge)))*step(0.0,edge);
    outgoingLight += vec3(0.81,0.73,0.59)*sweep*timing*(0.23*rim+0.14*halo);
  }
`;

export function installDisplayCue(THREE, material) {
  const rect = {value:new THREE.Vector4()};
  const phase = {value:-1};
  material.onBeforeCompile = shader => {
    shader.uniforms.uCtaRect = rect;
    shader.uniforms.uCtaPhase = phase;
    shader.uniforms.uScreenRatio = {value:2.17};
    shader.vertexShader = 'varying vec2 vCtaUv;\n' + shader.vertexShader.replace(
      '#include <uv_vertex>', '#include <uv_vertex>\n vCtaUv = uv;');
    shader.fragmentShader = 'varying vec2 vCtaUv;\n uniform vec4 uCtaRect;\n uniform float uCtaPhase;\n uniform float uScreenRatio;\n' +
      shader.fragmentShader.replace('#include <opaque_fragment>', fragments+'\n#include <opaque_fragment>');
  };
  return {
    place(bounds) { rect.value.fromArray(bounds); },
    paint(at) { phase.value = at; }
  };
}
