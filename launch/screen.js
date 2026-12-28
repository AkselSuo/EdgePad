// Draws the two flat surfaces of the scene: what the laptop shows, and the zones on its trackpad.
'use strict';
const SCREEN = { w: 1728, h: 1117 };
const PAD = { w: 1560, h: 960, mm: 10 }; // the real sensor is 156 x 96 mm
const ZONES = { side: 13, top: 14 };     // mm, the app's default zone sizes
const HOT = '#7c86ff';

const ICONS = {
  speaker: { fill: 'M3 9v6h4l5 4.5v-15L7 9z', line: 'M15.5 8.7a4.8 4.8 0 0 1 0 6.6M18.2 6a8.6 8.6 0 0 1 0 12' },
  mute: { fill: 'M3 9v6h4l5 4.5v-15L7 9z', line: 'M16 9.5l5 5M21 9.5l-5 5' },
  mic: { fill: 'M12 3a3 3 0 0 0-3 3v5a3 3 0 0 0 6 0V6a3 3 0 0 0-3-3z', line: 'M6 11a6 6 0 0 0 12 0M12 17v3.5M9 20.5h6' },
  micoff: { fill: 'M12 3a3 3 0 0 0-3 3v5a3 3 0 0 0 6 0V6a3 3 0 0 0-3-3z', line: 'M6 11a6 6 0 0 0 12 0M12 17v3.5M9 20.5h6M4.5 3.5l15 17' },
  playpause: { fill: 'M3 6v12l8.5-6zM14 6h2.6v12H14zM18.6 6h2.6v12h-2.6z' },
  play: { fill: 'M7 4.5v15l12-7.5z' },
  pause: { fill: 'M7 5h3.6v14H7zM13.4 5H17v14h-3.6z' },
  area: { line: 'M3.5 8.5V5.5h3M10 5.5h4M17.5 5.5h3v3M20.5 11v2M20.5 15.5v3h-3M14 18.5h-4M6.5 18.5h-3v-3M3.5 13v-2' },
  windows: { fill: 'M3 5h8v6.2H3zM3 13h6v6H3zM13 5h8v8h-8zM11 15h10v4H11z' },
  photos: { line: 'M7.5 5h12.5v10M3.5 8.5h13.5v11H3.5z', fill: 'M5 18l4-5 2.8 3 1.7-1.7L16 18z' },
  sun: { fill: 'M12 7.8a4.2 4.2 0 1 0 0 8.4 4.2 4.2 0 0 0 0-8.4z', line: 'M12 2.5v2.2M12 19.3v2.2M2.5 12h2.2M19.3 12h2.2M5.3 5.3l1.5 1.5M17.2 17.2l1.5 1.5M5.3 18.7l1.5-1.5M17.2 6.8l1.5-1.5' },
  check: { line: 'M6 12.5l4 4 8-9' },
};
for (const icon of Object.values(ICONS)) for (const k of ['fill', 'line']) if (icon[k]) icon[k] = new Path2D(icon[k]);

function drawIcon(c, name, x, y, size, color, width = 1.9) {
  const icon = ICONS[name];
  c.save();
  c.translate(x - size / 2, y - size / 2);
  c.scale(size / 24, size / 24);
  c.fillStyle = c.strokeStyle = color;
  c.lineWidth = width; c.lineCap = c.lineJoin = 'round';
  if (icon.fill) c.fill(icon.fill);
  if (icon.line) c.stroke(icon.line);
  c.restore();
}
function box(c, x, y, w, h, r, fill, stroke) {
  c.beginPath(); c.roundRect(x, y, w, h, r);
  if (fill) { c.fillStyle = fill; c.fill(); }
  if (stroke) { c.strokeStyle = stroke; c.stroke(); }
}
function label(c, text, x, y, size, color, weight = 500, align = 'left') {
  c.font = `${weight} ${size}px Inter,-apple-system,sans-serif`;
  c.textAlign = align; c.textBaseline = 'middle'; c.fillStyle = color;
  c.fillText(text, x, y);
}
function surface(w, h, draw) {
  const el = Object.assign(document.createElement('canvas'), { width: w, height: h });
  draw(el.getContext('2d'), w, h);
  return el;
}

// ---- Pictures -------------------------------------------------------------------------------

const DOCK = ['finder', 'safari', 'messages', 'mail', 'calendar', 'photos', 'music', 'notes', 'slack'];
/** The wallpaper and app icons are this Mac's own, copied into assets/. */
async function loadAssets() {
  await Promise.all(['wallpaper.jpg', ...DOCK.map(n => `${n}.png`), ...['dim', 'bright', 'mission', 'search', 'mic', 'moon', 'back', 'play', 'next', 'mute', 'quiet', 'loud', 'globe', 'command', 'option', 'control', 'left', 'right', 'up', 'down', 'apple'].map(n => `keys/${n}.png`), ...['volume.jpg', 'laptop.jpg', 'taps.jpg', 'showcase.jpg', 'logo.jpg', 'settings.png'].map(n => `shots/${n}`)].map(async file => { const image = new Image(); image.src = `assets/${file}`; await image.decode(); ART[file.split('/').pop().split('.')[0]] = image; }));
  ART.wall = ART.wallpaper; ART.blur = surface(24, 16, (c, w, h) => { c.imageSmoothingQuality = 'high'; c.drawImage(ART.wall, 0, 0, w, h); }); // so small that stretching it blurs it
  makeShots();
}
const ART = {};
/** What the panel holds: real pictures of this project, cut to the shape of a card. */
function makeShots() {
  const cut = (image, x, y, w) => surface(1020, 680, c => { c.imageSmoothingQuality = 'high'; c.drawImage(image, x, y, w, w / 1.5, 0, 0, 1020, 680); });
  // The app's own settings window on the desktop, the way macOS takes a picture of an area
  ART.pick = surface(1530, 1020, (c, w, h) => { c.imageSmoothingQuality = 'high'; c.drawImage(ART.wall, 500, 380, 1700, 1133, 0, 0, w, h); const x = 190, y = 78, W = 1150, k = W / 1120, bar = 56; c.save(); c.shadowColor = 'rgba(0,0,0,.6)'; c.shadowBlur = 110; c.shadowOffsetY = 46; box(c, x, y, W, 1400, 26, '#333334'); c.restore(); c.save(); c.beginPath(); c.roundRect(x, y, W, 1400, 26); c.clip(); c.drawImage(ART.settings, x, y + bar, W, 1556 * k); c.restore();
    ['#ff5f57', '#febc2e', '#28c840'].forEach((color, i) => { c.fillStyle = color; c.beginPath(); c.arc(x + 34 + i * 34, y + 30, 11, 0, 7); c.fill(); }); label(c, 'EdgePad', x + W / 2, y + 31, 24, '#e4e4e6', 700, 'center'); c.lineWidth = 2; box(c, x, y, W, 1400, 26, null, 'rgba(255,255,255,.2)'); });
  Object.assign(ART, { one: cut(ART.volume, 330, 60, 1500), two: cut(ART.laptop, 470, 30, 1430), three: cut(ART.taps, 240, 40, 1560), four: cut(ART.showcase, 400, 20, 1500), six: cut(ART.logo, 330, 85, 1260) });
  ART.five = surface(1020, 680, (c, w, h) => { c.fillStyle = '#1f1f24'; c.fillRect(0, 0, w, h); c.fillStyle = '#2a2a31'; c.fillRect(0, 0, w, 62); ['#ff5f57', '#febc2e', '#28c840'].forEach((color, i) => box(c, 26 + i * 32, 21, 20, 20, 10, color)); label(c, 'Config.swift', w / 2, 32, 24, '#d6d6dc', 600, 'center');
    const P = '#fc5fa3', T = '#5dd8ff', N = '#d0bf69', V = '#ffffff', D = '#6c7986'; [[[P, 'public struct '], [T, 'Config'], [V, ': '], [T, 'Codable'], [V, ' {']], [[V, '  '], [P, 'public var '], [V, 'enabled = '], [P, 'true']], [[V, '  '], [P, 'public var '], [V, 'left = '], [T, 'SlideAction'], [V, '.brightness']], [[V, '  '], [P, 'public var '], [V, 'right = '], [T, 'SlideAction'], [V, '.volume']], [[V, '  '], [P, 'public var '], [V, 'top = [']], [[V, '    '], [T, 'TapAction'], [V, '(.muteSound),']], [[V, '    '], [T, 'TapAction'], [V, '(.playPause),']], [[V, '    '], [T, 'TapAction'], [V, '(.recentScreenshots)']], [[V, '  ]']], [[V, '  '], [P, 'public var '], [V, 'sideWidth = '], [N, '13.0']]].forEach((line, i) => { let x = 96; const y = 112 + i * 55; c.font = '500 31px "JetBrains Mono",monospace'; c.textBaseline = 'middle'; c.textAlign = 'right'; c.fillStyle = D; c.fillText(i + 28, 66, y); c.textAlign = 'left'; for (const [color, t] of line) { c.fillStyle = color; c.fillText(t, x, y); x += c.measureText(t).width; } }); });
}

// ---- The laptop's screen ---------------------------------------------------------------------

// EdgePad's panel of recent screenshots, in the bottom right corner
const SHELF = { x: 1148, y: 297, w: 560, h: 800 };
const SHOTS_BY_DAY = [['Today', ['one', 'five', 'two']], ['Yesterday', ['pick', 'four']], ['Previous 7 Days', ['three', 'six']]];
const CARD = { w: 255, h: 170 }, CARDS = [];
{ let y = SHELF.y + 22; for (const [day, names] of SHOTS_BY_DAY) { CARDS.push({ day, y: y + 16 }); y += 40; names.forEach((name, i) => CARDS.push({ name, x: SHELF.x + 19 + (i % 2) * 267 + CARD.w / 2, y: y + Math.floor(i / 2) * 182 + CARD.h / 2 })); y += Math.ceil(names.length / 2) * 182 + 12; } }
const PICKED = ['pick', 'two', 'four'].map(name => CARDS.find(k => k.name === name)); // the ones that are dragged, the front one first
function cover(c, image, x, y, w, h) { const k = Math.max(w / image.width, h / image.height), sw = w / k, sh = h / k; c.drawImage(image, (image.width - sw) / 2, (image.height - sh) / 2, sw, sh, x, y, w, h); }
/** The outline and tick of a picked picture, whose middle is at x, y. */
function drawPicked(c, x, y, w, h, grown) {
  c.lineWidth = 6; c.strokeStyle = '#2f7bff'; c.beginPath(); c.roundRect(x - w / 2 + 3, y - h / 2 + 3, w - 6, h - 6, 15.5); c.stroke(); c.save(); c.translate(x + w / 2 - 28, y - h / 2 + 28); c.scale(0.5 + 0.5 * grown, 0.5 + 0.5 * grown);
  c.fillStyle = '#2f7bff'; c.beginPath(); c.arc(0, 0, 17, 0, 7); c.fill(); c.lineWidth = 3.4; c.lineCap = c.lineJoin = 'round'; c.strokeStyle = '#fff'; c.beginPath(); c.moveTo(-6.5, 0.5); c.lineTo(-2, 5.5); c.lineTo(6.5, -5); c.stroke(); c.restore();
}
/** open: 0…1, cards: how far each picture has come in, picking: Shift is held, picked: how far each one of PICKED is picked, taken: they have left. */
function drawShelf(c, { open, cards, picking = 0, picked = [], taken = 0 }) {
  const { x, y, w, h } = SHELF, k = 0.84 + 0.16 * open, r = 40; if (open < 0.01) return;
  c.save(); c.globalAlpha = Math.min(1, open * 1.5); c.translate(x + w, y + h); c.scale(k, k); c.translate(-x - w, -y - h);
  const a = c.globalAlpha; c.save(); c.globalAlpha = 1; c.shadowColor = `rgba(0,0,0,${0.5 * a})`; c.shadowBlur = 130; c.shadowOffsetY = 50; box(c, x, y, w, h, r, `rgba(22,24,42,${a})`); c.restore(); // see glass()
  c.save(); c.beginPath(); c.roundRect(x, y, w, h, r); c.clip(); c.imageSmoothingQuality = 'high'; c.drawImage(ART.blur, 0, 0, SCREEN.w, SCREEN.h); c.fillStyle = 'rgba(24,26,42,.54)'; c.fillRect(x, y, w, h);
  const shine = c.createLinearGradient(x, y, x + w * 0.5, y + h * 0.5); shine.addColorStop(0, 'rgba(255,255,255,.16)'); shine.addColorStop(1, 'rgba(255,255,255,0)'); c.fillStyle = shine; c.fillRect(x, y, w, h);
  let n = 0; for (const card of CARDS) {
    if (card.day) { label(c, card.day, x + 28, card.y, 22, 'rgba(255,255,255,.92)', 600); continue; }
    const shown = Math.max(0, cards[n++]), chosen = picked[PICKED.indexOf(card)] || 0, away = PICKED.includes(card) ? taken : 0, grow = (0.8 + 0.2 * shown) * (1 - 0.05 * chosen), cw = CARD.w * grow, ch = CARD.h * grow; if (shown < 0.01) continue;
    c.save(); c.globalAlpha *= Math.min(1, shown * 1.4) * (1 - away); c.beginPath(); c.roundRect(card.x - cw / 2, card.y - ch / 2, cw, ch, 18); c.clip(); cover(c, ART[card.name], card.x - cw / 2, card.y - ch / 2, cw, ch); c.restore();
    if (picking > 0.01 && !away) { // an empty circle on every picture, a tick and an outline on the picked ones
      const k = Math.min(chosen, 1), mx = card.x + cw / 2 - 28, my = card.y - ch / 2 + 28; c.save(); c.globalAlpha *= picking; c.shadowColor = 'rgba(0,0,0,.45)'; c.shadowBlur = 10; c.lineWidth = 3; c.strokeStyle = '#fff'; c.beginPath(); c.arc(mx, my, 14, 0, 7); c.stroke(); c.restore();
      if (k > 0.01) { c.save(); c.globalAlpha *= k; drawPicked(c, card.x, card.y, cw, ch, chosen); c.restore(); }
    }
    if (away) box(c, card.x - CARD.w / 2, card.y - CARD.h / 2, CARD.w, CARD.h, 18, `rgba(255,255,255,${0.07 * away})`);
  }
  c.restore(); const rim = c.createLinearGradient(x, y, x + w, y + h); rim.addColorStop(0, 'rgba(255,255,255,.75)'); rim.addColorStop(0.35, 'rgba(255,255,255,.14)'); rim.addColorStop(0.7, 'rgba(255,255,255,.1)'); rim.addColorStop(1, 'rgba(255,255,255,.5)'); c.lineWidth = 1.6; c.strokeStyle = rim; c.beginPath(); c.roundRect(x + 0.8, y + 0.8, w - 1.6, h - 1.6, r - 0.8); c.stroke();
  c.restore();
}

function glass(c, x, y, w, h, r, dark = 0.72) {
  const k = c.globalAlpha; if (k <= 0) return; // WebKit draws a shape with a shadow at full strength whatever globalAlpha says, so the fade goes into the colours
  c.save(); c.globalAlpha = 1;
  c.shadowColor = `rgba(0,0,0,${0.4 * k})`; c.shadowBlur = 40; c.shadowOffsetY = 12;
  box(c, x, y, w, h, r, `rgba(30,30,36,${dark * k})`);
  c.restore();
  c.lineWidth = 1.5;
  box(c, x, y, w, h, r, null, 'rgba(255,255,255,.22)');
}

function drawScreen(c, s) {
  const { w, h } = SCREEN;
  c.globalAlpha = 1;
  c.drawImage(ART.wall, 0, 0, w, h);

  // Dock, which hides itself behind a window that needs the room
  if (!s.slack) box(c, w / 2 - 352, h - 100, 704, 86, 26, 'rgba(255,255,255,.16)', 'rgba(255,255,255,.22)');
  if (!s.slack) DOCK.forEach((name, i) => c.drawImage(ART[name], w / 2 - 341 + i * 76.5, h - 94, 74, 74));
  if (s.slack) drawSlack(c, s.slack);
  if (s.shelf) drawShelf(c, s.shelf);

  // Menu bar
  c.fillStyle = 'rgba(16,12,44,.28)'; c.fillRect(0, 0, w, 38);
  [s.slack ? 'Slack' : 'Finder', 'File', 'Edit', 'View', 'Go', 'Window', 'Help'].reduce((x, t, i) => { label(c, t, x, 20, 17, '#fff', i ? 500 : 700); return x + c.measureText(t).width + 28; }, 28);
  label(c, '9:41', w - 28, 20, 17, '#fff', 500, 'right');
  drawIcon(c, s.muted ? 'mute' : 'speaker', w - 108, 20, 23, '#fff');
  drawIcon(c, s.micoff ? 'micoff' : 'mic', w - 148, 20, 22, '#fff');

  if (s.slider) drawSlider(c, s.slider);
  if (s.message) drawMessage(c, s.message);
  if (s.toolbar) drawToolbar(c, s.toolbar);

  box(c, w / 2 - 98, -20, 196, 56, 14, '#000'); // camera notch
  if (s.dim > 0) { c.fillStyle = `rgba(0,0,0,${s.dim})`; c.fillRect(0, 0, w, h); }
}

function drawSlider(c, { side, level, icon, alpha }) {
  const W = 84, H = 350, x = side === 'left' ? 26 : SCREEN.w - 26 - W, y = SCREEN.h / 2 - H / 2;
  c.globalAlpha = alpha;
  glass(c, x, y, W, H, W / 2, 0.82);
  label(c, String(Math.round(level * 100)), x + W / 2, y + 40, 24, '#fff', 600, 'center');
  box(c, x + W / 2 - 5, y + 70, 10, 206, 5, 'rgba(255,255,255,.2)');
  if (level > 0.01) box(c, x + W / 2 - 5, y + 70 + 206 * (1 - level), 10, 206 * level, 5, '#fff');
  drawIcon(c, icon, x + W / 2, y + 312, 34, '#fff');
  c.globalAlpha = 1;
}
/** The app's toolbar, larger than life to be readable. at: the lit button, gliding; name: the one whose name is shown; finger: 0…1 along it. */
const TOOLS = ['Mute sound', 'Mute microphone', 'Play / pause', 'Screenshot of an area', 'Mission Control', 'Recent screenshots'];
function drawToolbar(c, { at, name, finger, press = 0, alpha }) {
  if (alpha < 0.01) return; const k = 1.95, W = 380, H = 54, cell = W / 6;
  c.save(); c.translate(SCREEN.w / 2, SCREEN.h - 34); c.scale(k * (0.94 + 0.06 * alpha), k * (0.94 + 0.06 * alpha)); c.translate(-W / 2, -H);
  const dark = y => { const g = c.createLinearGradient(0, y, 0, y + H); g.addColorStop(0, `rgba(33,34,43,${0.96 * alpha})`); g.addColorStop(1, `rgba(14,15,20,${0.96 * alpha})`); return g; }; // the fade goes into the colours, see glass()
  c.save(); c.shadowColor = `rgba(97,105,219,${(0.55 + 0.4 * press) * alpha})`; c.shadowBlur = 90; box(c, 0, 0, W, H, 18, dark(0)); c.restore();
  c.save(); c.beginPath(); c.roundRect(0, 0, W, H, 18); c.clip(); c.globalAlpha = alpha; const x = at * cell + 5; box(c, x, 5, cell - 10, H - 10, 13, '#6169db'); if (press > 0) box(c, x, 5, cell - 10, H - 10, 13, `rgba(214,217,255,${0.55 * press})`); c.lineWidth = 0.8; box(c, x, 5, cell - 10, H - 10, 13, null, 'rgba(181,186,255,.75)');
  const fx = finger * W, glow = c.createRadialGradient(fx, H / 2, 0, fx, H / 2, 26); [[0, 'rgba(255,255,255,.4)'], [0.4, 'rgba(255,255,255,.3)'], [0.55, 'rgba(181,186,255,.2)'], [1, 'rgba(181,186,255,0)']].forEach(p => glow.addColorStop(...p)); c.globalAlpha = alpha * (1 - press); c.fillStyle = glow; c.fillRect(0, 0, W, H);
  TOP_ICONS.forEach((icon, i) => { const lit = Math.max(0, 1 - Math.abs(at - i)); c.globalAlpha = alpha * (0.78 + 0.22 * lit); drawIcon(c, icon, (i + 0.5) * cell, H / 2, 25, `rgb(${181 + 74 * lit},${186 + 69 * lit},255)`, 1.9); }); c.restore();
  c.globalAlpha = alpha; c.lineWidth = 1; box(c, 0.5, 0.5, W - 1, H - 1, 17.5, null, 'rgba(181,186,255,.45)');
  c.font = '600 14px Inter,sans-serif'; const w = c.measureText(TOOLS[name]).width + 28, lx = Math.min(Math.max((at + 0.5) * cell - w / 2, 0), W - w); c.globalAlpha = 1; box(c, lx, -42, w, 32, 10, dark(-42)); c.globalAlpha = alpha; box(c, lx + 0.5, -41.5, w - 1, 31, 9.5, null, 'rgba(181,186,255,.3)'); label(c, TOOLS[name], lx + w / 2, -25.5, 14, '#fff', 600, 'center');
  c.restore();
}
function drawMessage(c, { text, icon, section, alpha }) {
  c.font = '600 25px Inter,-apple-system,sans-serif';
  const W = c.measureText(text).width + 104, H = 70;
  const x = Math.min(Math.max((SCREEN.w * (section + 0.5)) / 6 - W / 2, 26), SCREEN.w - 26 - W), y = 56 - (1 - alpha) * 10;
  c.globalAlpha = alpha;
  glass(c, x, y, W, H, H / 2, 0.84);
  drawIcon(c, icon, x + 42, y + H / 2, 34, '#fff');
  label(c, text, x + 72, y + H / 2 + 1, 25, '#fff', 600);
  c.globalAlpha = 1;
}
// ---- The trackpad ------------------------------------------------------------------------------

const TOP_ICONS = ['mute', 'micoff', 'playpause', 'area', 'windows', 'photos'];
