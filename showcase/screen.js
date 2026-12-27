// Draws the two flat surfaces of the scene: what the laptop shows, and the zones on its trackpad.
'use strict';
const SCREEN = { w: 1728, h: 1117 };
const PAD = { w: 1560, h: 960, mm: 10 }; // the real sensor is 156 x 96 mm
const ZONES = { side: 13, top: 14 };     // mm, the app's default zone sizes
const HOT = '#ff6a1a';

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

function hills(c, w, h, colors, seed) {
  const sky = c.createLinearGradient(0, 0, w * 0.3, h);
  colors.sky.forEach((color, i) => sky.addColorStop(i / (colors.sky.length - 1), color));
  c.fillStyle = sky; c.fillRect(0, 0, w, h);
  c.fillStyle = colors.sun; c.globalAlpha = 0.9;
  c.beginPath(); c.arc(w * colors.at, h * 0.42, h * 0.13, 0, 7); c.fill(); c.globalAlpha = 1;
  colors.land.forEach((color, i, all) => {
    const base = h * (0.52 + (0.42 * i) / all.length), size = h * (0.13 - 0.012 * i);
    const y = x => base + Math.sin((x / w) * 5.2 + seed + i * 1.9) * size * 0.6 + Math.sin((x / w) * 11 + seed * 2 + i) * size * 0.22;
    const shade = c.createLinearGradient(0, base - size, 0, base + h * 0.4);
    shade.addColorStop(0, color[0]); shade.addColorStop(1, color[1]);
    c.fillStyle = shade; c.beginPath(); c.moveTo(0, h);
    for (let x = 0; x <= w; x += w / 120) c.lineTo(x, y(x));
    c.lineTo(w, y(w)); c.lineTo(w, h); c.fill();
  });
}
const DUSK = { sky: ['#2b2a78', '#8d4fb0', '#ff8a7a', '#ffc58a'], sun: '#fff0cf', at: 0.68, land: [['#8a4a9c', '#5a3a8c'], ['#5b3a90', '#3b2f7a'], ['#352c70', '#221f55'], ['#1d1b4b', '#121236']] };
const COAST = { sky: ['#5db7e8', '#a8dff3', '#fdf0d0'], sun: '#ffffff', at: 0.3, land: [['#7fc3cf', '#4d9fb5'], ['#3f8fa6', '#2a6e8a'], ['#2f6f5e', '#1c4d44'], ['#1c4a3f', '#0f2f2b']] };
const DESERT = { sky: ['#f7b267', '#f79d65', '#f4845f'], sun: '#fff3d6', at: 0.5, land: [['#f27059', '#d9503f'], ['#c8453a', '#9c2f33'], ['#8c2b35', '#5e1f2e'], ['#54192a', '#33101e']] };
const LAKE = { sky: ['#0f3d5e', '#2f7f9e', '#b8e0d2'], sun: '#f6fff8', at: 0.75, land: [['#4f9aa8', '#2f7488'], ['#23607a', '#164a63'], ['#123d55', '#0b2a3d'], ['#0a2434', '#061722']] };
const picture = (colors, seed, w = 640, h = 420) => surface(w, h, c => hills(c, w, h, colors, seed));

const ART = { wall: picture(DUSK, 0.6, SCREEN.w, SCREEN.h), coast: picture(COAST, 2.1, 900, 600), album: picture(DESERT, 1.2, 420, 420), lake: picture(LAKE, 3.4), dune: picture(DESERT, 4.4), dusk: picture(DUSK, 5.2) };
ART.chart = surface(640, 420, (c, w, h) => {
  c.fillStyle = '#fff'; c.fillRect(0, 0, w, h);
  label(c, 'Visits per week', 36, 48, 28, '#10223a', 600);
  [0.35, 0.5, 0.42, 0.64, 0.58, 0.8, 0.94].forEach((v, i) => box(c, 40 + i * 82, h - 36 - v * 280, 56, v * 280, 8, i === 6 ? HOT : '#9fd3f0'));
});
ART.note = surface(640, 420, (c, w, h) => {
  c.fillStyle = '#fff7d6'; c.fillRect(0, 0, w, h);
  label(c, 'Trip list', 40, 56, 34, '#3a2f10', 600);
  ['Passport', 'Charger', 'Good shoes', 'Sunscreen'].forEach((t, i) => { box(c, 42, 112 + i * 70, 30, 30, 15, null, '#b59a45'); label(c, t, 92, 128 + i * 70, 28, '#3a2f10', 400); });
});

// ---- The laptop's screen ---------------------------------------------------------------------

function windowFrame(c, x, y, w, h, title, body) {
  c.save();
  c.shadowColor = 'rgba(8,6,30,.45)'; c.shadowBlur = 46; c.shadowOffsetY = 20;
  box(c, x, y, w, h, 18, '#f6f6f8');
  c.restore();
  c.save(); c.beginPath(); c.roundRect(x, y, w, h, 18); c.clip();
  ['#ff5f57', '#febc2e', '#28c840'].forEach((color, i) => box(c, x + 18 + i * 24, y + 17, 14, 14, 7, color));
  label(c, title, x + w / 2, y + 25, 16, '#33343a', 600, 'center');
  c.translate(x, y + 50);
  body(w, h - 50);
  c.restore();
}
function playerWindow(c, x, y, s) {
  windowFrame(c, x, y, 420, 560, 'Player', (w, h) => {
    c.drawImage(ART.album, 40, 12, 340, 300);
    label(c, 'Red Valley', 40, 346, 25, '#17181c', 600);
    label(c, 'Sample track', 40, 376, 17, '#6d6f78', 400);
    box(c, 40, 404, 340, 6, 3, '#d9dae0');
    box(c, 40, 404, 340 * (0.3 + (s.track % 60) / 100), 6, 3, '#17181c');
    drawIcon(c, s.playing ? 'pause' : 'play', w / 2, 458, 50, '#17181c');
    for (const d of [-1, 1]) { c.save(); c.translate(w / 2 + d * 92, 458); c.scale(d, 1); drawIcon(c, 'play', -7, 0, 28, '#17181c'); drawIcon(c, 'play', 9, 0, 28, '#17181c'); c.restore(); }
  });
}
function photoWindow(c, x, y) {
  windowFrame(c, x, y, 800, 580, 'Coast.jpg', (w, h) => c.drawImage(ART.coast, 0, 0, w, h));
}
function chartWindow(c, x, y) {
  windowFrame(c, x, y, 560, 420, 'Report', (w, h) => c.drawImage(ART.chart, 0, 0, w, h));
}
const mix = (a, b, t) => a + (b - a) * t;

function drawWindows(c, s) {
  // Normal place, then the place in the window overview: x, y, scale.
  const m = s.overview;
  const list = [
    [chartWindow, [1030, 470, 1], [1090, 640, 0.86]],
    [photoWindow, [300, 170, 1], [150, 300, 0.96]],
    [(c, x, y) => playerWindow(c, x, y, s), [1120, 120, 1], [1110, 168, 0.78]],
  ];
  for (const [draw, from, to] of list) {
    c.save();
    c.translate(mix(from[0], to[0], m), mix(from[1], to[1], m));
    const k = mix(from[2], to[2], m); c.scale(k, k);
    draw(c, 0, 0);
    c.restore();
  }
}
function glass(c, x, y, w, h, r, dark = 0.72) {
  c.save();
  c.shadowColor = 'rgba(0,0,0,.4)'; c.shadowBlur = 40; c.shadowOffsetY = 12;
  box(c, x, y, w, h, r, `rgba(30,30,36,${dark})`);
  c.restore();
  c.lineWidth = 1.5;
  box(c, x, y, w, h, r, null, 'rgba(255,255,255,.22)');
}

function drawScreen(c, s) {
  const { w, h } = SCREEN;
  c.globalAlpha = 1;
  c.drawImage(ART.wall, 0, 0, w, h);
  if (s.overview > 0) { c.fillStyle = `rgba(14,12,44,${0.35 * s.overview})`; c.fillRect(0, 0, w, h); }

  // Dock
  const apps = ['#58b8ea', '#ff6a1a', '#f4c531', '#35b37e', '#e8486b', '#7a5bd7', '#f6f6f8', '#29323f'];
  c.save(); c.translate(0, s.overview * 130);
  box(c, w / 2 - 330, h - 96, 660, 82, 24, 'rgba(255,255,255,.28)', 'rgba(255,255,255,.3)');
  apps.forEach((color, i) => { box(c, w / 2 - 312 + i * 79, h - 84, 58, 58, 15, color); box(c, w / 2 - 312 + i * 79 + 17, h - 67, 24, 24, i % 2 ? 12 : 6, i === 6 ? '#9a9ca6' : 'rgba(255,255,255,.75)'); });
  c.restore();

  drawWindows(c, s);

  // Menu bar
  c.fillStyle = 'rgba(16,12,44,.28)'; c.fillRect(0, 0, w, 38);
  ['Studio', 'File', 'Edit', 'View', 'Window'].reduce((x, t, i) => { label(c, t, x, 20, 17, '#fff', i ? 500 : 700); return x + c.measureText(t).width + 28; }, 28);
  label(c, '9:41', w - 28, 20, 17, '#fff', 500, 'right');
  drawIcon(c, s.muted ? 'mute' : 'speaker', w - 108, 20, 23, '#fff');
  drawIcon(c, s.micoff ? 'micoff' : 'mic', w - 148, 20, 22, '#fff');

  if (s.overview > 0) {
    c.globalAlpha = s.overview;
    label(c, 'Desktop 1', w / 2 - 110, 84, 18, '#fff', 600, 'center'); label(c, 'Desktop 2', w / 2 + 110, 84, 18, 'rgba(255,255,255,.7)', 500, 'center');
    c.globalAlpha = 1;
  }

  // Selecting an area for a screenshot
  if (s.select > 0) {
    const r = AREA, sw = r.w * s.select, sh = r.h * s.select;
    c.fillStyle = 'rgba(0,0,0,.28)';
    c.beginPath(); c.rect(0, 0, w, h); c.rect(r.x, r.y, sw, sh); c.fill('evenodd');
    c.lineWidth = 2; c.strokeStyle = '#fff'; c.strokeRect(r.x, r.y, sw, sh);
    const cx = r.x + sw, cy = r.y + sh;
    c.beginPath(); c.arc(cx, cy, 13, 0, 7); c.moveTo(cx - 24, cy); c.lineTo(cx + 24, cy); c.moveTo(cx, cy - 24); c.lineTo(cx, cy + 24); c.stroke();
    label(c, `${Math.round(sw)} × ${Math.round(sh)}`, cx + 24, cy + 30, 18, '#fff', 600);
  }
  if (s.flash > 0) { c.fillStyle = `rgba(255,255,255,${s.flash * 0.85})`; c.fillRect(AREA.x, AREA.y, AREA.w, AREA.h); }

  if (s.shots > 0) drawShots(c, s);
  if (s.slider) drawSlider(c, s.slider);
  if (s.message) drawMessage(c, s.message);

  box(c, w / 2 - 98, -20, 196, 56, 14, '#000'); // camera notch
  if (s.dim > 0) { c.fillStyle = `rgba(0,0,0,${s.dim})`; c.fillRect(0, 0, w, h); }
}
const AREA = { x: 380, y: 290, w: 600, h: 390 };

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
function drawShots(c, s) {
  const W = 560, H = 800, k = 0.9 + 0.1 * s.shots, right = SCREEN.w - 20, bottom = SCREEN.h - 20;
  c.save();
  c.globalAlpha = Math.min(1, s.shots * 1.4);
  c.translate(right, bottom); c.scale(k, k); c.translate(-W, -H);
  // Glass: the picture behind it, softened by drawing it small, then tinted.
  c.save(); c.shadowColor = 'rgba(0,0,0,.45)'; c.shadowBlur = 60; c.shadowOffsetY = 18; box(c, 0, 0, W, H, 42, '#4a3a86'); c.restore();
  c.save(); c.beginPath(); c.roundRect(0, 0, W, H, 42); c.clip();
  c.drawImage(ART.wall, SCREEN.w - W - 20, SCREEN.h - H - 20, W, H, 0, 0, W, H);
  c.fillStyle = 'rgba(38,32,70,.5)'; c.fillRect(0, 0, W, H);
  const groups = [['Today', [null, ART.chart, ART.note]], ['Yesterday', [ART.lake, ART.dune]], ['Previous 7 Days', [ART.dusk, ART.lake]]];
  const cw = 255, ch = 170, gap = 12; let y = 22;
  for (const [name, shots] of groups) {
    label(c, name, 28, y + 16, 23, '#fff', 600); y += 40;
    shots.forEach((art, i) => {
      const x = 19 + (i % 2) * (cw + gap), top = y + Math.floor(i / 2) * (ch + gap), first = art === null;
      c.save(); c.beginPath(); c.roundRect(x, top, cw, ch, 22); c.clip();
      if (first) c.drawImage(ART.coast, 90, 80, 640, 420, x, top, cw, ch); else c.drawImage(art, x, top, cw, ch);
      if (first && s.hover > 0) {
        const fade = c.createLinearGradient(0, top + ch * 0.45, 0, top + ch);
        fade.addColorStop(0, 'rgba(0,0,0,0)'); fade.addColorStop(1, `rgba(0,0,0,${0.7 * s.hover})`);
        c.fillStyle = fade; c.fillRect(x, top, cw, ch);
        label(c, '4 seconds ago', x + 18, top + ch - 22, 18, `rgba(255,255,255,${s.hover})`, 600);
      }
      if (first && s.copied > 0) {
        c.fillStyle = `rgba(0,0,0,${0.35 * s.copied})`; c.fillRect(x, top, cw, ch);
        c.globalAlpha = s.copied; c.beginPath(); c.arc(x + cw / 2, top + ch / 2, 32 * (0.7 + 0.3 * s.copied), 0, 7); c.fillStyle = HOT; c.fill();
        drawIcon(c, 'check', x + cw / 2, top + ch / 2, 42, '#fff', 2.6); c.globalAlpha = 1;
      }
      c.restore();
      c.lineWidth = 1; box(c, x, top, cw, ch, 22, null, 'rgba(255,255,255,.2)');
    });
    y += Math.ceil(shots.length / 2) * (ch + gap) + 12;
  }
  c.restore();
  c.lineWidth = 1.5; box(c, 0, 0, W, H, 42, null, 'rgba(255,255,255,.35)');
  // The laptop's pointer, resting on the newest screenshot
  if (s.hover > 0) {
    c.globalAlpha = s.hover; c.translate(170, 150); c.scale(1.7, 1.7);
    c.beginPath(); [[0, 0], [0, 17], [4, 13.5], [6.7, 19.5], [9.3, 18.3], [6.7, 12.5], [12, 12.2]].forEach(p => c.lineTo(...p)); c.closePath();
    c.fillStyle = '#111'; c.fill(); c.lineWidth = 1.4; c.strokeStyle = '#fff'; c.stroke();
  }
  c.restore(); c.globalAlpha = 1;
}

// ---- The trackpad ------------------------------------------------------------------------------

const TOP_ICONS = ['mute', 'micoff', 'playpause', 'area', 'windows', 'photos'];
function drawPad(c, s) {
  const { w, h, mm } = PAD, side = ZONES.side * mm, top = ZONES.top * mm, cell = w / 6;
  c.clearRect(0, 0, w, h);
  if (s.zones <= 0) return;
  c.save();
  c.beginPath(); c.roundRect(0, 0, w, h, 46); c.clip();
  const zone = (id, x, y, zw, zh, icon) => {
    const on = s.active === id ? s.glow : 0;
    c.globalAlpha = s.zones;
    c.fillStyle = 'rgba(20,70,100,.10)'; c.fillRect(x, y, zw, zh);
    if (on) { c.globalAlpha = on * s.zones; c.fillStyle = HOT; c.fillRect(x, y, zw, zh); }
    c.globalAlpha = s.zones;
    c.lineWidth = 3; c.strokeStyle = 'rgba(16,60,86,.38)'; c.strokeRect(x, y, zw, zh);
    drawIcon(c, icon, x + zw / 2, y + zh / 2, 82, on > 0.5 ? '#fff' : '#16465e');
  };
  zone('left', 0, top, side, h - top, 'sun');
  zone('right', w - side, top, side, h - top, 'speaker');
  TOP_ICONS.forEach((icon, i) => zone(i, i * cell, 0, cell, top, icon));
  c.globalAlpha = 1;
  if (s.finger && s.finger.trail) {
    const [y0, y1] = s.finger.trail, x = s.finger.x * mm;
    const fade = c.createLinearGradient(0, h - y0 * mm, 0, h - y1 * mm);
    fade.addColorStop(0, 'rgba(255,255,255,0)'); fade.addColorStop(1, 'rgba(255,255,255,.85)');
    c.strokeStyle = fade; c.lineWidth = 44; c.lineCap = 'round';
    c.beginPath(); c.moveTo(x, h - y0 * mm); c.lineTo(x, h - y1 * mm); c.stroke();
  }
  if (s.ripple) {
    c.globalAlpha = 1 - s.ripple.t; c.lineWidth = 12; c.strokeStyle = '#fff';
    c.beginPath(); c.arc(s.ripple.x * mm, h - s.ripple.y * mm, 50 + s.ripple.t * 170, 0, 7); c.stroke();
  }
  c.restore(); c.globalAlpha = 1;
}
