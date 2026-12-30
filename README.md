<h1 align="center">EdgePad</h1>

<p align="center"><b>Put your edges to work.</b><br>
A free Mac menu bar app that turns the edges of your trackpad into controls.</p>

<p align="center">
  <a href="https://cdn.jsdelivr.net/gh/AkselSuo/EdgePad@main/docs/launch-film.mp4"><img src="docs/launch-film.webp" width="900" alt="The EdgePad launch film: a finger slides along the edges of a MacBook trackpad to change volume and brightness, slides along the top to choose a button, then drags three recent screenshots into a chat as one folder"></a>
</p>

<p align="center"><a href="https://cdn.jsdelivr.net/gh/AkselSuo/EdgePad@main/docs/launch-film.mp4">▶ Watch it with sound</a></p>

## What it does

| Edge | Gesture | Default action |
| --- | --- | --- |
| Right | Slide up or down | Volume |
| Left | Slide up or down | Screen brightness |
| Top or bottom, 6 buttons | Tap, or drag and let go | Mute sound · Mute mic · Play/pause · Screenshot of an area · Mission Control · Recent screenshots |

- **Everything can be changed.** Give any edge another action, such as microphone level or keyboard brightness, use 1 to 6 toolbar buttons, move the toolbar to the
  bottom edge, and set the size of the edges. A button can also open an app or run a shortcut from the Shortcuts app.
- **You see it.** The toolbar shows its buttons on the screen, and the sides show the level while you slide.
- **You feel it.** The trackpad gives a small vibration at each step. The keyboard backlight can pulse along too, if you
  turn that on in settings.
- **It stays out of the way.** The rest of the trackpad works as usual.

<p align="center"><img src="docs/settings.png" width="420" alt="EdgePad's settings: a drawing of the trackpad with its zones, and sliders for their size and speed"></p>

### Drag to choose

<p align="center"><img src="docs/toolbar.png" width="460" alt="The toolbar with six buttons. Recent screenshots is highlighted, with its name above it"></p>

Rest a finger on the top edge and its buttons appear at the bottom of the screen. Drag along the edge to move the
highlight, and let go to use that button. Changed your mind? Slide off the edge, into the trackpad, before you let go. If
you already know where a button is, just tap it.

### Recent screenshots, one tap away

Tap the last button and your 30 latest screenshots open in the corner of the screen, including the ones you
only copied to the clipboard. Click one to copy it, drag it into any app, or right-click for more.

Hold Shift and click to pick several. Drag one of them and they all collapse into a folder that you can drop into a chat,
an email or the Finder, where they arrive as separate files.

## Install

1. **[Download EdgePad](https://github.com/AkselSuo/EdgePad/releases/latest/download/EdgePad.zip)**, open the zip and
   drag EdgePad to your **Applications** folder. You need macOS 14 or later.
2. Open it. macOS says it can't check the app, because EdgePad doesn't have a paid Apple certificate. Click **Done**.
3. Go to **System Settings › Privacy & Security**, scroll down to the message about EdgePad and click **Open Anyway**.
   You only do this once.
4. Turn EdgePad on in **System Settings › Privacy & Security › Accessibility**. EdgePad needs that to press the media and
   screenshot keys for you, and to stop a tap on an edge from also clicking what is under the pointer.

New versions show up in EdgePad's menu and settings. Click **Update**, and EdgePad installs it and opens again.

To remove it, quit EdgePad from the menu bar and delete it from Applications.

### Or build it yourself

It takes one command, and [Xcode](https://apps.apple.com/app/xcode/id497799835) 26 or later.

```bash
git clone https://github.com/AkselSuo/EdgePad.git
cd EdgePad
scripts/build.sh --install
```

This puts EdgePad in your Applications folder and opens it. Then do step 4 above. A copy you built yourself has no
Update button and never goes online. To update it, run `git pull` and build again.

## How it avoids accidents

- Only a single finger that *lands* on an edge counts. Moving onto an edge or scrolling with two fingers does nothing.
- Touches within half a second of typing are ignored.
- Big touches are taken for palms and ignored, from 14 mm across. A fingertip is about 7 to 10 mm. Settings show the size
  of every touch live, so you can find the limit that fits your hands.
- Typing with a hand resting on the toolbar does nothing, and neither does a very quick sideways swipe there.
- Pressing the trackpad down is always a normal click.

## Privacy

EdgePad has no accounts and no tracking. It goes online for one thing: once a day it asks GitHub whether there is a new
version, and you can turn that off in settings. Updates only install if they are signed with EdgePad's own key. macOS keeps no clipboard history, so EdgePad saves copied
screenshots itself while it runs, in `~/Library/Application Support/EdgePad/Screenshots`. They stay on your Mac, for
7 days and at most 50. It stops collecting them when no button uses Recent screenshots.

## Good to know

- **A macOS update could break it.** Finger positions, brightness and the keyboard backlight come from private Apple
  frameworks (MultitouchSupport, DisplayServices and CoreBrightness). That is also why it can't be on the Mac App Store.
- **It is a personal project.** It was built with [Claude Code](https://claude.com/claude-code) and has only been run on
  a couple of MacBook Pros, with macOS 15 and 27. If something is off on yours, please open an issue.
- **Any copied image can show up** among the recent screenshots, because it looks the same to EdgePad.

## Development

| Command | What it does |
| --- | --- |
| `swift test` | Tests the gesture and screenshot logic |
| `scripts/build.sh` | Builds `build/EdgePad.app` |
| `scripts/release.sh 1.2.0` | Makes the signed download and the list of versions. GitHub runs it for you, see below |
| `build/EdgePad.app/Contents/MacOS/EdgePad --selftest` | Plays simulated touches, checks the real volume, brightness and mute, then puts them back |
| `build/EdgePad.app/Contents/MacOS/EdgePad --snapshot <folder>` | Draws the settings and on-screen messages to PNG files |

`Sources/EdgePadCore` holds the logic that doesn't touch the system, and `Sources/EdgePad` the app itself.

To release a version, describe it in [CHANGELOG.md](CHANGELOG.md), then push a tag such as `v1.2.0`. GitHub builds, tests,
signs and publishes it, and everyone who downloaded EdgePad gets the update. Updates are installed by
[Sparkle](https://sparkle-project.org).

<details>
<summary><b>How the launch film was made</b></summary>
<br>

The film is code too. `launch/` draws every frame in 3D with [three.js](https://threejs.org), and each frame is the
average of 48 to 192 passes with slightly shifted lens and lights. That gives it real background blur, soft shadows and
motion blur.

- `film.js`: the shots, words and timing
- `laptop.js`, `figures.js`, `slack.js`, `screen.js`: the MacBook and what is on its screen
- `lens.js`: the camera and the lighting
- `audio/`: the prompt for the song, made with ElevenLabs, and the mix that makes it react to the picture
- `render.swift`: renders the parts and joins them

The wallpaper, app icons, song and other pictures in `launch/assets/` and `launch/audio/takes/` are not included, so the
film won't render from a fresh copy without adding your own. `swift keys.swift assets/keys` draws the symbols on the keys.

`showcase/` is an earlier, interactive 3D page. Run `python3 -m http.server 8765` in that folder and open
<http://localhost:8765>.

</details>

## License

The code is under the [MIT License](LICENSE): use it, change it, make it yours. The line icons in the film are from
[Lucide](https://lucide.dev) (ISC License). The app includes [Sparkle](https://sparkle-project.org) (MIT License).

EdgePad is not affiliated with Apple or Slack. Their names, logos and designs belong to them and are not covered by
the license.
