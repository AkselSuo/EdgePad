"""Cuts the song to the film and lets it react to the picture: python3 mix.py <out.wav> [plain]
There are no sound effects. The volume slide turns the music up, a dimmed screen muffles it, mute and pause silence it, and it holds its breath while a finger slides along the keys."""
import pathlib, subprocess, sys, tempfile, wave
import numpy as np
HERE, R, T = pathlib.Path(__file__).parent / "takes", 48000, 34.0; N = int(R * T)
SKIP, AGAIN = [(10.0, 4.0)], (22.0, 2.0)  # what to leave out of the 39-second song made for the longer first cut, and then the bar to play twice: (from, seconds)
def load(name):
    with tempfile.TemporaryDirectory() as d:
        out = f"{d}/a.wav"; subprocess.run(["afconvert", "-f", "WAVE", "-d", f"LEI16@{R}", "-c", "2", str(HERE / f"{name}.mp3"), out], check=True, capture_output=True)
        with wave.open(out) as f: return np.frombuffer(f.readframes(f.getnframes()), "<i2").reshape(-1, 2).T / 32768
def envelope(x, step=240): m = np.abs(x).max(0); n = len(m) // step; return m[: n * step].reshape(n, step).max(1)
def below(x, hz):  # a soft low-pass, 12 dB an octave
    f = np.fft.rfft(x); return np.fft.irfft(f / (1 + (np.fft.rfftfreq(x.shape[1], 1 / R) / hz) ** 2), x.shape[1])
smooth = lambda v: (lambda x: x**3 * (x * (x * 6 - 15) + 10))(np.clip(v, 0, 1))
ramp = lambda t, a, b: smooth((t - a) / (b - a))

# The song, moved onto the beat and cut to length
song = load("music"); e = envelope(song, 480); rise = np.maximum(np.diff(e, prepend=0), 0)
shifts = np.arange(-20, 21); hits = [sum(rise[b + s] for b in range(800, 1650, 50)) for s in shifts]; shift = int(shifts[int(np.argmax(hits))]) * 480
song = np.pad(song, ((0, 0), (max(-shift, 0), 2 * R)))[:, max(shift, 0):]
if song.shape[1] > 38 * R:
    k = R // 50; fade = np.sin(np.linspace(0, np.pi / 2, k))
    for at, seconds in SKIP: a = int((at - 0.02) * R); b = a + int(seconds * R); song = np.concatenate([song[:, :a], song[:, a : a + k] * fade[::-1] + song[:, b : b + k] * fade, song[:, b + k :]], 1)
    a = int((AGAIN[0] - 0.02) * R); b = a + int(AGAIN[1] * R); song = np.concatenate([song[:, :b], song[:, b : b + k] * fade[::-1] + song[:, a : a + k] * fade, song[:, a + k :]], 1)
song = np.pad(song, ((0, 0), (0, N)))[:, :N]; song = song / np.sqrt((song[:, 8 * R : 12 * R] ** 2).mean()) * 0.195

t = np.arange(N) / R; gain, muffle = np.zeros(N), np.zeros(N)  # dB, and 0…1; the curves are the ones in film.js
if "plain" not in sys.argv:
    y = np.where(t < 9.7, 12 + 64 * ramp(t, 8.5, 9.6), 76 - 26 * ramp(t, 10.0, 10.8)); quiet = np.clip(1 - (y - 4) / 76 / 0.95, 0, 1); on = (t >= 8) & (t < 12); back = 1 - ramp(t, 11.7, 12.0)
    gain += np.where(on, -15 * quiet ** 1.2 * back, 0); muffle = np.where(on, 0.85 * quiet * back, muffle)
    dark = np.where(t < 13.75, ramp(t, 12.6, 13.75), 1 - ramp(t, 14.1, 15.1)); on = (t >= 12) & (t < 16); gain += np.where(on, -4 * dark, 0); muffle = np.where(on, 0.97 * dark, muffle)
    for a, b in ((16.5, 16.75), (17.0, 17.25)): off = np.interp(t, [a - 0.005, a + 0.02, b - 0.012, b - 0.002], [0, 1, 1, 0]); gain -= 42 * off
    choose = ramp(t, 19.35, 19.8) * (1 - ramp(t, 21.4, 21.54)); gain -= 3 * choose; muffle = np.maximum(muffle, 0.8 * choose)  # held back while the finger chooses, and let go with it
    soft = np.hanning(1201); soft /= soft.sum(); gain, muffle = (np.convolve(np.pad(v, 600, 'edge'), soft, 'valid') for v in (gain, muffle))  # 25 ms, so that no change clicks
mix = (song * (1 - muffle) + below(song, 420) * muffle) * 10 ** (gain / 20)
# The song's last hit, at 29.5 s, is where the logo locks in. It rings out in a large, soft room under the name.
send = below(song, 2600) * np.interp(t, [29.4, 29.48, 29.95, 30.15], [0, 1, 1, 0]); send -= below(send, 110); n = 5 * R; size = 1 << 21
room = np.random.default_rng(4).standard_normal((2, n)) * 10 ** (-3 * np.arange(n) / R / 10) * np.minimum(np.arange(n) / R / 0.06, 1)
ring = np.fft.irfft(np.fft.rfft(send, size) * np.fft.rfft(room, size), size)[:, :N]; at = slice(int(30.5 * R), int(31 * R)); mix += ring / np.sqrt((ring[:, at] ** 2).mean()) * 10 ** (-27 / 20)
mix *= np.minimum(t / 0.04, 1) * np.interp(t, [32.2, 33.9], [1, 0])
w = 480; need = np.minimum(1, 0.89 / np.maximum(np.abs(mix).max(0), 1e-6)); blocks = need.reshape(-1, w).min(1); blocks = np.minimum(blocks, np.minimum(np.roll(blocks, 1), np.roll(blocks, -1)))  # a gentle limiter that looks 10 ms ahead
mix = np.clip(mix * np.interp(np.arange(N), np.arange(len(blocks)) * w + w / 2, blocks), -0.95, 0.95)
with wave.open(sys.argv[1], "wb") as f: f.setnchannels(2); f.setsampwidth(2); f.setframerate(R); f.writeframes((mix.T * 32767).astype("<i2").tobytes())
print(f"Music moved {shift / R * 1000:.0f} ms to sit on the beat; peak {np.abs(mix).max():.2f}, turned down by at most {-20 * np.log10(blocks.min()):.1f} dB.")
