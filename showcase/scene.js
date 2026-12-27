// The 3D scene. One unit is 100 mm, and the laptop has the outer size of a 16-inch MacBook Pro.
import * as THREE from 'three';
import { RoundedBoxGeometry } from 'three/addons/geometries/RoundedBoxGeometry.js';

const FILM = new URLSearchParams(location.search).has('film');
const canvas = document.getElementById('stage');
const renderer = new THREE.WebGLRenderer({ canvas, antialias: true, preserveDrawingBuffer: FILM });
renderer.toneMapping = THREE.NeutralToneMapping;
renderer.toneMappingExposure = 1.05;
renderer.shadowMap.enabled = true;
renderer.shadowMap.type = THREE.PCFShadowMap;
const scene = new THREE.Scene();
const camera = new THREE.PerspectiveCamera(30, 1, 0.1, 60);
const maxAnisotropy = renderer.capabilities.getMaxAnisotropy();

function texture(source, anisotropy = maxAnisotropy) {
  const t = new THREE.CanvasTexture(source);
  t.colorSpace = THREE.SRGBColorSpace; t.anisotropy = anisotropy;
  return t;
}

// ---- Studio ------------------------------------------------------------------------------------

scene.background = texture(surface(16, 512, (c, w, h) => {
  const g = c.createLinearGradient(0, 0, 0, h);
  [[0, '#b4e2fa'], [0.45, '#7cc9f1'], [1, '#3fa5dd']].forEach(stop => g.addColorStop(...stop));
  c.fillStyle = g; c.fillRect(0, 0, w, h);
}));

{ // Softboxes, seen only as reflections in the metal and glass
  const room = new THREE.Scene();
  room.add(new THREE.Mesh(new THREE.SphereGeometry(20, 32, 16), new THREE.ShaderMaterial({
    side: THREE.BackSide,
    vertexShader: 'varying vec3 p;void main(){p=normalize(position);gl_Position=projectionMatrix*modelViewMatrix*vec4(position,1.);}',
    fragmentShader: 'varying vec3 p;void main(){vec3 low=vec3(.16,.34,.46),mid=vec3(.42,.60,.70),top=vec3(.80,.90,.96);gl_FragColor=vec4(p.y<0.?mix(mid,low,-p.y):mix(mid,top,p.y),1.);}',
  })));
  const softbox = (w, h, x, y, z, power) => {
    const m = new THREE.Mesh(new THREE.PlaneGeometry(w, h), new THREE.MeshBasicMaterial({ color: new THREE.Color(power, power, power), side: THREE.DoubleSide }));
    m.position.set(x, y, z); m.lookAt(0, 0, 0); room.add(m);
  };
  softbox(9, 5, -7, 9, 4, 5); softbox(5, 9, 11, 5, 1, 3); softbox(14, 2.5, 0, 7, -10, 4);
  const pmrem = new THREE.PMREMGenerator(renderer);
  scene.environment = pmrem.fromScene(room, 0.03).texture;
  scene.environmentIntensity = 0.85;
}
const key = new THREE.DirectionalLight('#fff4e6', 1.9);
key.position.set(-3.4, 6, 3.2); key.castShadow = true;
key.shadow.mapSize.set(2048, 2048); key.shadow.radius = 5; key.shadow.bias = -0.0004; key.shadow.normalBias = 0.006;
Object.assign(key.shadow.camera, { left: -3.6, right: 3.6, top: 3.6, bottom: -3.6, near: 1, far: 14 });
scene.add(key);

const FLOOR = -0.17;
{
  const catcher = new THREE.Mesh(new THREE.PlaneGeometry(40, 40), new THREE.ShadowMaterial({ color: '#0a3c5c', opacity: 0.2 }));
  catcher.rotation.x = -Math.PI / 2; catcher.position.y = FLOOR; catcher.receiveShadow = true; scene.add(catcher);
  const contact = surface(512, 400, (c, w, h) => { c.filter = 'blur(26px)'; c.fillStyle = 'rgba(4,34,54,.85)'; c.beginPath(); c.roundRect(76, 76, w - 152, h - 152, 20); c.fill(); });
  const dark = new THREE.Mesh(new THREE.PlaneGeometry(5.06, 3.95), new THREE.MeshBasicMaterial({ map: texture(contact), transparent: true, depthWrite: false, toneMapped: false }));
  dark.rotation.x = -Math.PI / 2; dark.position.set(0, FLOOR + 0.001, 0.03); scene.add(dark);
}

// ---- Shapes ------------------------------------------------------------------------------------

function rounded(w, h, r, x = 0, y = 0, Type = THREE.Shape) {
  const s = new Type(), l = x - w / 2, b = y - h / 2;
  s.moveTo(l + r, b); s.lineTo(l + w - r, b); s.absarc(l + w - r, b + r, r, -Math.PI / 2, 0);
  s.lineTo(l + w, b + h - r); s.absarc(l + w - r, b + h - r, r, 0, Math.PI / 2);
  s.lineTo(l + r, b + h); s.absarc(l + r, b + h - r, r, Math.PI / 2, Math.PI);
  s.lineTo(l, b + r); s.absarc(l + r, b + r, r, Math.PI, Math.PI * 1.5);
  return s;
}
function outline(w, h, r, inset) {
  const points = [], n = 14;
  [[1, -1, -90], [1, 1, 0], [-1, 1, 90], [-1, -1, 180]].forEach(([sx, sy, from]) => {
    for (let i = 0; i <= n; i++) {
      const a = ((from + (90 * i) / n) * Math.PI) / 180, q = r - inset;
      points.push([sx * (w / 2 - r) + Math.cos(a) * q, sy * (h / 2 - r) + Math.sin(a) * q]);
    }
  });
  return points;
}
/** A flat slab with softened edges. `profile` lists [height, inset] from bottom to top. */
function slab(w, h, r, profile, material, holes = []) {
  const group = new THREE.Group(), position = [], index = [];
  const rings = profile.map(([y, inset]) => outline(w, h, r, inset).map(([x, z]) => [x, y, -z]));
  const count = rings[0].length;
  rings.forEach(ring => ring.forEach(p => position.push(...p)));
  for (let i = 0; i + 1 < rings.length; i++) for (let j = 0; j < count; j++) {
    const a = i * count + j, b = i * count + ((j + 1) % count);
    index.push(a, b, a + count, b, b + count, a + count);
  }
  const walls = new THREE.BufferGeometry();
  walls.setAttribute('position', new THREE.Float32BufferAttribute(position, 3)); walls.setIndex(index); walls.computeVertexNormals();
  group.add(new THREE.Mesh(walls, material));
  [0, profile.length - 1].forEach(i => {
    const [y, inset] = profile[i], shape = rounded(w - inset * 2, h - inset * 2, r - inset);
    if (i) shape.holes = holes;
    const cap = new THREE.Mesh(new THREE.ShapeGeometry(shape, 14), material);
    cap.rotation.x = i ? -Math.PI / 2 : Math.PI / 2; cap.position.y = y; if (!i) cap.scale.y = -1, cap.scale.x = 1;
    group.add(cap);
  });
  group.traverse(o => { if (o.isMesh) o.castShadow = o.receiveShadow = true; });
  return group;
}
function sheet(w, h, r, material, x, y, z) {
  const geometry = new THREE.ShapeGeometry(rounded(w, h, r), 14), p = geometry.attributes.position, uv = geometry.attributes.uv;
  for (let i = 0; i < p.count; i++) uv.setXY(i, p.getX(i) / w + 0.5, p.getY(i) / h + 0.5);
  const m = new THREE.Mesh(geometry, material);
  m.rotation.x = -Math.PI / 2; m.position.set(x, y, z);
  return m;
}

// ---- Materials --------------------------------------------------------------------------------

const grain = surface(256, 256, (c, w, h) => {
  const d = c.createImageData(w, h); let seed = 7;
  for (let i = 0; i < d.data.length; i += 4) { seed = (seed * 16807) % 2147483647; d.data[i] = d.data[i + 1] = d.data[i + 2] = 150 + (seed % 56); d.data[i + 3] = 255; }
  c.putImageData(d, 0, 0);
});
const grainMap = new THREE.CanvasTexture(grain); grainMap.wrapS = grainMap.wrapT = THREE.RepeatWrapping; grainMap.repeat.set(5, 5);
const metal = new THREE.MeshStandardMaterial({ color: '#d3d6da', metalness: 1, roughness: 0.62, roughnessMap: grainMap, side: THREE.DoubleSide });
const padMetal = new THREE.MeshStandardMaterial({ color: '#cfd3d8', metalness: 0.85, roughness: 0.42 });
const black = new THREE.MeshStandardMaterial({ color: '#0c0d0f', roughness: 0.6, side: THREE.DoubleSide });
const keycap = new THREE.MeshStandardMaterial({ color: '#131417', roughness: 0.6, envMapIntensity: 0.65 });
const seam = new THREE.MeshBasicMaterial({ color: '#59646c' });

// ---- Base -------------------------------------------------------------------------------------

const W = 3.557, D = 2.481, laptop = new THREE.Group();
scene.add(laptop);
const PITCH = 0.1905, boardW = 14.5 * PITCH + 0.03, boardD = 6 * PITCH + 0.03, boardZ = -0.475;
const padW = 1.6, padD = 1.0, padZ = D / 2 - 0.075 - padD / 2;

laptop.add(slab(W, D, 0.115,
  [[-0.155, 0.1], [-0.147, 0.05], [-0.125, 0.018], [-0.095, 0.003], [-0.07, 0], [-0.008, 0], [-0.002, 0.003], [0, 0.009]], metal,
  [rounded(boardW, boardD, 0.045, 0, -boardZ, THREE.Path)]));
for (const [x, z] of [[-1.5, -1], [1.5, -1], [-1.5, 1], [1.5, 1]]) {
  const foot = new THREE.Mesh(new THREE.CylinderGeometry(0.09, 0.09, 0.02, 32), black); foot.position.set(x, -0.161, z); laptop.add(foot);
}

// Keyboard: the well, 78 keys and their legends
const well = sheet(boardW + 0.02, boardD + 0.02, 0.045, black, 0, -0.014, boardZ); well.receiveShadow = true; laptop.add(well);
const ROWS = [
  [['esc', 1.5], ...Array.from({ length: 12 }, (_, i) => [`F${i + 1}`, 1]), ['', 1]],
  [...'`1234567890-='].map(k => [k, 1]).concat([['delete', 1.5]]),
  [['tab', 1.5], ...[...'QWERTYUIOP[]\\'].map(k => [k, 1])],
  [['caps lock', 1.75], ...[..."ASDFGHJKL;'"].map(k => [k, 1]), ['return', 1.75]],
  [['shift', 2.25], ...[...'ZXCVBNM,./'].map(k => [k, 1]), ['shift', 2.25]],
  [['fn', 1], ['control', 1], ['option', 1], ['command', 1.25], ['', 5], ['command', 1.25], ['option', 1], ['◀', 1], ['▲▼', 1], ['▶', 1]],
];
{
  const legends = surface(3480, 1440, c => { c.fillStyle = '#e9edf0'; c.textBaseline = 'middle'; }), c = legends.getContext('2d'), U = 240;
  const byWidth = new Map(), place = (width, depth, x, z) => { const id = `${width},${depth}`; if (!byWidth.has(id)) byWidth.set(id, []); byWidth.get(id).push([x, z]); };
  ROWS.forEach((row, r) => {
    let u = 0;
    for (const [name, width] of row) {
      const x = (u + width / 2 - 7.25) * PITCH, z = boardZ + (r - 2.5) * PITCH, cx = (u + width / 2) * U, cy = (r + 0.5) * U;
      if (name === '▲▼') { place(1, 0.47, x, z - PITCH * 0.235); place(1, 0.47, x, z + PITCH * 0.235); } else place(width, 1, x, z);
      const right = u > 7 && width > 1 && name.length > 1, word = name.length > 2 || name === 'fn';
      c.textAlign = 'center';
      if (name === '▲▼') { c.font = '38px sans-serif'; c.fillText('▲', cx, cy - 56); c.fillText('▼', cx, cy + 58); }
      else if (word && r === 5) { c.font = '500 36px Inter,sans-serif'; c.fillText(name, cx, cy + 58); }
      else if (word) { c.font = '500 38px Inter,sans-serif'; c.textAlign = right ? 'right' : 'left'; c.fillText(name, right ? (u + width) * U - 38 : u * U + 38, cy + 56); }
      else if (r === 0) { c.font = '500 36px Inter,sans-serif'; c.fillText(name, cx, cy + 50); }
      else { c.font = `500 ${name === '◀' || name === '▶' ? 42 : 82}px Inter,sans-serif`; c.fillText(name, cx, cy + 4); }
      u += width;
    }
  });
  for (const [id, list] of byWidth) {
    const [width, depth] = id.split(',').map(Number);
    const mesh = new THREE.InstancedMesh(new RoundedBoxGeometry(width * PITCH - 0.026, 0.022, depth * PITCH - (depth < 1 ? 0.008 : 0.026), 3, 0.0105), keycap, list.length);
    list.forEach(([x, z], i) => mesh.setMatrixAt(i, new THREE.Matrix4().makeTranslation(x, -0.0055, z)));
    mesh.castShadow = mesh.receiveShadow = true; laptop.add(mesh);
  }
  laptop.add(sheet(14.5 * PITCH, 6 * PITCH, 0.001, new THREE.MeshBasicMaterial({ map: texture(legends), transparent: true, depthWrite: false, toneMapped: false }), 0, 0.0062, boardZ));
}
{ // Speaker holes
  const holes = texture(surface(256, 1100, (c, w, h) => { c.fillStyle = '#1b2024'; for (let y = 8; y < h; y += 15) for (let x = 8; x < w; x += 15) { c.beginPath(); c.arc(x, y, 3.6, 0, 7); c.fill(); } }));
  for (const x of [-1, 1]) laptop.add(sheet(0.255, boardD - 0.02, 0.001, new THREE.MeshBasicMaterial({ map: holes, transparent: true, depthWrite: false }), x * 1.587, 0.0008, boardZ));
}

// Trackpad, with the zones drawn on it
const sketch = Object.assign(document.createElement('canvas'), { width: PAD.w, height: PAD.h }), sketchContext = sketch.getContext('2d'), sketchMap = texture(sketch);
laptop.add(sheet(padW + 0.009, padD + 0.009, 0.052, seam, 0, 0.0006, padZ));
const pad = sheet(padW, padD, 0.048, padMetal, 0, 0.0012, padZ); pad.receiveShadow = true; laptop.add(pad);
const zones = sheet(1.56, 0.96, 0.046, new THREE.MeshBasicMaterial({ map: sketchMap, transparent: true, depthWrite: false, toneMapped: false }), 0, 0.0022, padZ);
laptop.add(zones);
{ // The notch for opening the lid
  const notch = texture(surface(512, 64, (c, w, h) => { const g = c.createLinearGradient(0, 0, 0, h); g.addColorStop(0, 'rgba(30,38,44,.75)'); g.addColorStop(1, 'rgba(90,100,108,.35)'); c.fillStyle = g; c.beginPath(); c.roundRect(0, 0, w, h * 2, 30); c.fill(); }));
  laptop.add(sheet(0.6, 0.034, 0.001, new THREE.MeshBasicMaterial({ map: notch, transparent: true, depthWrite: false }), 0, 0.001, D / 2 - 0.026));
}

// ---- Lid --------------------------------------------------------------------------------------

const lid = new THREE.Group(); lid.position.set(0, 0.012, -D / 2 + 0.05); laptop.add(lid);
const hinge = new THREE.Mesh(new THREE.CylinderGeometry(0.034, 0.034, 2.7, 24), black); hinge.rotation.z = Math.PI / 2; hinge.position.set(0, -0.012, -D / 2 + 0.028); laptop.add(hinge);
const LD = 2.44, LZ = LD / 2 - 0.01;
const shell = slab(W, LD, 0.115, [[0, 0.004], [0.004, 0], [0.03, 0], [0.038, 0.004], [0.042, 0.016]], metal); shell.position.z = LZ; lid.add(shell);

const flat = (w, h, r, material, y, z) => { const m = sheet(w, h, r, material, 0, y, z); m.rotation.x = Math.PI / 2; return m; };
lid.add(flat(W - 0.022, LD - 0.022, 0.105, new THREE.MeshPhysicalMaterial({ color: '#020203', roughness: 0.16, specularIntensity: 0.55, envMapIntensity: 0.6 }), -0.0012, LZ));
const view = Object.assign(document.createElement('canvas'), { width: SCREEN.w, height: SCREEN.h }), viewContext = view.getContext('2d'), viewMap = texture(view);
const display = new THREE.MeshPhysicalMaterial({ color: '#000', roughness: 0.18, emissive: '#fff', emissiveMap: viewMap, envMapIntensity: 0.35, specularIntensity: 0.6 });
lid.add(flat(3.446, 2.228, 0.035, display, -0.0026, LZ + 0.028));

// The screen's own light on the keyboard
const spill = sheet(W - 0.03, D * 0.8, 0.1, new THREE.MeshBasicMaterial({
  map: texture(surface(256, 256, (c, w, h) => { const g = c.createRadialGradient(w / 2, 0, 10, w / 2, 0, h * 0.95); g.addColorStop(0, '#8f6fd0'); g.addColorStop(1, '#000'); c.fillStyle = g; c.fillRect(0, 0, w, h); })),
  transparent: true, blending: THREE.AdditiveBlending, depthWrite: false, toneMapped: false }), 0, 0.0075, -D * 0.1);
laptop.add(spill);

// ---- Finger -----------------------------------------------------------------------------------

const finger = new THREE.Group();
{
  // The silhouette of a finger, turned on a lathe and flattened a little.
  const profile = [[0.0001, 0], [0.026, 0.004], [0.047, 0.017], [0.063, 0.04], [0.071, 0.07], [0.074, 0.11], [0.073, 0.17], [0.076, 0.25], [0.083, 0.34], [0.081, 0.44], [0.083, 0.58], [0.092, 0.7], [0.09, 0.85], [0.096, 1.05], [0.1, 1.3]].map(([x, y]) => new THREE.Vector2(x, y));
  const geometry = new THREE.LatheGeometry(new THREE.SplineCurve(profile).getPoints(90), 56);
  const fade = surface(4, 256, (c, w, h) => { const g = c.createLinearGradient(0, 0, 0, h); g.addColorStop(0, '#000'); g.addColorStop(0.16, '#fff'); g.addColorStop(1, '#fff'); c.fillStyle = g; c.fillRect(0, 0, w, h); });
  const skin = new THREE.MeshPhysicalMaterial({ color: '#e2a688', roughness: 0.55, sheen: 0.6, sheenColor: '#ff9d7a', sheenRoughness: 0.5, transparent: true, alphaMap: new THREE.CanvasTexture(fade), side: THREE.FrontSide });
  const body = new THREE.Mesh(geometry, skin); body.scale.set(1, 1, 0.88); body.castShadow = true; body.name = 'body'; body.renderOrder = 5;
  finger.add(body); finger.rotation.order = 'YXZ'; laptop.add(finger);
}
const fingerBody = finger.getObjectByName('body');

// ---- Drawing one moment -----------------------------------------------------------------------

let orbit = { yaw: 0, pitch: 0 };
const probe = new THREE.PerspectiveCamera(camera.fov, 1, 0.1, 60);
/** Finds the camera distance that keeps the screen and the trackpad (or the whole laptop) in view. */
function frameLaptop(direction, wide) {
  const back = -Math.cos((70 * Math.PI) / 180) * LD - D / 2, top = Math.sin((70 * Math.PI) / 180) * LD, points = [];
  for (const x of [-1, 1]) {
    points.push([x * W / 2, top, back], [x * W / 2, 0, -D / 2], [x * mix(1.2, W / 2, wide), mix(0, -0.16, wide), D / 2]);
  }
  const target = new THREE.Vector3(0, 0.5, -0.2), away = new THREE.Vector3(...direction).normalize(), v = new THREE.Vector3();
  const tan = Math.tan((camera.fov * Math.PI) / 360); let radius = 6;
  probe.aspect = camera.aspect; probe.updateProjectionMatrix();
  for (let i = 0; i < 9; i++) {
    probe.position.copy(target).addScaledVector(away, radius); probe.lookAt(target); probe.updateMatrixWorld();
    let l = 9, r = -9, b = 9, t = -9;
    for (const p of points) { v.set(...p).project(probe); l = Math.min(l, v.x); r = Math.max(r, v.x); b = Math.min(b, v.y); t = Math.max(t, v.y); }
    target.addScaledVector(v.setFromMatrixColumn(probe.matrixWorld, 0), ((l + r) / 2) * radius * tan * probe.aspect);
    target.addScaledVector(v.setFromMatrixColumn(probe.matrixWorld, 1), ((b + t) / 2) * radius * tan);
    radius *= Math.max(r - l, t - b) / 2 / 0.92;
  }
  return { target, radius };
}
function pose(s) {
  const angle = (s.open * 110 * Math.PI) / 180;
  lid.rotation.x = -angle;
  drawScreen(viewContext, { ...s, dim: Math.max(s.dim, 0) }); viewMap.needsUpdate = true;
  drawPad(sketchContext, s); sketchMap.needsUpdate = true;
  const light = (1 - s.dim) * s.light;
  display.emissiveIntensity = 0.08 + 0.95 * light * light;
  spill.material.opacity = 0.2 * light * s.open;

  const f = s.finger; finger.visible = Boolean(f && f.show > 0.01);
  if (finger.visible) {
    finger.position.set((f.x - 78) / 100, 0.05 + f.lift * 0.17, padZ + 0.48 - f.y / 100 + 0.02 + f.lift * 0.08);
    finger.rotation.set(1.24 - f.lift * 0.08, f.lean, 0);
    fingerBody.material.opacity = f.show; fingerBody.castShadow = f.show > 0.6;
  }

  const { target, radius } = frameLaptop(s.camera, s.wide);
  const ball = new THREE.Spherical().setFromVector3(new THREE.Vector3(...s.camera));
  ball.radius = radius; ball.theta += orbit.yaw; ball.phi = clamp(ball.phi + orbit.pitch, 0.25, 1.5);
  camera.position.setFromSpherical(ball).add(target); camera.lookAt(target);
}
/** Fits the laptop into the part of the picture that the text leaves free: { x, y, w, h }. */
function resize(width, height, ratio, area) {
  renderer.setPixelRatio(ratio); renderer.setSize(width, height, false);
  camera.aspect = area.w / area.h;
  camera.setViewOffset(area.w, area.h, -area.x, -area.y, width, height);
}
function render(time) { const s = story(time); pose(s); renderer.render(scene, camera); return s; }

// ---- Page -------------------------------------------------------------------------------------

const $ = id => document.getElementById(id);
await Promise.race([document.fonts.ready, new Promise(r => setTimeout(r, 2500))]);

if (FILM) { // render.swift asks for single frames
  document.querySelectorAll('header,footer').forEach(e => e.remove());
  const out = document.createElement('canvas'), c = out.getContext('2d');
  function wrap(c, text, x, y, width, line) {
    let row = '';
    for (const word of text.split(' ')) {
      if (row && c.measureText(`${row} ${word}`).width > width) { c.fillText(row, x, y); y += line; row = word; } else row = row ? `${row} ${word}` : word;
    }
    c.fillText(row, x, y); return y + line;
  }
  window.frame = (time, width, height, captions = true) => {
    if (out.width !== width || out.height !== height) { out.width = width; out.height = height; }
    resize(width, height, 1, captions ? { x: width * 0.22, y: 0, w: width * 0.78, h: height } : { x: 0, y: 0, w: width, h: height });
    const s = render(time);
    c.globalAlpha = 1; c.drawImage(canvas, 0, 0);
    if (captions) {
      const u = height / 1080, alpha = Math.min(ramp(s.local, 0.15, 0.55), 1 - ramp(s.local, s.chapter.length - 0.3, s.chapter.length - 0.05));
      c.globalAlpha = alpha; c.fillStyle = '#06222e'; c.textAlign = 'left'; c.textBaseline = 'alphabetic';
      c.font = `600 ${54 * u}px Outfit,Inter,sans-serif`;       let y = wrap(c, s.chapter.title, 84 * u, 380 * u, 430 * u, 60 * u);
      c.font = `500 ${28 * u}px Inter,sans-serif`; wrap(c, s.chapter.text, 86 * u, y + 2 * u, 390 * u, 41 * u);
      c.globalAlpha = 1;
    }
    return out.toDataURL('image/jpeg', 0.95).split(',')[1];
  };
  window.filmLength = LENGTH; window.ready = true;
} else {
  const still = matchMedia('(prefers-reduced-motion: reduce)').matches;
  let time = still ? CHAPTERS[1].at + 2.6 : 0, playing = !still, last = performance.now(), shown = -1, solo = null;
  const nav = document.querySelector('nav');
  const buttons = CHAPTERS.map((chapter, i) => {
    if (chapter.id === 'intro' || chapter.id === 'end') return null;
    const b = Object.assign(document.createElement('button'), { type: 'button', textContent: chapter.name, id: `go-${chapter.id}` });
    b.onclick = () => go(i); nav.append(b); return b;
  });
  function setPlaying(on) { playing = on; $('play').textContent = on ? 'Pause' : 'Resume'; }
  function go(i) {
    const chapter = CHAPTERS[i];
    orbit = { yaw: 0, pitch: 0 };
    if (still) { time = chapter.at + Math.min(2.6, chapter.length - 1); setPlaying(false); } else { time = chapter.at; setPlaying(true); }
  }
  $('play').onclick = () => setPlaying(!playing);
  setPlaying(playing);

  // Drag to look around, click a zone to play its gesture
  const ray = new THREE.Raycaster(), order = ['mute', 'mute', 'play', 'screenshot', 'windows', 'recent'];
  function zoneAt(e) {
    ray.setFromCamera(new THREE.Vector2((e.clientX / innerWidth) * 2 - 1, 1 - (e.clientY / innerHeight) * 2), camera);
    const hit = ray.intersectObject(zones)[0]; if (!hit) return null;
    const x = hit.uv.x * 156, y = hit.uv.y * 96;
    return y > 96 - ZONES.top ? order[Math.min(5, Math.floor(x / 26))] : x < ZONES.side ? 'brightness' : x > 156 - ZONES.side ? 'volume' : null;
  }
  let drag = null;
  canvas.addEventListener('pointerdown', e => { drag = { x: e.clientX, y: e.clientY, ...orbit, moved: false }; canvas.setPointerCapture(e.pointerId); });
  canvas.addEventListener('pointermove', e => {
    if (!drag) return canvas.classList.toggle('zone', Boolean(zoneAt(e)));
    const dx = e.clientX - drag.x, dy = e.clientY - drag.y;
    if (Math.hypot(dx, dy) > 5) drag.moved = true;
    if (drag.moved) orbit = { yaw: drag.yaw - dx * 0.006, pitch: clamp(drag.pitch - dy * 0.004, -0.9, 0.6) };
  });
  canvas.addEventListener('pointerup', e => {
    const zone = drag && !drag.moved && zoneAt(e); drag = null;
    if (zone) go(CHAPTERS.findIndex(c => c.id === zone));
  });
  canvas.addEventListener('pointercancel', () => { drag = null; });
  function layout() {
    const wide = innerWidth > 900 && innerWidth / innerHeight > 1.25;
    document.body.classList.toggle('wide', wide);
    const below = innerHeight - document.querySelector('footer').getBoundingClientRect().top, top = document.querySelector('header').getBoundingClientRect().bottom;
    const area = wide ? { x: innerWidth * 0.23, y: 0, w: innerWidth * 0.77, h: innerHeight - below * 0.7 } : { x: 0, y: top, w: innerWidth, h: Math.max(innerHeight - top - below, 160) };
    resize(innerWidth, innerHeight, Math.min(devicePixelRatio, 2), area);
  }
  addEventListener('resize', layout);
  layout();

  renderer.setAnimationLoop(now => {
    const dt = Math.min((now - last) / 1000, 0.1); last = now;
    if (playing) time = (time + dt) % LENGTH;
    const s = render(time);
    if (s.index !== shown) {
      shown = s.index; $('title').textContent = s.chapter.title; $('text').textContent = s.chapter.text;
      buttons.forEach((b, i) => b && b.setAttribute('aria-pressed', i === shown));
      const b = buttons[shown]; if (b) nav.scrollTo({ left: b.offsetLeft - nav.clientWidth / 2 + b.offsetWidth / 2, behavior: still ? 'auto' : 'smooth' });
    }
  });
}
