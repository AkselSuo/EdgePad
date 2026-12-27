#!/bin/zsh
# Puts the music on the film. There are no sound effects: the song itself reacts to the picture (audio/mix.py).
# If audio/takes/music.mp3 is missing, a new song is made with ElevenLabs, which uses credits. The key is read from your
# 1Password (you approve it there), kept in memory for this run only, and never shown or saved.
set -euo pipefail
cd "${0:A:h}"
[[ -f picture.mp4 ]] || { echo "picture.mp4 is missing: the film's picture has not been rendered yet."; exit 1; }
if [[ ! -f audio/takes/music.mp3 ]]; then
found=()
for account in $(op account list --format json | python3 -c 'import json,sys; print(*[a["account_uuid"] for a in json.load(sys.stdin)])'); do
  while IFS= read -r line; do [[ -n "$line" ]] && found+=("$account"$'\t'"$line"); done < <(op item list --account "$account" --format json | python3 -c 'import json,sys
for i in json.loads(sys.stdin.read() or "[]"):
  if "eleven" in i["title"].lower().replace(" ", ""): print(i["id"], i["title"] + " (" + i["vault"]["name"] + ")", sep="\t")')
done
(( ${#found} )) || { echo "No 1Password item with ElevenLabs in its name was found."; exit 1; }
pick=1
if (( ${#found} > 1 )); then for n in {1..${#found}}; do echo "$n) ${found[$n]##*$'\t'}"; done; read "pick?Which one? "; fi
row=("${(@ps:\t:)found[$pick]}")
echo "Using ${row[3]}"
KEY=$(op item get "${row[2]}" --account "${row[1]}" --format json | python3 -c 'import json,sys
fields = [f for f in json.load(sys.stdin)["fields"] if f.get("value") and f.get("type") == "CONCEALED"]
best = [f for f in fields if f["value"].startswith("sk_")] or [f for f in fields if "key" in f.get("label", "").lower() or f.get("label") == "credential"] or fields
print(best[0]["value"] if best else "")')
[[ -n "$KEY" ]] || { echo "That item has no hidden field to use as a key."; exit 1; }
ELEVENLABS_API_KEY="$KEY" python3 audio/generate.py
unset KEY
fi
python3 audio/mix.py audio/mix.wav
python3 audio/mix.py audio/mix-plain.wav plain
swift -suppress-warnings render.swift join EdgePad-launch.mp4 audio/mix.wav picture.mp4
swift -suppress-warnings render.swift join EdgePad-launch-plain-music.mp4 audio/mix-plain.wav picture.mp4
open EdgePad-launch.mp4
