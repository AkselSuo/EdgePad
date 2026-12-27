"""Asks ElevenLabs for the song. The key comes from $ELEVENLABS_API_KEY and is never shown.
A song that already exists is kept, so running it again costs nothing: delete audio/takes/music.mp3 to get a new one."""
import json, os, pathlib, sys, urllib.error, urllib.request
STYLE = ["instrumental", "120 BPM", "minimal electronic", "premium product launch film", "warm analog synth pads", "tight sub bass", "crisp micro percussion"]
NOT = ["vocals", "singing", "spoken word", "choir", "guitar", "EDM drop", "distortion", "cheesy corporate"]
MUSIC = [  # length in seconds, section, what happens
    (4, "Intro", "near silence, one dark soft pad slowly opening, distant shimmer", ["ambient", "sparse", "anticipation"]),
    (3, "Lift", "quick build, filter opening, pulse begins", ["rising energy", "pulsing arpeggio"]),
    (4, "Groove", "confident steady beat, plucky arpeggio, deep bass", ["driving", "precise", "sleek"]),
    (4, "Breakdown", "drums drop out, filtered pads dim and then brighten again", ["filtered", "breathing", "spacious"]),
    (3, "Drive", "beat returns with fast syncopated plucks", ["energetic", "staccato plucks"]),
    (4, "Groove two", "full beat, warm melodic hook, building to the finish", ["uplifting", "full", "melodic"]),
    (9, "Finale", "one big resolved major chord on the first beat, drums stop, long warm tail fading to silence", ["resolved", "wide", "cinematic", "long reverb tail"]),
]

HERE = pathlib.Path(__file__).parent / "takes"; HERE.mkdir(exist_ok=True)
KEY = os.environ.get("ELEVENLABS_API_KEY", "").strip(); API = os.environ.get("ELEVENLABS_API", "https://api.elevenlabs.io")
if not KEY: sys.exit("No ElevenLabs key was passed in.")

def fetch(name, path, body):
    file = HERE / f"{name}.mp3"
    if file.exists(): return f"kept   {name}"
    request = urllib.request.Request(API + path, json.dumps(body).encode(), {"xi-api-key": KEY, "Content-Type": "application/json"})
    try:
        with urllib.request.urlopen(request, timeout=300) as r: data = r.read()
    except urllib.error.HTTPError as e:
        try: detail = json.loads(e.read()).get("detail"); detail = detail.get("message", detail) if isinstance(detail, dict) else detail
        except Exception: detail = e.reason
        return f"FAILED {name}: {e.code} {str(detail).replace(KEY, '…')[:300]}"
    except OSError as e: return f"FAILED {name}: {e}"
    if len(data) < 2000: return f"FAILED {name}: the answer was empty"
    file.with_suffix(".part").write_bytes(data); file.with_suffix(".part").rename(file); return f"made   {name}"

plan = {"chunks": [{"text": f"[{name}]\n{{instrumental, {what}}}", "duration_ms": seconds * 1000, "positive_styles": STYLE + local, "negative_styles": NOT} for seconds, name, what, local in MUSIC]}
result = fetch("music", "/v1/music", {"model_id": "music_v2_5", "composition_plan": plan}); print(result)
if result.startswith("FAILED"): sys.exit(1)
