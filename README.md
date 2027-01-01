# orVio

<p align="center">
  <img src="assets/brand/orvio-emblem-primary.png" width="150" alt="orVio Emblem" />
</p>

<h3 align="center">Your Entertainment. One Place.</h3>

**orVio 2.0.0** is a **100% original, pure SwiftUI iOS 26+ media center** combining the best lessons from native C/media-center apps (smart best-stream scoring, learned format refusal, offline downloads, seek previews, per-title language memory, taste marks, pro gestures) with Apple’s real native **Liquid Glass** design — zero forced accounts, zero legacy logos, zero GPL bloat.

## What’s New in 2.0.0
- **1-Tap “Play Best” Smart Stream Picker (`SmartStreamPicker`):**
  - Scores every add-on source deterministically against preferred audio language, quality cap (`Auto` / `4K` / `1080p` / `720p`), HDR preference, container/codec quality, CAM/junk filtering, and **learned format refusal memory** (automatically avoids formats that fail repeatedly until cleared or succeeding again, and skips failed session URLs).
  - Sources tray now includes **Add-on provider pill tabs**, a **BEST** badge, and **1-tap Offline Download** buttons.
- **Offline Direct Downloads (`DownloadManager`):**
  - Native `URLSessionDownloadTask` downloads with pause/resume (`resumeData`), live progress & speed, and offline `file://` playback right inside **Library → Downloads** and visible in the iOS **Files** app (`Documents/orVioDownloads`).
- **Live Scrubbing Seek Previews (`SeekPreviewGenerator`):**
  - Floating preview bubble above the timeline showing keyframe thumbnails (via `AVAssetImageGenerator` for direct/offline MP4/MOV/HLS) plus timestamp and `+/-` delta.
- **Pro Player Gestures & Up-Next Experience:**
  - Double-tap left/right to seek with animated HUD pill, pinch to toggle Fit/Fill, **Controls Lock** button (`Tap to Unlock`), floating **Up Next** episode card, **per-title audio/subtitle language memory**, subtitle format tags (`ASS`, `PGS`, `VobSub`, `SRT`, `VTT`, `RTL`), and subtitle scaling up to **300%**.
- **Local Taste Marks:**
  - **Love / Like / Not for me** ratings on details and after finishing playback (100% local); titles marked **Not for me** are hidden automatically from Home discovery rows.
- **Native Liquid Glass 5-Tab Navigation:**
  - Continuous peer-layered `GlassEffectContainer` floating dock (**Home**, **Discover**, **Library**, **Calendar**, **Settings**) with single morphing selection lens, RTL-safe long-press-and-drag gliding, haptics, and full accessibility.

## Build (macOS / Xcode 26+)

```bash
brew install xcodegen
xcodegen generate
xcodebuild -project orVio.xcodeproj -scheme orVio -configuration Release -sdk iphoneos -arch arm64 CODE_SIGNING_ALLOWED=NO build
```

> **Note:** Unsigned IPA builds are packaged for signing/sideloading tools (AltStore, SideStore, TrollStore, or Xcode re-signing).

## License

MIT License — see [LICENSE](LICENSE). Third-party acknowledgements (`MobileVLCKit` LGPL-2.1+) are listed in [THIRD_PARTY_LICENSES.md](THIRD_PARTY_LICENSES.md).
