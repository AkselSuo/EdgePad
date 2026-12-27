// The launch film as a function of time. 120 beats a minute: a beat is 0.5 s, a bar is 2 s.
import * as THREE from 'three';
import { RectAreaLightUniformsLib } from 'three/addons/lights/RectAreaLightUniformsLib.js';
import { Reflector } from 'three/addons/objects/Reflector.js';
import { Darkroom, samples, disc, studio } from './lens.js';
import { buildLaptop, backlight, onLid, onScreen, PAD_Z, W, D } from './laptop.js';
import { buildFigures, drawZones, drawMark, PX } from './figures.js';

const query = new URLSearchParams(location.search), WIDTH = +(query.get('w') || 1920), HEIGHT = Math.round(WIDTH * 9 / 16), PASSES = +(query.get('n') || 48);
const clamp = (v, a = 0, b = 1) => Math.min(Math.max(v, a), b), mix = (a, b, t) => a + (b - a) * t;
const smooth = v => { v = clamp(v); return v * v * v * (v * (v * 6 - 15) + 10); };
const ramp = (t, a, b) => smooth((t - a) / (b - a));
const out = (t, a, b) => 1 - Math.pow(1 - clamp((t - a) / (b - a)), 4); // quick start, long settle
const spring = (t, a, k = 1) => { const x = Math.max(t - a, 0) * k; return x <= 0 ? 0 : 1 - Math.exp(-7 * x) * Math.cos(9 * x); };
const span = (t, a, b, f = 0.3) => Math.min(ramp(t, a, a + f), 1 - ramp(t, b - f, b));

// ---- The set -----------------------------------------------------------------------------------
const renderer = new THREE.WebGLRenderer({ antialias: false, powerPreference: 'high-performance', preserveDrawingBuffer: true });
renderer.setPixelRatio(1); renderer.setSize(WIDTH, HEIGHT, false); renderer.shadowMap.enabled = true; renderer.shadowMap.type = THREE.PCFShadowMap; RectAreaLightUniformsLib.init();
const scene = new THREE.Scene(), camera = new THREE.PerspectiveCamera(); scene.environment = studio(renderer);
await Promise.all(['500 60px Inter', '600 60px Inter', '400 20px Inter', '400 20px "JetBrains Mono"', '500 31px "JetBrains Mono"', '400 15px Lato', '700 15px Lato', '900 15px Lato'].map(f => document.fonts.load(f)));
if (!['400', '700', '900'].every(w => document.fonts.check(`${w} 15px Lato`))) throw new Error('Slack\u2019s typeface did not load');
await loadAssets(); const laptop = buildLaptop(), figures = buildFigures(); scene.add(laptop.root, figures.touch); laptop.lid.add(figures.card, figures.arrow);
scene.add(figures.zoneSheet); // not part of the laptop, which leaves it behind at the end

const pool = new THREE.CanvasTexture(surface(512, 512, (c, w) => { const g = c.createRadialGradient(w / 2, w / 2, 0, w / 2, w / 2, w / 2); for (let i = 0; i <= 16; i++) { const k = i / 16, a = Math.round(255 * Math.pow(1 - smooth(k), 2.4)); g.addColorStop(k, `rgb(${a},${a},${a})`); } c.fillStyle = g; c.fillRect(0, 0, w, w); }));
const floor = new THREE.Mesh(new THREE.PlaneGeometry(13, 13), new THREE.MeshStandardMaterial({ color: '#08090b', roughness: 0.8, envMapIntensity: 0.18, transparent: true, alphaMap: pool })); floor.rotation.x = -Math.PI / 2; floor.position.y = -0.17; floor.receiveShadow = true; scene.add(floor);
const mirror = new Reflector(new THREE.PlaneGeometry(14, 14), { textureWidth: WIDTH, textureHeight: HEIGHT, clipBias: 0.001, multisample: 0, shader: {
  name: 'floor', uniforms: { color: { value: null }, tDiffuse: { value: null }, textureMatrix: { value: null }, shift: { value: new THREE.Vector2() }, power: { value: 0.3 } },
  vertexShader: 'uniform mat4 textureMatrix;varying vec4 p;varying vec3 w;void main(){p=textureMatrix*vec4(position,1.);w=(modelMatrix*vec4(position,1.)).xyz;gl_Position=projectionMatrix*modelViewMatrix*vec4(position,1.);}',
  fragmentShader: 'uniform sampler2D tDiffuse;uniform vec2 shift;uniform float power;varying vec4 p;varying vec3 w;void main(){vec3 c=texture2D(tDiffuse,p.xy/p.w+shift).rgb;vec3 e=normalize(cameraPosition-w);float f=.12+.88*pow(1.-clamp(e.y,0.,1.),3.);float d=smoothstep(6.5,1.,length(w.xz));gl_FragColor=vec4(min(c,vec3(4.))*f*d*power,1.);}' } });
mirror.material.transparent = true; mirror.material.blending = THREE.AdditiveBlending; mirror.material.depthWrite = false; mirror.rotation.x = -Math.PI / 2; mirror.position.y = -0.169; scene.add(mirror);

const shadowed = (light, size, r) => { light.castShadow = true; light.shadow.mapSize.set(size, size); Object.assign(light.shadow.camera, { left: -r, right: r, top: r, bottom: -r, near: 1, far: 24 }); light.shadow.bias = -0.0004; light.shadow.normalBias = 0.004; scene.add(light, light.target); return light; };
const key = shadowed(new THREE.DirectionalLight('#fff4e8', 1), 2048, 3.2), sky = shadowed(new THREE.DirectionalLight('#c8d2ff', 1), 1024, 3.2);

// ---- The shots ---------------------------------------------------------------------------------
/** Moves between two camera set-ups. A tiny field of view from far away is an isometric view. */
function camAt(a, b, k) {
  const r = {}; for (const n of ['az', 'el', 'sx', 'sy', 'lens']) r[n] = mix(a[n] ?? 0, b[n] ?? a[n] ?? 0, k);
  for (const n of ['h', 'fov']) r[n] = Math.exp(mix(Math.log(a[n]), Math.log(b[n] ?? a[n]), k));
  r.at = a.at.map((v, i) => mix(v, (b.at ?? a.at)[i], k)); const f = a.focus ?? a.at, g = b.focus ?? b.at ?? f; r.focus = f.map((v, i) => mix(v, g[i], k)); return r;
}
/** One unbroken camera move through several set-ups: [seconds, set-up, how long before and after it the turn is spread]. The camera never
 *  stops at a set-up; its speed changes gradually from one leg to the next. `drift` is the change per second it already has when the move begins. */
function glide(stops, drift, t) {
  const flat = c => [...c.at, ...c.focus, c.az, c.el, c.lens, Math.log(c.h)], soft = (x, w) => { if (x <= -w) return 0; if (x >= w) return x; const v = (x + w) / (2 * w); return 2 * w * v ** 4 * (v * v - 3 * v + 2.5); };
  const all = stops.map(([at, c, w]) => ({ at, w, c: flat(c) })), first = all[0].c.map((v, i) => v - drift[i] * all[0].at), legs = all.map((a, n) => n < all.length - 1 ? a.c.map((v, i) => (all[n + 1].c[i] - v) / (all[n + 1].at - a.at)) : a.c.map(() => 0));
  // Every stop bends the path: the speed after it minus the speed before it, spread over its time
  const r = first.map((v, i) => all.reduce((sum, a, n) => sum + (legs[n][i] - (n ? legs[n - 1][i] : drift[i])) * soft(t - a.at, a.w), all[0].c[i] - drift[i] * all[0].at + drift[i] * t));
  return { at: r.slice(0, 3), focus: r.slice(3, 6), az: r[6], el: r[7], lens: r[8], h: Math.exp(r[9]), fov: stops[0][1].fov, sx: 0, sy: 0 };
}
const base = () => ({ lid: 0, light: 0, laptop: 1, floor: 1, key: 0.6, sky: 0.25, env: 1.35, turn: 0, exposure: 1, fade: 1, zones: { lines: 0, icons: 0, glow: {} }, keys: 1, screen: { dim: 0, muted: false, micoff: false } });

const SHOTS = [
  { at: 0, play(s, t) { // One shot: light travels along the closed laptop, it opens, and the camera lifts over the front edge and settles on the trackpad
    const slide = camAt({ at: [-0.9, -0.04, D / 2 - 0.05], az: -36, el: 7, h: 0.95, fov: 22, lens: 0.03, sx: 0, sy: -0.42 }, { at: [-0.45, -0.04, D / 2 - 0.05], az: -27, el: 10, h: 1.3, fov: 22, lens: 0.03, sx: 0, sy: -0.42 }, smooth(t / 5) * 1.1);
    const rest = { at: [0.36, 0, PAD_Z - 0.18], az: 21 - Math.max(t - 5, 0) * 1.1, el: 27, h: 1.04, fov: 26, lens: 0.034, sx: 0, sy: 0, focus: [0.62, 0, PAD_Z - 0.28] };
    // Like a crane, it goes up first, then across, and the lens follows last. The distance hardly changes, so nothing zooms.
    const rise = ramp(t, 3.75, 5.75), across = ramp(t, 3.9, 6.15), a = camAt(slide, rest, across), b = camAt(slide, rest, rise), f = camAt(slide, rest, ramp(t, 4.2, 6.0)); s.cam = { ...a, el: b.el + 7 * Math.sin(Math.PI * rise) , sy: b.sy, focus: f.focus, at: [a.at[0], b.at[1], a.at[2]] };
    s.lid = ramp(t, 3.7, 5.3) * 112; s.light = ramp(t, 4.05, 4.8) * 0.85; const k = ramp(t, 4.0, 5.6); s.keys = ramp(t, 4.35, 5.35);
    s.turn = mix(mix(-1.7, -0.3, 1 - Math.pow(1 - clamp(t / 4.4), 1.6)), -0.1, k); s.sheen = 1 - 0.8 * span(t, 3.45, 6.4, 0.45); s.gloss = 0.03 + 0.97 * ramp(t, 6.6, 7.8); s.fade = ramp(t, 0.1, 1.3); s.env = mix(1.5, 1.3, k); s.key = mix(0.1, 0.5, k); s.sky = mix(0.05, 0.25, k);
    s.zones = { lines: ramp(t, 5.2, 5.6), icons: ramp(t, 5.35, 5.75), glow: { right: span(t, 5.4, 8.6, 0.3) * 0.9, 5: span(t, 5.5, 8.6, 0.3) * 0.75, 4: span(t, 5.6, 8.6, 0.3) * 0.6, 3: span(t, 5.7, 8.6, 0.3) * 0.45 } };
  } },
  { at: 8, play(s, t) { // Volume: a finger slides up the right edge and the light follows it
    const y = t < 1.7 ? mix(12, 76, ramp(t, 0.5, 1.6)) : mix(76, 50, ramp(t, 2.0, 2.8)); s.level = clamp((y - 4) / 76); s.lid = 112; s.light = 0.85;
    s.cam = camAt({ at: [0.72, 0, PAD_Z + 0.06], az: -34, el: 33, h: 1.02, fov: 26, lens: 0.03, sx: 0.3 }, { at: [0.72, 0, PAD_Z - 0.06], az: -24, el: 37, h: 0.94, fov: 26, lens: 0.03, sx: 0.3 }, mix(t / 4, smooth(t / 3), 0.5)); s.cam.focus = [0.73, 0, PAD_Z - (y - 48) * PX];
    s.zones = { lines: 1, icons: 1, glow: { right: span(t, 0.15, 4.4, 0.25) }, fill: { right: y / 82 } }; s.turn = mix(-0.3, 0.1, t / 4); s.key = 0.5;
    s.touch = { x: 149.5 - 78, y: y - 48, z: 0.004, show: span(t, 0.2, 3.7, 0.25) * 0.85, size: 0.8, lamp: 0.3 }; s.number = { value: Math.round(s.level * 100), show: span(t, 0.25, 3.95, 0.25) };
  } },
  { at: 12, play(s, t) { // Brightness, on the real thing
    const y = t < 1.75 ? mix(74, 20, ramp(t, 0.6, 1.75)) : mix(20, 74, ramp(t, 2.1, 3.1)), level = 0.12 + 0.88 * (y - 20) / 54; s.lid = 111; s.light = level;
    s.cam = camAt({ at: [0, 0.72, -0.1], az: -30, el: 20, h: 4.5, fov: 25, lens: 0.02, focus: [-0.7, 0, PAD_Z], sx: 0.3 }, { at: [0, 0.72, -0.1], az: -21, el: 23, h: 4.2, fov: 25, lens: 0.02, focus: [-0.7, 0, PAD_Z], sx: 0.3 }, t / 4);
    s.screen.slider = { side: 'left', level, icon: 'sun', alpha: span(t, 0.6, 3.95, 0.15) }; s.zones = { lines: 0.8, icons: 0.8, glow: { left: span(t, 0.4, 3.7, 0.25) } };
    s.touch = { x: 6.5 - 78, y: y - 48, z: 0.004, show: span(t, 0.25, 3.7, 0.25), warm: true }; s.turn = mix(-0.35, -0.05, t / 4); s.key = 0.28; s.env = mix(0.75, 1.1, level); s.sky = 0.1;
  } },
  { at: 16, play(s, t) { // Six taps, two to a beat, close up on the real trackpad
    const along = clamp((t - 0.5) / 1.25), fx = mix(-2.5, 2.5, smooth(mix(along, clamp((t - 0.35) / 1.55), 0.5))) * 26 * PX; s.lid = 112; s.light = 0.85;
    s.cam = camAt({ at: [-0.24, 0, PAD_Z - 0.2], az: 22, el: 38, h: 0.98, fov: 26, lens: 0.026 }, { at: [0.22, 0, PAD_Z - 0.2], az: 13, el: 36, h: 1.0, fov: 26, lens: 0.026 }, mix(t / 3, smooth(t / 2.4), 0.6)); s.cam.focus = [fx, 0, PAD_Z - 0.41];
    s.turn = mix(0.25, -0.2, t / 3); s.key = 0.5; s.zones = { lines: 1, icons: 1, glow: {}, names: {} };
    for (let i = 0; i < 6; i++) { const at = 0.5 + i * 0.25; s.zones.glow[i] = Math.min(ramp(t, at - 0.02, at + 0.05), 1 - 0.72 * ramp(t, at + 0.3, at + 0.75)) * 0.95; s.zones.names[i] = out(t, at - 0.01, at + 0.35); if (t > at - 0.13 && t < at + 0.12) s.touch = { x: (i - 2.5) * 26, y: 41, z: 0.004, show: span(t, at - 0.13, at + 0.12, 0.07) * 0.8, ring: clamp((t - at) / 0.12), size: 0.75, lamp: 0.2 }; }
  } },
  { at: 19, play(s, t) { // Close in on the quick key, up to the screen, and yesterday's screenshot into Slack: one move, no cut
    const LID = 112, spot = (x, y) => onScreen(x, y, LID), quick = 2.5 * 26 * PX; s.lid = LID; s.light = 0.85; s.turn = -0.2;
    const pad = { at: [0.22, 0, PAD_Z - 0.2], az: 13, el: 36, h: 1.0, fov: 26, lens: 0.026, focus: [quick, 0, PAD_Z - 0.41] }, key = { at: [0.5, 0, PAD_Z - 0.36], az: 13.5, el: 38, h: 0.62, lens: 0.02, focus: [quick, 0, PAD_Z - 0.43] };
    const shelf = { at: spot(1215, 800), az: 8, el: 17, h: 1.3, lens: 0.03, focus: spot(1330, 800) }, slack = { at: spot(760, 815), az: -6, el: 17, h: 1.24, lens: 0.024, focus: spot(640, 850) }, whole = { at: spot(655, 735), az: -12, el: 18, h: 1.62, lens: 0.018, focus: spot(620, 720) };
    s.cam = glide([[0.3, pad, 0.3], [0.86, key, 0.42], [2.35, shelf, 0.6], [3.95, slack, 0.7], [6.6, whole, 0.6]], [0.0613, 0, 0, 0, 0, 0, -1.2, -0.267, 0, 0.0027], t);
    // The key lights up from inside while everything round it steps back
    const press = Math.min(ramp(t, 0.42, 0.5), 1 - ramp(t, 1.35, 2.05)), beat = press * (0.86 + 0.14 * Math.cos((t - 0.5) * 9) * Math.exp(-(t - 0.5) * 3)), names = 1 - ramp(t, 0, 0.35), back = ramp(t, 0.05, 0.45);
    s.zones = { lines: 1 - 0.55 * back, icons: 1 - 0.65 * back, glow: {}, names: {}, hot: { 5: clamp(beat) } }; for (let i = 0; i < 6; i++) { s.zones.glow[i] = i === 5 ? 0.266 + 0.25 * back : 0.266 * names; s.zones.names[i] = i === 5 ? 1 : names; }
    s.key = mix(0.5, 0.26, press); s.env = mix(1.35, 0.95, press); s.bloom = 1 + 2.4 * press; s.touch = { x: 65, y: 41, z: 0.004, show: span(t, 0.2, 0.62, 0.12) * 0.7, ring: clamp((t - 0.46) / 0.5), wide: 2.1, size: 0.62, lamp: 1.6 };
    // The panel springs open, the picture is picked up, carried over and dropped, and the panel goes
    const shut = ramp(t, 4.15, 4.7); s.screen.shelf = { open: spring(t, 1.2, 0.95) * (1 - shut), cards: [0, 1, 2, 3, 4, 5, 6].map(i => spring(t, 1.34 + i * 0.05, 1)), hover: span(t, 2.2, 2.9, 0.2), taken: t >= 2.62 ? 1 : 0 };
    const go = mix(ramp(t, 2.7, 3.95), smooth(ramp(t, 2.6, 4.05)), 0.2), land = ramp(t, 3.88, 4.06), lift = ramp(t, 2.6, 2.85) * (1 - land), drop = { x: THUMB.x + THUMB.w / 2, y: THUMB.y + THUMB.h / 2 }, x = mix(PICK_CARD.x, drop.x, go), y = mix(PICK_CARD.y, drop.y, go) - Math.sin(go * Math.PI) * 46;
    s.card = { x, y, lift, size: mix(1.03 + 0.05 * lift, THUMB.w / CARD.w, ramp(t, 3.3, 4.02)), tilt: Math.sin(go * Math.PI) * 0.06, show: t >= 2.62 && t < 4.06 };
    const come = ramp(t, 1.65, 2.5), leave = ramp(t, 4.08, 4.7), grip = { x: x + 34 * (1 - 0.5 * go), y: y + 18 * (1 - 0.4 * go) }; s.arrow = { x: mix(mix(1560, grip.x, come), SEND.x + 3, leave), y: mix(mix(1010, grip.y, come), SEND.y + 5, leave), size: 1 - 0.1 * Math.max(ramp(t, 2.52, 2.64) * (1 - land), span(t, 4.72, 4.94, 0.09)), show: span(t, 1.6, 5.9, 0.25) };
    s.screen.slack = { over: ramp(t, 3.05, 3.35) * (1 - ramp(t, 3.92, 4.2)), attach: ramp(t, 3.5, 3.86), thumb: t >= 4.06, press: span(t, 4.72, 4.94, 0.09), sent: smooth(1 - Math.pow(1 - clamp((t - 4.8) / 1.1), 1.6)) };
  } },
  { at: 25, play(s, t) { // A finger runs round the edges, the laptop goes, and what is left is the logo
    const go = clamp(mix(t / 1.42, smooth(t / 1.42), 0.45)), a = 85, b = 143, way = go * (2 * a + b), x = way < a ? -71.5 : way < a + b ? -71.5 + way - a : 71.5, y = way < a ? -44 + way : way < a + b ? 41 : 41 - (way - a - b);
    const lit = way < a ? clamp((y + 48) / 82) : way < a + b ? 1 + 6 * (way - a) / b : 7 + clamp((34 - y) / 82), gone = ramp(t, 0.75, 1.5), form = ramp(t, 1.4, 1.72), shrink = ramp(t, 1.45, 2.2), part = ramp(t, 1.95, 2.75);
    s.lid = 112; s.light = 0.85 * (1 - gone); s.laptop = s.floor = 1 - gone; s.key = 0.4; s.env = mix(1.0, 0.8, t / 1.2); s.turn = mix(-0.75, -0.95, t / 1.5); s.keys = 1 - gone;
    s.cam = camAt({ at: [-0.42, 0, PAD_Z + 0.02], az: -26, el: 38, h: 1.12, fov: 26, lens: 0.026 }, { at: [0, 0, PAD_Z], az: 0, el: 89.9, h: 1.7, fov: 26, lens: 0.004 }, mix(smooth(t / 1.6), clamp(t / 1.6), 0.15)); const f = ramp(t, 0.7, 1.4); s.cam.focus = [mix(x * PX, 0, f), 0, mix(PAD_Z - y * PX, PAD_Z, f)];
    s.touch = { x, y, z: 0.004, show: span(t, 0.02, 1.52, 0.12) * 0.9, size: 0.9, lamp: 0.5 };
    const px = s.cam.h / HEIGHT, { mark, centre } = LOCKUP; s.zones = { mark: { form, lit: t > 1.42 ? 8 : lit, lines: 1 - ramp(t, 1.3, 1.5), icons: 1 - ramp(t, 1.25, 1.48), body: gone * 0.9, glint: t > 3.4 ? (t - 3.4) * 3.2 : -9 },
      scale: Math.exp(mix(0, Math.log(mark.h * px), shrink)), x: mix(0, (mark.x - WIDTH / 2) * px, part), z: (centre - HEIGHT / 2) * px * shrink, power: 1 + 1.5 * Math.exp(-Math.max(t - 1.5, 0) * 5) * ramp(t, 1.38, 1.5) };
    s.bloom = 1 + 2.2 * gone; s.fade = 1 - ramp(t, 4.7, 5.6); s.lockup = { t: t - 2.02, alpha: Math.pow(s.fade, 0.45) };
  } },
];
export const LENGTH = 31;
// Stills outside the film, for thumbnails: 100, 101 and so on
const poster = (at, cam, glow, more = {}) => SHOTS.push({ at, play(s) { Object.assign(s, { lid: 112, light: 0.85, turn: -0.2, key: 0.5, env: 1.3, bloom: 1.35, ...more }); s.cam = { fov: 26, sx: 0, sy: 0, ...cam }; s.zones = { lines: 1, icons: 1, glow }; } });
const moody = { env: 0.92, key: 0.26, sky: 0.16, turn: -0.12, bloom: 2.3, exposure: 1.08 };
poster(100, { at: [0.27, 0, PAD_Z - 0.17], az: 20, el: 28, h: 1.06, lens: 0.022, focus: [0.62, 0, PAD_Z - 0.3] }, { right: 1, 5: 0.9, 4: 0.68, 3: 0.48, 2: 0.3, 1: 0.17, 0: 0.08 }, moody);
poster(101, { at: [0.02, 0, PAD_Z - 0.14], az: 16, el: 36, h: 1.3, lens: 0.018, focus: [0.3, 0, PAD_Z - 0.3] }, { left: 1, right: 1, 0: 0.8, 1: 0.8, 2: 0.8, 3: 0.8, 4: 0.8, 5: 0.8 }, moody);
const shotAt = t => { let i = SHOTS.length - 1; while (i && t < SHOTS[i].at) i--; return i; };
function state(t, shot) { const s = base(); shot.play(s, t - shot.at); return s; }

// Words: [from, to, x, y, size, lines, options]
const WORDS = [
  [0.9, 4.0, 0.0625, 0.215, 136, ['Your trackpad', 'has edges.'], { outline: 'edges.', turns: 2.0 }],
  [5.5, 7.95, 0.0625, 0.80, 76, ['Now they do something.'], { scrim: true }],
  [8.05, 11.95, 0.0625, 0.87, 76, ['Slide for volume.'], { scrim: true }],
  [12.3, 15.85, 0.0625, 0.42, 76, ['Slide for', 'brightness.'], { sub: 'Right where your\nfinger already is.' }],
  [16.05, 18.95, 0.0625, 0.80, 76, ['Tap for the rest.'], { scrim: true }],
  [19.45, 21.2, 0.0625, 0.87, 76, ['One tap away.'], { scrim: true }],
  [21.65, 23.4, 0.0625, 0.87, 76, ['Drag it anywhere.'], { scrim: true }],
];

// The logo: the mark, and the name that comes out from behind it. Measured here because the mark is part of the scene and the name is not.
const LOCKUP = (() => {
  const U = WIDTH / 1920, size = 208 * U, c = surface(8, 8, () => {}).getContext('2d'); c.font = `600 ${size}px Inter,sans-serif`; c.letterSpacing = `${-0.04 * size}px`; const name = 'EdgePad', at = [...name].map((_, i) => c.measureText(name.slice(0, i)).width), width = c.measureText(name).width + 0.04 * size;
  const h = 206 * U, w = h * 1.6, gap = 60 * U, left = (WIDTH - w - gap - width) / 2, centre = 0.475 * HEIGHT; return { size, name, at, centre, mark: { x: left + w / 2, w, h }, text: { x: left + w + gap - 0.02 * size, y: centre + 0.3635 * size } };
})();

// ---- One pass ----------------------------------------------------------------------------------
const v = new THREE.Vector3(), right = new THREE.Vector3(), up = new THREE.Vector3(), forward = new THREE.Vector3();
function aim(c, lens, aa) {
  const az = c.az * Math.PI / 180, el = c.el * Math.PI / 180, dist = c.h / (2 * Math.tan(c.fov * Math.PI / 360));
  camera.fov = c.fov; camera.aspect = WIDTH / HEIGHT; camera.near = Math.max(0.05, dist - 9); camera.far = dist + 30; camera.updateProjectionMatrix();
  v.set(Math.sin(az) * Math.cos(el), Math.sin(el), Math.cos(az) * Math.cos(el)); camera.position.set(...c.at).addScaledVector(v, dist); camera.lookAt(...c.at); camera.updateMatrixWorld();
  camera.matrixWorld.extractBasis(right, up, forward); const P = camera.projectionMatrix.elements, focus = -v.set(...c.focus).applyMatrix4(camera.matrixWorldInverse).z;
  const dx = lens[0] * c.lens, dy = lens[1] * c.lens; camera.position.addScaledVector(right, dx).addScaledVector(up, dy); camera.updateMatrixWorld();
  P[8] += -(P[0] * dx) / focus - (c.sx || 0) + (aa[0] - 0.5) * 2 / WIDTH; P[9] += -(P[5] * dy) / focus - (c.sy || 0) + (aa[1] - 0.5) * 2 / HEIGHT; camera.projectionMatrixInverse.copy(camera.projectionMatrix).invert();
}
function pose(s, q) {
  const z = s.zones; figures.zoneSheet.position.set(z.x ?? 0, 0.0003, PAD_Z + (z.z ?? 0)); figures.zoneSheet.scale.set(z.scale ?? 1, z.mark ? z.scale : 1, z.scale ?? 1); figures.zoneSheet.material.color.setScalar(z.power ?? 1);
  const seen = (o, amount, k) => { o.visible = amount > 0.999 || q.fades[k] < amount; };
  laptop.lidMetal.color.set('#58595d').multiplyScalar(s.sheen ?? 1); laptop.logo.color.set('#8b8d95').multiplyScalar(s.sheen ?? 1); laptop.bezel.specularIntensity = laptop.display.specularIntensity = s.gloss ?? 1;
  seen(laptop.root, s.laptop, 0); laptop.lid.rotation.x = -s.lid * Math.PI / 180; laptop.display.emissiveIntensity = 0.95 * s.light; laptop.lamp.intensity = 0.7 * s.light; laptop.glow.color.setScalar(0.12 + 0.76 * s.keys); backlight.value = s.keys; laptop.well.material.emissiveIntensity = 0.03 + 0.85 * s.keys; laptop.boardRim.emissiveIntensity = 0.006 * s.keys;
  seen(floor, s.floor, 1); seen(mirror, s.floor, 1); mirror.material.uniforms.shift.value.set((q.blur[0] - 0.5) * 0.016, (q.blur[1] - 0.5) * 0.03);
  const f = figures, k = s.touch; f.touch.visible = !!k && k.show > 0; if (k) { f.touch.position.set(k.x * PX, k.z, PAD_Z - k.y * PX); f.touch.scale.setScalar(k.size ?? 1); f.dot.material.opacity = k.show; f.lamp.intensity = 0.02 * k.show * (k.lamp ?? 1); const r = 0.05 + 0.1 * (k.wide ?? 1) * out(k.ring ?? 0, 0, 1); f.ring.visible = !!k.ring; f.ring.scale.setScalar(r); f.ring.material.opacity = (1 - (k.ring ?? 0)) * 0.9; }
  const c = s.card, a = s.arrow, bright = 0.95 * s.light; f.card.visible = !!c && c.show; if (f.card.visible) { f.card.position.set(...onLid(c.x, c.y, 0.004 + 0.035 * c.lift)); f.card.scale.set(c.size, 1, c.size); f.card.rotation.y = c.tilt; f.face.material.color.setScalar(bright); f.under.material.opacity = 0.9 * c.lift; }
  f.arrow.visible = !!a && a.show > 0; if (f.arrow.visible) { f.arrow.position.set(...onLid(a.x, a.y, 0.006 + 0.035 * (c ? c.lift : 0))); f.arrow.scale.setScalar(a.size); f.arrow.material.color.setScalar(bright); f.arrow.material.opacity = a.show; }
  scene.environmentRotation.set(0, s.turn, 0); scene.environmentIntensity = s.env;
  const m = disc(q.key); key.position.set(-3.4 + m[0] * 1.5, 7.5, 2.4 + m[1] * 1.5); key.intensity = 1.5 * s.key;
  const b = disc(q.sky), up = Math.sqrt(Math.max(1 - b[0] * b[0] - b[1] * b[1], 0.02)); sky.position.set(b[0] * 9, up * 9 + 0.6, b[1] * 9); sky.intensity = 1.6 * s.sky;
}

// ---- Type --------------------------------------------------------------------------------------
const sheetCanvas = surface(WIDTH, HEIGHT, () => {}), c2 = sheetCanvas.getContext('2d'); document.body.append(sheetCanvas);
const U = WIDTH / 1920;
const type = (size, weight = 500, mono = false) => { c2.font = `${weight} ${size * U}px ${mono ? '"JetBrains Mono"' : 'Inter'},sans-serif`; c2.letterSpacing = `${(mono ? 0.02 : size > 40 ? -0.03 : -0.011) * size * U}px`; };
const ink = surface(WIDTH, HEIGHT, () => {}).getContext('2d');
/** A word whose filling drains away and leaves its edges, with light running round every letter. */
function outlined(word, x, y, size, t, leave, shown) {
  const w = c2.measureText(word).width, front = mix(-0.35, 1.05, ramp(t, 0, 0.75)), white = c2.fillStyle, at = v => clamp(v), band = 0.3; c2.lineJoin = 'round';
  const wipe = (left, right) => { const g = c2.createLinearGradient(x, 0, x + w, 0); g.addColorStop(at(front), left); g.addColorStop(at(front + band), right); return g; };
  if (leave < 0.004) return;
  if (t <= 0) { c2.globalAlpha = shown * leave; c2.fillStyle = white; c2.fillText(word, x, y); return; }
  c2.globalAlpha = leave; c2.fillStyle = wipe('rgba(226,228,238,0)', 'rgba(226,228,238,1)'); c2.fillText(word, x, y);
  // The font builds some letters from overlapping shapes, so each line is drawn twice as wide and the letters' insides are cut out: only true edges are left.
  const line = (width, style, dash, offset) => { ink.setTransform(1, 0, 0, 1, 0, 0); ink.clearRect(0, 0, WIDTH, HEIGHT); ink.font = c2.font; ink.letterSpacing = c2.letterSpacing; ink.textBaseline = 'alphabetic'; ink.lineJoin = ink.lineCap = 'round'; ink.globalCompositeOperation = 'source-over'; ink.lineWidth = width * 2; ink.strokeStyle = style; ink.setLineDash(dash); ink.lineDashOffset = offset; ink.strokeText(word, x, y); ink.globalCompositeOperation = 'destination-out'; ink.fillStyle = '#000'; ink.fillText(word, x, y); };
  line(size * 0.016, wipe('rgba(201,207,250,.66)', 'rgba(201,207,250,0)'), [], 0); c2.drawImage(ink.canvas, 0, 0);
  const run = ramp(t, 0.35, 0.9); if (run > 0) { const a = clamp(leave * leave * run); line(size * 0.024, `rgba(180,186,255,${a})`, [size * 0.5, size * 1.6], -t * size * 1.3); c2.save(); c2.globalAlpha = 1; c2.shadowColor = `rgba(124,134,255,${a})`; c2.shadowBlur = size * 0.12; c2.drawImage(ink.canvas, 0, 0); c2.restore(); }
}
function words(t) {
  for (const [from, to, x, y, size, lines, o = {}] of WORDS) {
    if (t < from || t > to) continue; const leave = clamp(1 - ramp(t, to - 0.35, to)); type(size, 500); c2.textBaseline = 'alphabetic'; c2.textAlign = 'left'; let n = 0;
    if (o.scrim) { const k = ramp(t, from - 0.2, from + 0.6) * leave, g = c2.createLinearGradient(0, HEIGHT, 0, HEIGHT * 0.52); for (let i = 0; i <= 10; i++) g.addColorStop(i / 10, `rgba(8,9,10,${0.86 * k * Math.pow(1 - smooth(i / 10), 1)})`); c2.globalAlpha = 1; c2.fillStyle = g; c2.fillRect(0, 0, WIDTH, HEIGHT); }
    lines.forEach((line, row) => {
      const total = c2.measureText(line).width; let px = x * WIDTH - (o.center ? total / 2 : 0); const py = y * HEIGHT + row * size * 1.08 * U;
      for (const word of line.split(' ')) { const k = out(t, from + n * 0.07, from + n * 0.07 + 0.8); c2.globalAlpha = clamp(k * 1.1) * leave; const g = c2.createLinearGradient(0, py - size * U * 0.8, 0, py + size * U * 0.25); g.addColorStop(0, '#ffffff'); g.addColorStop(1, '#c4c7d2'); c2.fillStyle = g; if (word === o.outline) outlined(word, px, py + (1 - k) * 26 * U, size * U, t - o.turns, leave, clamp(k * 1.1)); else c2.fillText(word, px, py + (1 - k) * 26 * U); px += c2.measureText(word + ' ').width; n++; }
    });
    if (o.sub) { const s = o.center ? 34 : 27, k = out(t, from + 0.5, from + 1.5); type(s, 400); c2.fillStyle = '#9a9fac'; c2.globalAlpha = k * leave; c2.textAlign = o.center ? 'center' : 'left'; o.sub.split('\n').forEach((line, i) => c2.fillText(line, x * WIDTH, y * HEIGHT + ((lines.length - 1) * size * 1.08 + (o.center ? 70 : 62) + i * s * 1.5) * U + (1 - k) * 14 * U)); }
  }
  c2.globalAlpha = 1;
}
function captions(s) {
  if (s.number && s.number.show > 0) { type(190, 500); c2.textAlign = 'left'; c2.textBaseline = 'alphabetic'; c2.globalAlpha = s.number.show; const g = c2.createLinearGradient(0, 0.62 * HEIGHT, 0, 0.79 * HEIGHT); g.addColorStop(0, '#ffffff'); g.addColorStop(1, '#8b93ff'); c2.fillStyle = g; c2.fillText(String(s.number.value), 0.057 * WIDTH, 0.78 * HEIGHT); }
  if (s.lockup && s.lockup.t > 0) {
    const { size, name, at, mark, text, centre } = LOCKUP, { t, alpha } = s.lockup, edge = WIDTH / 2 + (mark.x - WIDTH / 2) * ramp(t + 2.02, 1.95, 2.75) + mark.w / 2 + 8 * U; c2.save(); c2.beginPath(); c2.rect(edge, 0, WIDTH, HEIGHT); c2.clip();
    c2.font = `600 ${size}px Inter,sans-serif`; c2.letterSpacing = '0px'; c2.textAlign = 'left'; c2.textBaseline = 'alphabetic'; const g = c2.createLinearGradient(0, text.y - size * 0.8, 0, text.y + size * 0.25); g.addColorStop(0, '#ffffff'); g.addColorStop(1, '#c4c7d2'); c2.fillStyle = g;
    const slide = (1 - out(t, 0.02, 1.15)) * 0.62 * at[at.length - 1]; [...name].forEach((letter, i) => { c2.globalAlpha = ramp(t, i * 0.05, 0.42 + i * 0.05) * alpha; c2.fillText(letter, text.x + at[i] - slide, text.y); }); c2.restore();
    const k = out(t, 0.8, 1.8); type(40, 400); c2.fillStyle = '#9a9fac'; c2.globalAlpha = k * alpha; c2.textAlign = 'center'; c2.textBaseline = 'alphabetic'; c2.fillText('Put your edges to work.', WIDTH / 2, centre + (212 + (1 - k) * 14) * U);
  }
  c2.globalAlpha = 1;
}

// ---- A frame -----------------------------------------------------------------------------------
const room = new Darkroom(renderer, WIDTH, HEIGHT), PLANS = new Map(), plan = n => PLANS.get(n) || PLANS.set(n, samples(n)).get(n);
function draw(t, fps = 60) {
  if (t < 100) t = clamp(t, 0, LENGTH - 1e-4); const shot = SHOTS[shotAt(t)], centre = state(t, shot);
  if (centre.laptop > 0) { drawScreen(laptop.viewContext, centre.screen); laptop.viewMap.needsUpdate = true; }
  (centre.zones.mark ? drawMark(figures.zoneContext, centre.zones.mark) : drawZones(figures.zoneContext, centre.zones)); figures.zoneMap.needsUpdate = true;
  room.start(); const n = Math.round(PASSES * (1 + 3 * clamp((centre.cam.lens / centre.cam.h - 0.006) / 0.02))); for (const q of plan(n)) { const s = state(Math.max(t + (q.time - 0.5) * 0.5 / fps, shot.at), shot); pose(s, q); aim(s.cam, disc(q.lens), q.aa); room.expose(scene, camera, n); }
  room.finish({ exposure: centre.exposure, fade: centre.fade, bloom: centre.bloom ?? 1, seed: (t * 60) % 97 });
  c2.globalAlpha = 1; c2.drawImage(renderer.domElement, 0, 0); aim(centre.cam, [0, 0], [0.5, 0.5]); words(t); captions(centre);
}
window.filmLength = LENGTH; window.frame = (t, fps) => { draw(t, fps); return sheetCanvas.toDataURL('image/jpeg', 0.97).split(',')[1]; }; window.draw = draw; window.cameraAt = t => state(t, SHOTS[shotAt(t)]).cam;
draw(+(query.get('t') || 31)); window.ready = true;
