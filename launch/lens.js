// The camera and darkroom. Every frame is the average of many passes; each pass moves the lens, the
// lights and the clock a little, which gives real depth of field, soft shadows and motion blur.
import * as THREE from 'three';
import { FullScreenQuad } from 'three/addons/postprocessing/Pass.js';

export function samples(n) {
  let seed = 7; const next = () => (seed = (seed * 16807) % 2147483647) / 2147483647;
  const order = () => { const a = [...Array(n).keys()]; for (let i = n - 1; i > 0; i--) { const j = Math.floor(next() * (i + 1)); [a[i], a[j]] = [a[j], a[i]]; } return a; };
  const pair = () => { const o = order(); return o.map(k => [(0.5 + k * 0.7548776662) % 1, (0.5 + k * 0.5698402910) % 1]); };
  const line = () => order().map(k => (k + 0.5) / n);
  const aa = pair(), lens = pair(), key = pair(), sky = pair(), blur = pair(), time = line(), fades = Array.from({ length: 6 }, line);
  return Array.from({ length: n }, (_, i) => ({ aa: aa[i], lens: lens[i], key: key[i], sky: sky[i], blur: blur[i], time: time[i], fades: fades.map(f => f[i]) }));
}
export const disc = ([u, v]) => { const r = Math.sqrt(u), a = v * Math.PI * 2; return [r * Math.cos(a), r * Math.sin(a)]; };

const pass = (uniforms, fragmentShader, extra = {}) => new FullScreenQuad(new THREE.ShaderMaterial({ uniforms, fragmentShader, vertexShader: 'varying vec2 v;void main(){v=uv;gl_Position=vec4(position.xy,0.,1.);}', depthTest: false, depthWrite: false, ...extra }));

export class Darkroom {
  constructor(renderer, w, h) {
    this.renderer = renderer; this.w = w; this.h = h;
    renderer.getContext().getExtension('EXT_float_blend');
    const target = (w, h, type, depth) => new THREE.WebGLRenderTarget(Math.round(w), Math.round(h), { type, depthBuffer: depth, minFilter: THREE.LinearFilter, magFilter: THREE.LinearFilter });
    this.shot = target(w, h, THREE.HalfFloatType, true); this.sum = target(w, h, THREE.FloatType, false);
    this.glow = [4, 8, 16, 32].map(k => [target(w / k, h / k, THREE.HalfFloatType, false), target(w / k, h / k, THREE.HalfFloatType, false)]);
    // One stray bright pixel in one pass must not leave a speck, so very bright values are capped.
    this.add = pass({ map: { value: null }, weight: { value: 1 } }, 'varying vec2 v;uniform sampler2D map;uniform float weight;void main(){vec3 c=texture2D(map,v).rgb;gl_FragColor=vec4(min(max(c,vec3(0.)),vec3(9.))*weight,1.);}', { blending: THREE.CustomBlending, blendSrc: THREE.OneFactor, blendDst: THREE.OneFactor });
    this.blur = pass({ map: { value: null }, step: { value: new THREE.Vector2() } }, 'varying vec2 v;uniform sampler2D map;uniform vec2 step;void main(){vec3 c=vec3(0.);float t=0.;for(int i=-7;i<=7;i++){float w=exp(-float(i*i)/18.);c+=texture2D(map,v+step*float(i)).rgb*w;t+=w;}gl_FragColor=vec4(c/t,1.);}');
    this.develop = pass({ map: { value: null }, g0: { value: null }, g1: { value: null }, g2: { value: null }, g3: { value: null }, exposure: { value: 1 }, fade: { value: 1 }, seed: { value: 0 }, bloom: { value: 1 } }, `
      varying vec2 v; uniform sampler2D map,g0,g1,g2,g3; uniform float exposure,fade,seed,bloom;
      float hash(vec2 p){vec3 q=fract(vec3(p.xyx)*.1031);q+=dot(q,q.yzx+33.33);return fract((q.x+q.y)*q.z);}
      vec3 film(vec3 x){return clamp((x*(2.51*x+.03))/(x*(2.43*x+.59)+.14),0.,1.);}
      void main(){
        vec3 c=texture2D(map,v).rgb;
        vec3 b=texture2D(g0,v).rgb*.34+texture2D(g1,v).rgb*.28+texture2D(g2,v).rgb*.22+texture2D(g3,v).rgb*.16;
        c=mix(c,b,.075*bloom);
        vec2 p=(v-.5)*vec2(1.,.62); c*=1.-dot(p,p)*.9;
        c=film(c*exposure*.8)*fade;
        c=mix(c*12.92,1.055*pow(max(c,vec3(1e-5)),vec3(1./2.4))-.055,step(.0031308,c));
        c=max(c,vec3(.0314,.0353,.0392)*(1.-c)); // never darker than the page colour, #08090a
        float n=hash(gl_FragCoord.xy+seed*61.7)+hash(gl_FragCoord.yx*1.3+seed*17.3)-1.;
        gl_FragColor=vec4(c+n*(.011-.005*c.g),1.);
      }`);
  }
  start() { const r = this.renderer; r.setRenderTarget(this.sum); r.setClearColor(0, 1); r.clear(); }
  expose(scene, camera, n) {
    const r = this.renderer; r.setRenderTarget(this.shot); r.setClearColor(0, 1); r.clear(); r.render(scene, camera);
    r.setRenderTarget(this.sum); r.autoClear = false;
    this.add.material.uniforms.map.value = this.shot.texture; this.add.material.uniforms.weight.value = 1 / n; this.add.render(r); r.autoClear = true;
  }
  finish({ exposure = 1, fade = 1, bloom = 1, seed = 0 }) {
    const r = this.renderer, u = this.blur.material.uniforms; let from = this.sum.texture;
    for (const [a, b] of this.glow) {
      u.map.value = from; u.step.value.set(1 / a.width, 0); r.setRenderTarget(b); this.blur.render(r);
      u.map.value = b.texture; u.step.value.set(0, 1 / a.height); r.setRenderTarget(a); this.blur.render(r); from = a.texture;
    }
    const d = this.develop.material.uniforms; d.map.value = this.sum.texture; this.glow.forEach((g, i) => { d[`g${i}`].value = g[0].texture; });
    Object.assign(d.exposure, { value: exposure }); d.fade.value = fade; d.bloom.value = bloom; d.seed.value = seed;
    r.setRenderTarget(null); this.develop.render(r);
  }
}

/** A studio: black room, one large overhead softbox, two strips and a faint fill. */
export function studio(renderer) {
  const room = new THREE.Scene(), soft = surface(256, 256, (c, w) => { const d = c.createImageData(w, w); for (let y = 0; y < w; y++) for (let x = 0; x < w; x++) { const e = t => { t = Math.min(t, 1 - t) / 0.2; t = Math.min(t, 1); return t * t * (3 - 2 * t); }, i = (y * w + x) * 4, k = 255 * e(x / w) * e(y / w); d.data[i] = d.data[i + 1] = d.data[i + 2] = k; d.data[i + 3] = 255; } c.putImageData(d, 0, 0); });
  const map = new THREE.CanvasTexture(soft);
  const panel = (w, h, at, power, color = '#ffffff') => { const m = new THREE.Mesh(new THREE.PlaneGeometry(w, h), new THREE.MeshBasicMaterial({ map, color: new THREE.Color(color).multiplyScalar(power), side: THREE.DoubleSide, blending: THREE.AdditiveBlending, depthWrite: false })); m.position.set(...at); m.lookAt(0, 0, 0); room.add(m); };
  room.add(new THREE.Mesh(new THREE.SphereGeometry(30, 32, 16), new THREE.MeshBasicMaterial({ color: new THREE.Color(0.011, 0.012, 0.015), side: THREE.BackSide })));
  panel(9, 5, [0, 9, -6], 6, '#f8f9ff');
  panel(2.2, 13, [-11, 3.5, -3], 8, '#f0f3ff'); panel(1.6, 12, [11, 4, -5], 7, '#fffaf4');
  panel(16, 2.6, [0, -2.6, 12], 1.1, '#eef1ff'); panel(3, 3, [-12, -2, 5], 2.2, '#eef1ff'); panel(3, 3, [12, -2, 5], 2.2, '#ffffff'); panel(16, 3, [0, 1.7, -13], 2.1, '#e6eaff');
  const p = new THREE.PMREMGenerator(renderer), t = p.fromScene(room, 0.012, 0.1, 100).texture; p.dispose(); return t;
}
