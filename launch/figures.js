// What is laid over the laptop: the light of its zones, the finger, and the screenshot that is dragged across the screen.
import * as THREE from 'three';
import { sheet, texture, PAD_Z, SPX } from './laptop.js';

export const PX = 1.6 / 156; // one millimetre of trackpad
/** The folder's size in points and how much larger it is drawn; where the pictures stick out of it: degrees, x, y. */
export const FOLDER = { w: 168, h: 150, k: 1.75, card: 92, tilts: [[-3, 0, -14], [7, 13, -21], [-10, -13, -23]] };
const NAMES = ['Mute sound', 'Mute mic', 'Play / pause', 'Screenshot', 'Mission Control', 'Recents'];
/** The zones as light: hairlines, icons and, where touched, colour. `glow`, `names` and `fill` (how far up it is lit) map a zone to 0…1. */
export function drawZones(c, { lines = 1, icons = 1, glow = {}, names = {}, fill = {}, hot = {} }) {
  const { w, h, mm } = PAD, side = ZONES.side * mm, top = ZONES.top * mm, cell = w / 6; c.clearRect(0, 0, w, h);
  c.save(); c.beginPath(); c.roundRect(3, 3, w - 6, h - 6, 44); c.clip();
  const zone = (id, x, y, zw, zh, icon) => {
    const g = glow[id] || 0;
    if (g > 0.003) { const f = c.createLinearGradient(x, y, x + zw, y + zh); f.addColorStop(0, '#8b93ff'); f.addColorStop(1, '#5e6ad2'); const lit = zh * (fill[id] ?? 1); c.globalAlpha = g; c.fillStyle = f; c.fillRect(x, y + zh - lit, zw, lit); if (fill[id] != null) { c.globalAlpha = g * 0.16; c.fillRect(x, y, zw, zh - lit); } }
    // `hot` is a key under the finger: lit from inside, with a white rim
    const p = hot[id] || 0; if (p > 0.003) { const f = c.createRadialGradient(x + zw / 2, y + zh / 2, 0, x + zw / 2, y + zh / 2, zw * 0.72); f.addColorStop(0, '#eef0ff'); f.addColorStop(0.45, '#a3aaff'); f.addColorStop(1, '#6f7bff'); c.globalAlpha = p; c.fillStyle = f; c.fillRect(x, y, zw, zh); c.lineWidth = 9; c.strokeStyle = '#fff'; c.beginPath(); c.roundRect(x + 5, y + 5, zw - 10, zh - 10, id === 5 ? [6, 40, 6, 6] : 6); c.stroke(); }
    const ink = `rgb(${255 - 229 * p},${255 - 224 * p},${255 - 155 * p})`; // white, or dark on a lit key
    const k = names[id] || 0; c.globalAlpha = (id in hot ? Math.max(icons, p) : icons) * (0.62 + 0.38 * Math.max(g, p)); drawIcon(c, icon, x + zw / 2, y + zh / 2 - 19 * k, (70 - 8 * k) * (1 + 0.14 * p), ink, 1.6 + 0.5 * p);
    if (k > 0.003) { c.globalAlpha = k * (0.75 + 0.25 * Math.max(g, p)); c.font = '600 28px Inter,sans-serif'; c.letterSpacing = '-0.2px'; c.textAlign = 'center'; c.textBaseline = 'middle'; c.fillStyle = ink; c.fillText(NAMES[id], x + zw / 2, y + zh / 2 + 39 + 10 * (1 - k)); }
  };
  zone('left', 0, top, side, h - top, 'sun'); zone('right', w - side, top, side, h - top, 'speaker'); TOP_ICONS.forEach((icon, i) => zone(i, i * cell, 0, cell, top, icon));
  c.globalAlpha = 0.6 * lines; c.strokeStyle = '#c9cffa'; c.lineWidth = 3; c.beginPath();
  c.moveTo(0, top); c.lineTo(w, top); c.moveTo(side, top); c.lineTo(side, h); c.moveTo(w - side, top); c.lineTo(w - side, h); for (let i = 1; i < 6; i++) { c.moveTo(i * cell, 0); c.lineTo(i * cell, top); } c.stroke();
  c.restore(); c.globalAlpha = 0.6 * lines; c.lineWidth = 3; c.strokeStyle = '#c9cffa'; c.beginPath(); c.roundRect(2, 2, w - 4, h - 4, 46); c.stroke(); c.globalAlpha = 1;
}
/** The trackpad turning into the logo, which is a pad and three bars. `form` 0 is the real zones, 1 the logo; `lit` is how far the light has come round: left edge 0…1, six keys 1…7, right edge 7…8. */
export function drawMark(c, { form = 0, lit = 8, lines = 1, icons = 1, body = 0, glint = -9 }) {
  const { w, h, mm } = PAD, side = ZONES.side * mm, top = ZONES.top * mm, mix = (a, b) => a + (b - a) * form, edge = 116, bar = 138, r = mix(46, 215), start = edge + bar + 78, part = i => Math.min(Math.max(lit - i, 0), 1); c.clearRect(0, 0, w, h);
  if (body > 0) { c.globalAlpha = body; box(c, 2, 2, w - 4, h - 4, r, '#23263c'); }
  c.save(); c.beginPath(); c.roundRect(3, 3, w - 6, h - 6, r); c.clip();
  const g = c.createLinearGradient(0, 0, w, h); g.addColorStop(0, '#a9afff'); g.addColorStop(0.5, '#8089ff'); g.addColorStop(1, '#5e6ad2');
  // The glint is a soft spot of light that follows the bars round: up the left one, along the top, down the right one
  const go = glint < 0 || glint > 3 ? null : glint < 1 ? [edge, h - glint * h] : glint < 2 ? [(glint - 1) * w, edge] : [w - edge, (glint - 2) * h], shine = go && c.createRadialGradient(...go, 0, ...go, 420); if (shine) { shine.addColorStop(0, 'rgba(255,255,255,.85)'); shine.addColorStop(1, 'rgba(255,255,255,0)'); }
  const paint = (x, y, zw, zh, seen) => { if (zw <= 0 || zh <= 0) return; c.save(); c.beginPath(); c.rect(...seen); c.clip(); for (const fill of [g, shine]) if (fill) box(c, x, y, zw, zh, Math.min(form * 90, zw / 2, zh / 2), fill); c.restore(); };
  c.globalAlpha = 1; const x = mix(0, edge), y = mix(top, start), zw = mix(side, bar), zh = mix(h - top, h - edge - start), far = w - x - zw;
  paint(x, y, zw, zh, [x, y + zh * (1 - part(0)), zw, zh]); paint(far, y, zw, zh, [far, y, zw, zh * part(7)]);
  if (lit >= 7) paint(x, x, w - 2 * x, mix(top, bar), [0, 0, w, h]); else for (let i = 0; i < 6; i++) { c.globalAlpha = part(i + 1); paint(i * w / 6, 0, w / 6, top, [i * w / 6, 0, w / 6, top]); }
  if (icons > 0.003) { const icon = (name, x, y, i) => { c.globalAlpha = icons * (0.62 + 0.38 * part(i)); drawIcon(c, name, x, y, 70, '#fff', 1.6); }; icon('sun', side / 2, top + (h - top) / 2, 0); icon('speaker', w - side / 2, top + (h - top) / 2, 7); TOP_ICONS.forEach((n, i) => icon(n, (i + 0.5) * w / 6, top / 2, i + 1)); }
  if (lines > 0.003) { c.globalAlpha = 0.6 * lines; c.strokeStyle = '#c9cffa'; c.lineWidth = 3; c.beginPath(); c.moveTo(0, top); c.lineTo(w, top); c.moveTo(side, top); c.lineTo(side, h); c.moveTo(w - side, top); c.lineTo(w - side, h); for (let i = 1; i < 6; i++) { c.moveTo(i * w / 6, 0); c.lineTo(i * w / 6, top); } c.stroke(); }
  c.restore(); c.globalAlpha = 0.6 * (1 - form); if (form < 1) { c.lineWidth = 3; c.strokeStyle = '#c9cffa'; c.beginPath(); c.roundRect(2, 2, w - 4, h - 4, r - 2); c.stroke(); } c.globalAlpha = 1;
}
const light = map => new THREE.MeshBasicMaterial({ map, transparent: true, depthWrite: false });

export function buildFigures() {
  const zoneCanvas = surface(PAD.w * 2, PAD.h * 2, c => c.scale(2, 2)), zoneMap = texture(zoneCanvas);
  const zoneSheet = sheet(1.6, 1, 0.048, light(zoneMap), 0, 0.0003, PAD_Z); // lies on the laptop's trackpad

  // Where a finger rests: a soft point of light and a ring
  const touch = new THREE.Group(), spot = texture(surface(256, 256, (c, w) => { const g = c.createRadialGradient(w / 2, w / 2, 0, w / 2, w / 2, w / 2); g.addColorStop(0, 'rgba(255,255,255,1)'); g.addColorStop(0.24, 'rgba(235,237,255,.95)'); g.addColorStop(0.32, 'rgba(160,168,255,.4)'); g.addColorStop(1, 'rgba(94,106,210,0)'); c.fillStyle = g; c.fillRect(0, 0, w, w); }));
  const dot = new THREE.Mesh(new THREE.PlaneGeometry(0.24, 0.24), new THREE.MeshBasicMaterial({ map: spot, transparent: true, depthWrite: false, blending: THREE.AdditiveBlending })); dot.rotation.x = -Math.PI / 2; dot.renderOrder = 9;
  const ring = new THREE.Mesh(new THREE.RingGeometry(0.97, 1, 96), new THREE.MeshBasicMaterial({ color: '#b9c0ff', transparent: true, depthWrite: false })); ring.rotation.x = -Math.PI / 2; ring.renderOrder = 9; ring.position.y = 0.001;
  const lamp = new THREE.PointLight('#7c86ff', 0, 2.2, 2); lamp.position.y = 0.09; touch.add(dot, ring, lamp);

  // The dragged screenshot and the pointer float just over the screen, so that they stay sharp while the camera follows
  const float = (w, h, r, map, order) => { const m = sheet(w * SPX, h * SPX, r * SPX, light(map)); m.rotation.x = Math.PI / 2; m.renderOrder = order; return m; };
  const shade = texture(surface(400, 300, (c, w, h) => { c.shadowColor = 'rgba(0,0,0,.75)'; c.shadowBlur = 50; c.shadowOffsetX = 1000; c.fillStyle = '#000'; c.beginPath(); c.roundRect(-1000 + 72, 65, w - 144, h - 130, 20); c.fill(); }));
  const cards = PICKED.map(({ name }, i) => {
    const group = new THREE.Group(), face = float(CARD.w, CARD.h, 18, texture(surface(CARD.w * 5, CARD.h * 5, (c, w, h) => cover(c, ART[name], 0, 0, w, h))), 28 - i * 2), under = float(CARD.w * 400 / 256, CARD.h * 300 / 170, 1, shade, 27 - i * 2); under.position.set(0, 0.001, -14 * SPX);
    const rim = float(CARD.w, CARD.h, 18, texture(surface(CARD.w * 4, CARD.h * 4, (c, w, h) => { c.lineWidth = 24; c.strokeStyle = '#fff'; c.beginPath(); c.roundRect(12, 12, w - 24, h - 24, 62); c.stroke(); })), 28.5 - i * 2); const tick = float(CARD.w, CARD.h, 18, texture(surface(CARD.w * 4, CARD.h * 4, c => { c.scale(4, 4); drawPicked(c, CARD.w / 2, CARD.h / 2, CARD.w, CARD.h, 1); })), 28.6 - i * 2); group.add(under, face, rim, tick); return { group, face, under, rim, tick };
  });
  // The folder they collapse into, drawn as in the app: 168 x 150 points, its back behind the pictures and its front before them
  const layer = (order, draw) => float(FOLDER.w * FOLDER.k, FOLDER.h * FOLDER.k, 1, texture(surface(FOLDER.w * 8, FOLDER.h * 8, c => { c.scale(8, 8); draw(c); })), order), fill = (c, y, h, a, b) => { const g = c.createLinearGradient(0, y, 0, y + h); g.addColorStop(0, a); g.addColorStop(1, b); return g; };
  const back = layer(22, c => { const g = fill(c, 40, 96, '#388feb', '#216ecc'); c.save(); c.shadowColor = 'rgba(0,0,0,.5)'; c.shadowBlur = 90; c.shadowOffsetY = 34; c.fillStyle = g; c.beginPath(); c.roundRect(18, 40, 55.5, 30, 9); c.roundRect(18, 50, 132, 86, 12); c.fill(); c.restore(); });
  const front = layer(30, c => { c.save(); c.shadowColor = 'rgba(0,0,0,.28)'; c.shadowBlur = 30; c.shadowOffsetY = -6; box(c, 15, 74, 138, 62, 13, fill(c, 74, 62, '#78c7ff', '#3d99f5')); c.restore(); c.lineWidth = 1; box(c, 15.5, 74.5, 137, 61, 12.5, null, fill(c, 74, 62, 'rgba(255,255,255,.75)', 'rgba(255,255,255,.05)')); c.shadowColor = 'rgba(0,0,0,.25)'; c.shadowBlur = 8; c.shadowOffsetY = 4; label(c, `${PICKED.length} screenshots`, 84, 105.5, 14, '#fff', 600, 'center'); });
  const arrow = float(64, 64, 1, texture(surface(512, 512, c => { c.scale(8, 8); c.translate(32, 32); c.scale(1.75, 1.75); c.beginPath(); [[0, 0], [0, 17], [4, 13.5], [6.7, 19.5], [9.3, 18.3], [6.7, 12.5], [12, 12.2]].forEach(p => c.lineTo(...p)); c.closePath(); c.shadowColor = 'rgba(0,0,0,.5)'; c.shadowBlur = 24; c.shadowOffsetY = 8; c.fillStyle = '#0b0b0d'; c.fill(); c.shadowColor = 'transparent'; c.lineWidth = 1.5; c.lineJoin = 'round'; c.strokeStyle = '#fff'; c.stroke(); })), 32);
  return { zoneContext: zoneCanvas.getContext('2d'), zoneMap, zoneSheet, touch, dot, ring, lamp, cards, back, front, arrow };
}
