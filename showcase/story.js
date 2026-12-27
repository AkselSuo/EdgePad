// The film as a pure function of time: story(t) says what every part of the scene is doing.
'use strict';
const clamp = (v, a = 0, b = 1) => Math.min(Math.max(v, a), b);
const ease = v => { v = clamp(v); return v * v * (3 - 2 * v); };
const ramp = (t, a, b) => ease((t - a) / (b - a));
const between = (t, a, b, f = 0.25) => Math.min(ramp(t, a, a + f), 1 - ramp(t, b - f, b));
const SECTION = i => (i + 0.5) * 26, TOP_Y = 89; // mm

/** A tap on a top section at time `at`. */
function tap(s, t, section, at) {
  const x = SECTION(section), down = Math.min(ramp(t, at - 0.16, at), 1 - ramp(t, at + 0.12, at + 0.34));
  s.finger = { x, y: TOP_Y, lift: 1 - down, show: between(t, at - 0.75, at + 1.05, 0.4) };
  s.active = section; s.glow = Math.min(ramp(t, at - 0.05, at + 0.05), 1 - ramp(t, at + 0.75, at + 1.25));
  if (t > at && t < at + 0.7) s.ripple = { x, y: TOP_Y, t: (t - at) / 0.7 };
}
function message(s, t, at, section, icon, text) {
  const alpha = between(t, at + 0.05, at + 1.9, 0.18);
  if (alpha > 0) s.message = { section, icon, text, alpha };
}
/** A slide on a side edge through [time, y in mm] points; returns the y now. */
function slide(s, t, side, points) {
  const last = points.length - 1, from = points[0][0], to = points[last][0];
  let y = points[0][1], start = y;
  for (let i = 0; i < last; i++) if (t >= points[i][0]) { start = points[i][1]; y = mix(start, points[i + 1][1], ramp(t, points[i][0], points[i + 1][0])); }
  const down = Math.min(ramp(t, from - 0.2, from), 1 - ramp(t, to + 0.1, to + 0.35));
  s.finger = { x: side === 'left' ? 6.5 : 149.5, y, lift: 1 - down, lean: side === 'left' ? -0.75 : 0.75, show: between(t, from - 0.8, to + 0.9, 0.4), trail: down > 0.9 && Math.abs(y - start) > 1 ? [start, y] : null };
  s.active = side; s.glow = Math.min(ramp(t, from - 0.1, from + 0.1), 1 - ramp(t, to + 0.3, to + 0.8));
  return y;
}

const CHAPTERS = [
  { id: 'intro', name: 'Start', title: 'Your trackpad has edges', text: 'EdgePad gives each one a job. The middle works as it always did.', length: 4.2, camera: [2.7, 1.9, 6.1],
    play(s, t) { s.open = ramp(t, 0.1, 2.1); s.dim = 1 - ramp(t, 1.3, 2.2); s.zones = ramp(t, 2.3, 3.1); } },
  { id: 'volume', name: 'Volume', title: 'Slide the right edge for volume', text: 'The level shows on the same side of the screen, and you feel a small tick at each step.', length: 4.8, camera: [1.75, 2.1, 4.4],
    play(s, t) {
      const y = slide(s, t, 'right', [[1.2, 30], [2.4, 66], [2.8, 66], [3.6, 48]]);
      const level = 0.35 + (1.25 * (y - 30)) / 96, alpha = between(t, 1.25, 4.6, 0.2);
      if (alpha > 0) s.slider = { side: 'right', level, icon: 'speaker', alpha };
    } },
  { id: 'brightness', name: 'Brightness', title: 'Slide the left edge for brightness', text: 'Down to dim the screen, up to bring it back.', length: 4.8, camera: [-1.75, 2.1, 4.4],
    play(s, t) {
      const y = slide(s, t, 'left', [[1.2, 72], [2.3, 22], [2.7, 22], [3.7, 72]]);
      const level = 0.95 + (1.25 * (y - 72)) / 96, alpha = between(t, 1.25, 4.6, 0.2);
      s.light = level;
      if (alpha > 0) s.slider = { side: 'left', level, icon: 'sun', alpha };
    } },
  { id: 'mute', name: 'Mute', title: 'Tap the top edge to mute', text: 'The first section silences the sound. The second one does the same for the microphone.', length: 4.6, camera: [-0.8, 2.5, 4.3],
    play(s, t) {
      if (t < 2.35) { tap(s, t, 0, 1.2); message(s, t, 1.2, 0, 'mute', 'Sound off'); if (s.message) s.message.alpha *= 1 - ramp(t, 2.2, 2.35); }
      else { tap(s, t, 1, 2.9); message(s, t, 2.9, 1, 'micoff', 'Microphone off'); if (s.message) s.message.alpha *= 1 - ramp(t, 4.4, 4.6); }
      s.muted = t > 1.2; s.micoff = t > 2.9;
    } },
  { id: 'play', name: 'Play or pause', title: 'Tap to play or pause', text: 'It works with whatever is playing, even in the background.', length: 3.6, camera: [0.5, 2.45, 4.3],
    play(s, t) { tap(s, t, 2, 1.3); message(s, t, 1.3, 2, 'playpause', 'Play or pause'); s.playing = t < 1.3; s.track = Math.min(t, 1.3) * 2; } },
  { id: 'screenshot', name: 'Screenshot', title: 'Tap to take a screenshot', text: 'Choose an area. It goes wherever your screenshots normally go.', length: 4.4, camera: [0.3, 2.3, 4.3],
    play(s, t) { tap(s, t, 3, 1.2); if (t > 1.45 && t < 3.1) s.select = Math.max(0.01, ramp(t, 1.7, 2.9)); s.flash = t > 3.1 ? 1 - ramp(t, 3.1, 3.7) : 0; } },
  { id: 'windows', name: 'Mission Control', title: 'Tap to see every window', text: 'One tap opens Mission Control.', length: 3.6, camera: [0.9, 2.35, 4.3],
    play(s, t) { tap(s, t, 4, 1.2); s.overview = Math.min(ramp(t, 1.3, 1.85), 1 - ramp(t, 3.1, 3.6)); } },
  { id: 'recent', name: 'Recent screenshots', title: 'Tap for your recent screenshots', text: 'Copied and saved ones together, newest first. Click one to copy it, or drag it into an app.', length: 5.6, camera: [1.5, 2.1, 4.4],
    play(s, t) {
      tap(s, t, 5, 1.2);
      const v = clamp((t - 1.3) / 0.45);
      s.shots = t > 5 ? 1 - ramp(t, 5, 5.25) : v <= 0 ? 0 : 1 - Math.pow(1 - v, 3) * Math.cos(v * 4);
      s.hover = between(t, 2.7, 5.1, 0.3); s.copied = between(t, 3.9, 5.1, 0.2);
    } },
  { id: 'end', name: 'End', title: 'EdgePad', text: 'Every zone, action and size can be changed in settings.', length: 3.4, camera: [-2.6, 1.8, 6.1], play() {} },
];
let clock = 0;
for (const chapter of CHAPTERS) {
  chapter.at = clock; clock += chapter.length;
}
const LENGTH = clock;

function story(time) {
  const t = clamp(time, 0, LENGTH - 0.001);
  const index = CHAPTERS.findIndex(c => t < c.at + c.length), chapter = CHAPTERS[index], local = t - chapter.at;
  const s = { open: 1, dim: 0, light: 0.95, zones: 1, active: null, glow: 0, playing: true, track: t, overview: 0, select: 0, flash: 0, shots: 0, hover: 0, copied: 0, muted: false, micoff: false };
  chapter.play(s, local);
  const from = CHAPTERS[Math.max(index - 1, 0)].camera, k = ramp(local, 0, 1.25);
  const drift = Math.sin((local / chapter.length) * Math.PI) * 0.1;
  s.camera = from.map((v, i) => mix(v, chapter.camera[i], k)); s.camera[0] += drift * 2;
  // A tapping finger comes in just left of the camera, so it hides neither its zone nor the others.
  if (s.finger && s.finger.lean === undefined) s.finger.lean = Math.atan2(chapter.camera[0], chapter.camera[2]) - 0.24;
  const wide = c => (c.id === 'intro' || c.id === 'end' ? 1 : 0);
  s.wide = mix(wide(CHAPTERS[Math.max(index - 1, 0)]), wide(chapter), k);
  return { ...s, index, chapter, local };
}
