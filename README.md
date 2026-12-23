<p align="center">
  <img src="docs/icon.png" width="128" alt="buds6pro for mac icon">
</p>

<h1 align="center">buds6pro for mac</h1>

<p align="center">
  <b>A native macOS menu bar app for the Redmi Buds 6 Pro.</b><br>
  Battery, noise control, volume and now playing, in one small panel.
</p>

<p align="center">
  <a href="https://github.com/acrcase/buds6pro-for-mac/releases/latest"><img src="https://img.shields.io/github/v/release/acrcase/buds6pro-for-mac?label=download&color=0a84ff" alt="Download"></a>
  <img src="https://img.shields.io/badge/macOS-15%2B-111?logo=apple" alt="macOS 15+">
  <img src="https://img.shields.io/badge/Swift-6.2-f05138?logo=swift&logoColor=white" alt="Swift 6.2">
  <img src="https://img.shields.io/badge/Intel%20%2B%20Apple%20Silicon-universal-555" alt="Universal">
  <img src="https://img.shields.io/badge/dependencies-0-2ea44f" alt="No dependencies">
</p>

<p align="center">
  <a href="https://acrcase.github.io/buds6pro-for-mac/"><b>Website</b></a> ·
  <a href="https://github.com/acrcase/buds6pro-for-mac/releases/latest"><b>Download</b></a> ·
  <a href="KULLANIM.md"><b>Türkçe kılavuz</b></a>
</p>

<p align="center">
  <img src="docs/dark.png" width="340" alt="Panel in dark mode">
  &nbsp;&nbsp;
  <img src="docs/light.png" width="340" alt="Panel in light mode">
</p>

Xiaomi ships a companion app for phones, but nothing for the Mac. On a Mac the buds are just
a Bluetooth headset: no battery per earbud, no way to switch noise cancelling. This app talks to
the buds directly over Bluetooth and puts all of that in the menu bar.

> The app's interface is in **Turkish**. A full Turkish user guide is in [KULLANIM.md](KULLANIM.md).

## Features

| | |
| --- | --- |
| 🔋 **Battery** | Left, right and case, each with its own ring. Shows which bud is charging. Optional percentage next to the menu bar icon (the lower of the two buds). |
| 🎧 **Noise control** | Switch between Transparency, Off and Noise Cancelling. The highlighted mode is the one read back from the buds, not a guess. |
| 🧊 **Live 3D model** | The case and earbuds are drawn in 3D and follow what the buds report: in the case, out, lid open or closed. Drag to rotate, click the case to move the lid. |
| 🔊 **Volume** | One slider for the active output (the buds or the Mac speaker). Mute remembers your last level per output. |
| 🎵 **Now playing** | Spotify and Apple Music with cover art, seek bar and previous / play / next. Small sound waves come out of the buds while music plays. |
| ▶️ **YouTube in Chrome** | Shows the video playing in a normal Chrome window. An optional bundled Chrome extension adds play/pause, seek and skip. |
| 🚀 **Launch at login** | One click, through Apple's Service Management. |
| ♿ **Reduce Motion** | Animations step aside when macOS Reduce Motion is on. |

## Install

1. Download **buds6pro-for-mac-2.1.6-universal.zip** from the [latest release](https://github.com/acrcase/buds6pro-for-mac/releases/latest) and unzip it.
2. Move **buds6pro for mac.app** to your Applications folder.
3. The app is not notarized, so macOS blocks the first launch. Open it once, then go to
   **System Settings → Privacy & Security** and click **Open Anyway**.
   Or, in Terminal:
   ```sh
   xattr -dr com.apple.quarantine "/Applications/buds6pro for mac.app"
   ```
4. Pair the buds with your Mac (the Bluetooth name must be **Redmi Buds 6 Pro**), open the app and allow Bluetooth access.
5. Click the earbuds icon in the menu bar. Right-click it for settings.

> If the panel says "audio only", close the Xiaomi Earbuds app on your phone and refresh.
> The buds accept only one control connection at a time.

## Privacy

- No account, no analytics, no tracking. Nothing about you leaves the Mac.
- The only network requests are Spotify cover images and YouTube thumbnails (only the video ID is sent to `i.ytimg.com`).
- Song history, tab addresses and the Bluetooth address are never written to disk.
- The sound waves follow playback state. The microphone is never used.
- Chrome tab reading uses macOS Automation and skips incognito windows.

## How it works

The buds speak a small binary protocol (RCSP) over a Bluetooth Classic RFCOMM channel. The app
opens that channel with `IOBluetooth`, reads battery, placement and noise mode, and writes mode
changes back. The rest is plain Apple frameworks: SwiftUI and AppKit for the panel, SceneKit for
the 3D model, CoreAudio for volume, Apple Events for Spotify, Music and Chrome, and Chrome Native
Messaging for the optional YouTube controls.

```
Buds6ProForMac.swift   app entry, menu bar item, panel window
Buds.swift             Bluetooth connection (RFCOMM) and device state
Wire.swift             protocol encoding and decoding
Model.swift            3D case and earbuds (SceneKit)
Panel.swift            the SwiftUI panel
Volume.swift           output device and volume (CoreAudio)
Media.swift            Spotify, Apple Music and YouTube sources
Playback.swift         now playing card
Bridge.swift           native messaging host for the Chrome extension
YouTube/               the optional Chrome extension
```

About 3,400 lines of Swift and JavaScript. No packages, no Xcode project.

## Build from source

Needs Xcode with Swift 6.2 and macOS 15 or later.

```sh
git clone https://github.com/acrcase/buds6pro-for-mac.git
cd buds6pro-for-mac
./build.sh            # builds "buds6pro for mac.app" for this Mac, signed locally
```

Tests (none of them send commands to the buds):

```sh
swiftc Wire.swift Tests.swift -o /tmp/buds-wire && /tmp/buds-wire
swiftc Model.swift Wire.swift Buds.swift PoseTests.swift -o /tmp/buds-pose && /tmp/buds-pose
swiftc Model.swift MotionTests.swift -o /tmp/buds-motion && /tmp/buds-motion
swiftc Media.swift PlaybackTests.swift -o /tmp/buds-play && /tmp/buds-play
swiftc Media.swift YouTubeTests.swift -o /tmp/buds-video && /tmp/buds-video
```

## Credits

- Protocol research: [creeperkafasi/redmi-buds-linux](https://github.com/creeperkafasi/redmi-buds-linux) ([PROTOCOL.md](https://github.com/creeperkafasi/redmi-buds-linux/blob/main/PROTOCOL.md), [channel and mode check](https://github.com/creeperkafasi/redmi-buds-linux/pull/5)) and [BudsLink](https://maniacx.github.io/BudsLink/redmi).
- Product image used in the icon: [Xiaomi, Redmi Buds 6 Pro specs](https://www.mi.com/global/product/redmi-buds-6-pro/specs/).

## Disclaimer

MIT licensed (the Xiaomi product image is not covered). An independent project. Not made, endorsed or supported by Xiaomi. Redmi and Xiaomi are
trademarks of their owners. Use at your own risk.
