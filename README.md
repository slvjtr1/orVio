# orVio

<p align="center">
  <img src="assets/brand/orvio-emblem-primary.png" width="150" alt="orVio Emblem" />
</p>

<h3 align="center">Your Entertainment. One Place.</h3>

**orVio Beta 1.0.0 (Build 1)** is a **100% original, lightweight, native SwiftUI iOS 26+ media center** built from scratch — zero C/SDL2 wrappers, zero forced cloud accounts, zero legacy logos.

## Key Features
- **Native Apple Liquid Glass Navigation (iOS 26+):**
  - 5-tab floating capsule dock (**Home**, **Discover**, **Library**, **Calendar**, **Settings**) built on `GlassEffectContainer`, `.glassEffect()`, `.glassEffectID()`, and `.glassEffectTransition(.matchedGeometry)`.
  - Zero nested glass layers: stationary outer glass shell with a single persistent interactive morphing lens that glides smoothly on long-press and drag with RTL-safe measured bounds, haptics, cancel restoration, VoiceOver adjustable actions, Dynamic Type support, and Reduce Motion support.
- **Rich Entertainment Experience:**
  - **Home:** Paging hero carousel, Continue Watching, Trending Movies, Popular Series, Anime, New Movies/Series, Genre rows, Recently Watched, My Favorites, and working **See All** catalog browsing with sorting, genre filtering, and pagination.
  - **Discover & Search:** Pinned top search bar, debounced multi-add-on search, search history, and organized filter sheet (genre, period, minimum rating, sort order, watched status, provider).
  - **Library:** 9 filters with counts (`All`, `Watching`, `Watchlist`, `Favorites`, `Recent`, `Completed`, `Movies`, `Series`, `Anime`), inline search, sorting, per-episode watched tracking, and safe local JSON backup/restore.
  - **Calendar:** Verified upcoming and recently released dates from installed metadata add-ons for tracked Library series/anime.
- **Dual-Engine Cinema Player (`MobileVLCKit 3.7.5` + `AVPlayer`):**
  - Explicit `PlayerState` state machine, non-interactive UIKit video surfaces (`hitTest -> nil`) so controls stay 100% responsive before/during/after the first frame.
  - Cinematic artwork loading overlay with custom orVio burgundy/crimson arc loader, real stage labels, V-emblem fallback, and smooth first-frame crossfade.
  - Custom drag-to-seek timeline with buffered range bar and `--:--` placeholder until duration is known.
  - Dedicated **Audio**, **Subtitles** (Arabic RTL + UTF-8/Windows-1256 + ASS/SSA via VLC + sync delays), and **Advanced Settings** sheets, plus runtime **Landscape/Portrait** orientation switching, AirPlay, and PiP (AVPlayer).
- **100% Local-First & Account-Free:**
  - Powered directly by open add-on protocol URLs (`manifest.json`, `/catalog`, `/meta`, `/stream`, `/subtitles`). Ships with open `Cinemeta` metadata catalog only.
  - Includes optional one-time local Stremio migration and optional user-supplied Trakt integration (no embedded secrets, no required login).
- **8 Theme Presets:** Crimson *(default)*, Burgundy, Ruby, Purple, Sapphire, Emerald, Amber, Monochrome.

## Build (macOS / Xcode 26+)

```bash
brew install xcodegen
xcodegen generate
xcodebuild -project orVio.xcodeproj -scheme orVio -configuration Release -sdk iphoneos -arch arm64 CODE_SIGNING_ALLOWED=NO build
```

Or run the included GitHub Actions workflow (`macos-26-intel`).

> **Note:** Unsigned IPA builds are packaged for sideloading/signing tools (e.g., AltStore/SideStore/TrollStore/Xcode re-signing) and are not directly installable without signing.

## License

MIT License — see [LICENSE](LICENSE). Third-party acknowledgements (`MobileVLCKit` LGPL-2.1+) are listed in [THIRD_PARTY_LICENSES.md](THIRD_PARTY_LICENSES.md).
