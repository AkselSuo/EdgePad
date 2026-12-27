// A space black 16-inch MacBook Pro. One unit is 100 mm.
import * as THREE from 'three';
import { mergeGeometries } from 'three/addons/utils/BufferGeometryUtils.js';

export const W = 3.557, D = 2.481, PAD_Z = D / 2 - 0.075 - 0.5;
const LD = 2.44, LZ = LD / 2 - 0.01, SHARP = 2.5; // the lid's depth and middle; canvas pixels to a screen pixel
export const SPX = 3.446 / SCREEN.w; // one pixel of the laptop's screen
/** Where a pixel of the screen is on the lid, and in the scene when the lid is open by so many degrees. */
export const onLid = (x, y, lift = 0) => [(x - SCREEN.w / 2) * SPX, -0.0024 - lift, LZ + 0.028 + (SCREEN.h / 2 - y) * SPX];
export const onScreen = (px, py, degrees, lift = 0) => { const [x, y, z] = onLid(px, py, lift), a = degrees * Math.PI / 180; return [x, 0.012 + y * Math.cos(a) + z * Math.sin(a), -D / 2 + 0.05 - y * Math.sin(a) + z * Math.cos(a)]; };
export function texture(source, color = true) {
  const t = new THREE.CanvasTexture(source); t.anisotropy = 16;
  if (color) t.colorSpace = THREE.SRGBColorSpace;
  return t;
}
/** The outline of a rounded rectangle, with its normals. Like Apple's, the corners ease in and out of the bend instead of being plain circles. */
export function outline(w, h, r, inset = 0, n = 28) {
  const e = Math.min(r * 1.28, w / 2, h / 2), q = -Math.LN2 / Math.log(1 - (0.292893 * Math.min(r, e)) / e), points = [];
  [[1, -1, 0, -1], [1, 1, 1, 0], [-1, 1, 0, 1], [-1, -1, -1, 0]].forEach(([sx, sy, ca, sa]) => {
    for (let i = 0; i <= n; i++) {
      const a = (i / n) * Math.PI / 2, x = Math.pow(Math.max(Math.cos(a), 0), 2 / q), y = Math.pow(Math.sin(a), 2 / q), u = Math.pow(x, q - 1), v = Math.pow(y, q - 1), l = Math.hypot(u, v), nx = (u * ca - v * sa) / l, ny = (u * sa + v * ca) / l;
      points.push([sx * (w / 2 - e) + (x * ca - y * sa) * e - nx * inset, sy * (h / 2 - e) + (x * sa + y * ca) * e - ny * inset, nx, ny]);
    }
  });
  return points;
}
export const rounded = (w, h, r, x = 0, y = 0, Type = THREE.Shape, inset = 0) => new Type().setFromPoints(outline(w, h, r, inset).map(p => new THREE.Vector2(p[0] + x, p[1] + y)));
/** The side of a slab from bottom to top with both edges rolled over: [height, inset, normal out, normal up]. A roll is [how far in, how far up]. */
const roll = (bottom, [bi, bu], top, [ti, tu], n = 10) => [...Array(n + 1).keys()].map(k => { const a = (1 - k / n) * Math.PI / 2, c = Math.cos(a), s = Math.sin(a), l = Math.hypot(c / bi, s / bu); return [bottom + bu * (1 - s), bi * (1 - c), c / bi / l, -s / bu / l]; })
  .concat([...Array(n + 1).keys()].map(k => { const a = (k / n) * Math.PI / 2, c = Math.cos(a), s = Math.sin(a), l = Math.hypot(c / ti, s / tu); return [top - tu * (1 - s), ti * (1 - c), c / ti / l, s / tu / l]; }));
/** The walls of such a slab, smooth all the way round. */
function walls(w, h, r, profile) {
  const g = new THREE.BufferGeometry(), position = [], normal = [], uv = [], index = [], count = outline(w, h, r).length + 1;
  for (const [y, inset, out, up] of profile) { const ring = outline(w, h, r, inset); let run = 0; [...ring, ring[0]].forEach((p, j) => { if (j) run += Math.hypot(p[0] - ring[j - 1][0], p[1] - ring[j - 1][1]); position.push(p[0], y, -p[1]); normal.push(p[2] * out, up, -p[3] * out); uv.push(run, y); }); }
  for (let i = 0; i + 1 < profile.length; i++) for (let j = 0; j + 1 < count; j++) { const a = i * count + j, b = a + 1; index.push(a, b, a + count, b, b + count, a + count); }
  g.setAttribute('position', new THREE.Float32BufferAttribute(position, 3)); g.setAttribute('normal', new THREE.Float32BufferAttribute(normal, 3)); g.setAttribute('uv', new THREE.Float32BufferAttribute(uv, 2)); g.setIndex(index); return g;
}
/** A flat slab with softened edges. */
export function slab(w, h, r, profile, material, holes = [], topMaterial = material) {
  const group = new THREE.Group(); group.add(new THREE.Mesh(walls(w, h, r, profile), material));
  [0, profile.length - 1].forEach(i => {
    const shape = rounded(w, h, r, 0, 0, THREE.Shape, profile[i][1]); if (i) shape.holes = holes;
    const cap = new THREE.Mesh(new THREE.ShapeGeometry(shape), i ? topMaterial : material);
    cap.rotation.x = i ? -Math.PI / 2 : Math.PI / 2; cap.position.y = profile[i][0]; if (i) cap.name = 'top'; group.add(cap);
  });
  group.traverse(o => { if (o.isMesh) o.castShadow = o.receiveShadow = true; });
  return group;
}
/** A flat rounded sheet whose texture fills it. */
export function sheet(w, h, r, material, x = 0, y = 0, z = 0) {
  const g = new THREE.ShapeGeometry(rounded(w, h, r)), p = g.attributes.position, uv = g.attributes.uv;
  for (let i = 0; i < p.count; i++) uv.setXY(i, p.getX(i) / w + 0.5, p.getY(i) / h + 0.5);
  const m = new THREE.Mesh(g, material); m.rotation.x = -Math.PI / 2; m.position.set(x, y, z); return m;
}

// ---- Surfaces ----------------------------------------------------------------------------------

function random(seed) { return () => (seed = (seed * 16807) % 2147483647) / 2147483647; }
/** Anodised aluminium up close is a field of tiny pits: a normal map made from noise. */
function pits(size, strength) {
  const next = random(11), height = new Float32Array(size * size).map(next), at = (x, y) => height[((y + size) % size) * size + ((x + size) % size)];
  return surface(size, size, c => {
    const d = c.createImageData(size, size);
    for (let y = 0; y < size; y++) for (let x = 0; x < size; x++) {
      const i = (y * size + x) * 4;
      d.data[i] = 128 + (at(x - 1, y) - at(x + 1, y)) * strength; d.data[i + 1] = 128 + (at(x, y - 1) - at(x, y + 1)) * strength; d.data[i + 2] = 255; d.data[i + 3] = 255;
    }
    c.putImageData(d, 0, 0);
  });
}
/** Faint smudges, as a roughness map: nothing that is used is evenly clean. */
function smudges(size, low, high) {
  const next = random(23), grid = Array.from({ length: 3 }, (_, o) => Array.from({ length: 34 * 34 }, next));
  const noise = (g, x, y) => { const i = Math.floor(x), j = Math.floor(y), s = v => v * v * (3 - 2 * v), u = s(x - i), v = s(y - j), q = (a, b) => g[(b % 32) * 34 + (a % 32)]; return (q(i, j) * (1 - u) + q(i + 1, j) * u) * (1 - v) + (q(i, j + 1) * (1 - u) + q(i + 1, j + 1) * u) * v; };
  return surface(size, size, c => {
    const d = c.createImageData(size, size);
    for (let y = 0; y < size; y++) for (let x = 0; x < size; x++) {
      const n = noise(grid[0], (x / size) * 4, (y / size) * 4) * 0.5 + noise(grid[1], (x / size) * 12, (y / size) * 8) * 0.32 + noise(grid[2], (x / size) * 30, (y / size) * 30) * 0.18;
      const i = (y * size + x) * 4, v = 255 * (low + (high - low) * n); d.data[i] = d.data[i + 1] = d.data[i + 2] = v; d.data[i + 3] = 255;
    }
    c.putImageData(d, 0, 0);
  });
}
const wrap = (t, n) => { t.wrapS = t.wrapT = THREE.RepeatWrapping; t.repeat.set(n, n); return t; };
const pitMap = wrap(texture(pits(512, 150), false), 7), wear = wrap(texture(smudges(512, 0.95, 1.05), false), 0.6);
export const metal = new THREE.MeshPhysicalMaterial({ color: '#58595d', metalness: 1, roughness: 0.42, normalMap: pitMap, normalScale: new THREE.Vector2(0.32, 0.32), roughnessMap: wear, side: THREE.DoubleSide });
export const edge = new THREE.MeshPhysicalMaterial({ color: '#8d8f96', metalness: 1, roughness: 0.24 });
/** Glass over a display shows the room, but not the sharp glint of a single lamp. */
export const noGlint = m => { m.onBeforeCompile = s => { s.fragmentShader = s.fragmentShader.replace('#include <lights_fragment_end>', '#include <lights_fragment_end>\nreflectedLight.directSpecular *= 0.0; reflectedLight.directDiffuse *= 0.0;'); }; return m; };
export const black = new THREE.MeshStandardMaterial({ color: '#050506', roughness: 0.7, side: THREE.DoubleSide });
const keycap = new THREE.MeshPhysicalMaterial({ color: '#0b0b0d', roughness: 0.52, normalMap: wrap(texture(pits(256, 90), false), 5), normalScale: new THREE.Vector2(0.12, 0.12), sheen: 0.2, sheenRoughness: 0.6 });
/** The keyboard's own light. It escapes from under the keys, so it is strongest at the foot of each one. */
export const backlight = { value: 0 };
keycap.onBeforeCompile = s => {
  s.uniforms.backlight = backlight; s.vertexShader = 'varying float foot;\n' + s.vertexShader.replace('#include <begin_vertex>', '#include <begin_vertex>\nfoot = position.y;');
  s.fragmentShader = 'varying float foot; uniform float backlight;\n' + s.fragmentShader.replace('#include <emissivemap_fragment>', '#include <emissivemap_fragment>\n{ float k = 1. - smoothstep(-.01, .0085, foot); totalEmissiveRadiance += vec3(.80, .87, 1.) * backlight * .20 * k * k; }');
};
export const padGlass = new THREE.MeshPhysicalMaterial({ color: '#2c2d31', metalness: 0.55, roughness: 0.36, roughnessMap: wrap(texture(smudges(512, 0.93, 1.06), false), 0.9), clearcoat: 0.25, clearcoatRoughness: 0.3 });

const TWO = { '`': '~', 1: '!', 2: '@', 3: '#', 4: '$', 5: '%', 6: '^', 7: '&', 8: '*', 9: '(', 0: ')', '-': '_', '=': '+', '[': '{', ']': '}', '\\': '|', ';': ':', "'": '"', ',': '<', '.': '>', '/': '?' };
const TOP = ['dim', 'bright', 'mission', 'search', 'mic', 'moon', 'back', 'play', 'next', 'mute', 'quiet', 'loud']; // what F1 to F12 do
const ROWS = [
  [['esc', 1.5], ...TOP.map((_, i) => [`F${i + 1}`, 1]), ['', 1]],
  [...'`1234567890-='].map(k => [k, 1]).concat([['delete', 1.5]]),
  [['tab', 1.5], ...[...'QWERTYUIOP[]\\'].map(k => [k, 1])],
  [['caps lock', 1.75], ...[..."ASDFGHJKL;'"].map(k => [k, 1]), ['return', 1.75]],
  [['shift', 2.25], ...[...'ZXCVBNM,./'].map(k => [k, 1]), ['shift', 2.25]],
  [['fn', 1], ['control', 1], ['option', 1], ['command', 1.25], ['', 5], ['command', 1.25], ['option', 1], ['left', 1], ['up', 1], ['right', 1]],
];

export function buildLaptop() {
  const root = new THREE.Group(), PITCH = 0.1905, boardW = 14.5 * PITCH + 0.03, boardD = 6 * PITCH + 0.03, boardZ = -0.475, LIP = 0.004;
  // Body, with real openings for the keyboard and the trackpad
  root.add(slab(W, D, 0.115,
    roll(-0.155, [0.075, 0.068], 0, [0.013, 0.012], 14), metal,
    [rounded(boardW, boardD, 0.045, 0, -boardZ, THREE.Path, -LIP), rounded(1.61, 1.01, 0.053, 0, -PAD_Z, THREE.Path, -LIP)]));
  const well = sheet(boardW + 0.02, boardD + 0.02, 0.045, new THREE.MeshStandardMaterial({ color: '#030304', roughness: 0.9, emissive: '#d9e1ff', emissiveIntensity: 0 }), 0, -0.017, boardZ); well.receiveShadow = true; root.add(well);
  const rim = (w, h, r, z, depth, light = 0) => { // an opening's edge rolls over too, and catches the light
    const lip = [...Array(9).keys()].map(k => { const a = (k / 8) * Math.PI / 2; return [-LIP * (1 - Math.cos(a)), -LIP * (1 - Math.sin(a)), -Math.sin(a), Math.cos(a)]; });
    const m = new THREE.Mesh(walls(w, h, r, [...lip, [-depth, 0, -1, 0]]), new THREE.MeshStandardMaterial({ color: '#6b6d74', metalness: 1, roughness: 0.36, side: THREE.DoubleSide, emissive: '#dfe5ff', emissiveIntensity: 0 })); m.position.z = z; root.add(m); return m.material;
  };
  const boardRim = rim(boardW, boardD, 0.045, boardZ, 0.017); rim(1.61, 1.01, 0.053, PAD_Z, 0.02);
  root.add(sheet(1.64, 1.04, 0.05, black, 0, -0.02, PAD_Z));
  const pad = slab(1.6, 1, 0.048, roll(-0.02, [0.0005, 0.0005], -0.0004, [0.0034, 0.0028], 8), edge, [], padGlass); pad.position.z = PAD_Z; root.add(pad);

  // Keys and legends
  const U = 240, legends = surface(3480, 1440, c => { c.fillStyle = '#fff'; c.textBaseline = 'middle'; }), c = legends.getContext('2d'), sizes = new Map();
  const place = (w, d, x, z) => { const id = `${w},${d}`; if (!sizes.has(id)) sizes.set(id, []); sizes.get(id).push([x, z]); };
  ROWS.forEach((row, r) => { let u = 0; for (const [name, width] of row) {
    const x = (u + width / 2 - 7.25) * PITCH, z = boardZ + (r - 2.5) * PITCH, cx = (u + width / 2) * U, cy = (r + 0.5) * U;
    if (name === 'up') { place(1, 0.47, x, z - PITCH * 0.235); place(1, 0.47, x, z + PITCH * 0.235); } else if (r === 5 && (name === 'left' || name === 'right')) place(1, 0.47, x, z + PITCH * 0.235); else place(width, 1, x, z);
    // The legends, set the way they are on the real keys: the system's typeface and its own symbols
    const say = (t, x, y, size, align = 'center', weight = 500) => { c.font = `${weight} ${size}px -apple-system,system-ui,sans-serif`; c.textAlign = align; c.fillText(t, x, y); }, draw = (name, x, y, size) => { const m = ART[name], k = size / 180; c.drawImage(m, x - m.width * k / 2, y - m.height * k / 2, m.width * k, m.height * k); };
    const left = u * U + 40, right = (u + width) * U - 40, late = u > 7;
    if (name === 'up') { draw('up', cx, cy - 56, 28); draw('down', cx, cy + 57, 28); }
    else if (r === 5 && (name === 'left' || name === 'right')) draw(name, cx, cy + 57, 28);
    else if (name === 'fn') { say('fn', right, cy - 48, 34, 'right'); draw('globe', left + 16, cy + 50, 36); }
    else if (r === 5 && name) { draw(name, late ? left + 18 : right - 18, cy - 48, 36); say(name, cx, cy + 54, 32); }
    else if (r === 0 && name[0] === 'F') { draw(TOP[+name.slice(1) - 1], cx, cy - 16, 44); say(name, cx, cy + 58, 27); }
    else if (name.length > 1) { say(name, late ? right : left, cy + 56, 35, late ? 'right' : 'left'); if (name === 'caps lock') { c.globalAlpha = 0.3; c.beginPath(); c.arc(left + 6, cy - 52, 6, 0, 7); c.fill(); c.globalAlpha = 1; } }
    else if (TWO[name]) { say(TWO[name], cx, cy - 38, 54); say(name, cx, cy + 38, 54); }
    else if (name) say(name, cx, cy + 4, 74);
    u += width;
  } });
  const cap = (w, d) => { const side = roll(-0.01, [0.001, 0.001], 0.01, [0.0062, 0.005], 8), top = new THREE.ShapeGeometry(rounded(w, d, 0.0175, 0, 0, THREE.Shape, side.at(-1)[1])); top.rotateX(-Math.PI / 2); top.translate(0, 0.01, 0); return mergeGeometries([walls(w, d, 0.0175, side), top]); };
  for (const [id, list] of sizes) {
    const [w, d] = id.split(',').map(Number), mesh = new THREE.InstancedMesh(cap(w * PITCH - 0.027, d * PITCH - (d < 1 ? 0.013 : 0.027)), keycap, list.length);
    list.forEach(([x, z], i) => mesh.setMatrixAt(i, new THREE.Matrix4().makeTranslation(x, -0.0065, z))); mesh.castShadow = mesh.receiveShadow = true; root.add(mesh);
  }
  // Under the keys it is dark, except right around each one, where the light gets out
  const K = 800, wellW = boardW + 0.02, wellD = boardD + 0.02; well.material.emissiveMap = texture(surface(Math.round(wellW * K), Math.round(wellD * K), (c, w, h) => {
    c.fillStyle = '#060606'; c.fillRect(0, 0, w, h); c.shadowColor = '#fff'; c.shadowBlur = 15; c.shadowOffsetX = 5000; c.fillStyle = '#fff';
    for (const [id, list] of sizes) { const [kw, kd] = id.split(',').map(Number), a = (kw * PITCH - 0.027) * K, b = (kd * PITCH - (kd < 1 ? 0.013 : 0.027)) * K; for (const [x, z] of list) c.fillRect((x + wellW / 2) * K - a / 2 - 5000, (z - boardZ + wellD / 2) * K - b / 2, a, b); }
  }));
  const glow = new THREE.MeshBasicMaterial({ map: texture(legends), transparent: true, depthWrite: false }); glow.color.setScalar(0.75);
  root.add(sheet(14.5 * PITCH, 6 * PITCH, 0.001, glow, 0, 0.0042, boardZ));

  // Speakers and ports
  const holes = texture(surface(512, 2200, (c, w, h) => { for (let y = 12; y < h; y += 21) for (let x = 12; x < w; x += 21) { c.fillStyle = '#000'; c.beginPath(); c.arc(x, y, 5.6, 0, 7); c.fill(); c.strokeStyle = 'rgba(190,195,210,.16)'; c.lineWidth = 1.5; c.beginPath(); c.arc(x, y, 6, 0.4, 2.6); c.stroke(); } }));
  for (const x of [-1, 1]) root.add(sheet(0.255, boardD - 0.02, 0.001, new THREE.MeshBasicMaterial({ map: holes, transparent: true, depthWrite: false }), x * 1.587, 0.0007, boardZ));
  const port = (side, z, w, h) => { for (const [grow, material, out] of [[0.008, edge, 0.0006], [0, black, 0.0012]]) { const m = new THREE.Mesh(new THREE.ShapeGeometry(rounded(w + grow, h + grow, (h + grow) / 2 - 0.0005), 10), material); m.rotation.y = side * Math.PI / 2; m.position.set(side * (W / 2 + out), -0.043, z); root.add(m); } };
  port(-1, -0.98, 0.15, 0.034); port(-1, -0.76, 0.09, 0.032); port(-1, -0.56, 0.09, 0.032); port(-1, -0.38, 0.037, 0.037);
  port(1, -0.98, 0.15, 0.046); port(1, -0.74, 0.09, 0.032); port(1, -0.46, 0.25, 0.024);
  const lip = texture(surface(512, 64, (c, w, h) => { const g = c.createLinearGradient(0, 0, 0, h); g.addColorStop(0, 'rgba(0,0,0,.85)'); g.addColorStop(1, 'rgba(60,62,70,.5)'); c.fillStyle = g; c.beginPath(); c.roundRect(0, 0, w, h * 2, 30); c.fill(); }));
  root.add(sheet(0.6, 0.03, 0.001, new THREE.MeshBasicMaterial({ map: lip, transparent: true, depthWrite: false }), 0, 0.0008, D / 2 - 0.026));

  // Lid
  const lid = new THREE.Group(), lidMetal = metal.clone(), bezel = noGlint(new THREE.MeshPhysicalMaterial({ color: '#010101', roughness: 0.08 })); lid.position.set(0, 0.012, -D / 2 + 0.05); root.add(lid);
  const hinge = new THREE.Mesh(new THREE.CylinderGeometry(0.034, 0.034, 2.7, 32), black); hinge.rotation.z = Math.PI / 2; hinge.position.set(0, -0.012, -D / 2 + 0.028); root.add(hinge);
  const shell = slab(W, LD, 0.115, roll(0, [0.004, 0.004], 0.042, [0.021, 0.02], 12), lidMetal); shell.position.z = LZ; lid.add(shell);
  // The logo is polished into the lid. It is the right way up for whoever sits opposite.
  const mark = texture(surface(1024, 1024, (c, w) => { c.fillStyle = '#000'; c.fillRect(0, 0, w, w); const m = ART.apple, k = 980 / m.height; c.imageSmoothingQuality = 'high'; c.drawImage(m, (w - m.width * k) / 2, 22, m.width * k, 980); }), false);
  const logo = sheet(0.42, 0.42, 0.001, new THREE.MeshPhysicalMaterial({ color: '#8b8d95', metalness: 1, roughness: 0.15, alphaMap: mark, transparent: true, depthWrite: false }), 0, 0.0425, LZ); logo.rotation.z = Math.PI; lid.add(logo);
  const face = (w, h, r, material, y, z) => { const m = sheet(w, h, r, material, 0, y, z); m.rotation.x = Math.PI / 2; lid.add(m); return m; };
  face(W - 0.02, LD - 0.02, 0.106, bezel, -0.0012, LZ);
  const view = Object.assign(document.createElement('canvas'), { width: SCREEN.w * SHARP, height: SCREEN.h * SHARP }), viewMap = texture(view);
  const display = noGlint(new THREE.MeshPhysicalMaterial({ color: '#000', roughness: 0.1, emissive: '#fff', emissiveMap: viewMap, envMapIntensity: 0.35 }));
  face(3.446, 2.228, 0.035, display, -0.0024, LZ + 0.028);
  const viewContext = view.getContext('2d'); viewContext.scale(SHARP, SHARP);
  // The panel as a light source on the keyboard
  const lamp = new THREE.RectAreaLight('#b9c3e6', 0, 3.3, 2.1); lamp.position.set(0, -0.01, LZ); lamp.rotation.set(-Math.PI / 2, 0, 0); lid.add(lamp);
  return { root, lid, pad, view, viewContext, viewMap, display, lamp, glow, well, lidMetal, bezel, logo: logo.material, boardRim };
}
