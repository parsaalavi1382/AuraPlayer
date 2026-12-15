<div align="center">

<img src="assets/logo.png" alt="AuraPlayer Logo" width="110" />

# AuraPlayer

**A lightweight, offline-first cross-platform music player built with Flutter & Dart**  
*Complete v2 rewrite replacing the legacy Python/PyQt6 v1 implementation*

[![CI](https://github.com/parsaalavi1382/AuraPlayer/actions/workflows/ci.yml/badge.svg)](https://github.com/parsaalavi1382/AuraPlayer/actions/workflows/ci.yml)
[![Release](https://img.shields.io/badge/release-v2.0.0--beta.1-blue)](https://github.com/parsaalavi1382/AuraPlayer/releases)
[![Platforms](https://img.shields.io/badge/platforms-Windows%20%7C%20Android-lightgrey)](#platform-support)
[![License: GPL-3.0](https://img.shields.io/badge/License-GPL--3.0-green.svg)](LICENSE)

<p>
  <img src="docs/screenshots/desktop_library.png" alt="AuraPlayer Desktop Library" width="48%" />
  &nbsp;
  <img src="docs/screenshots/desktop_player.png" alt="AuraPlayer Desktop Player" width="48%" />
</p>
<p>
  <img src="docs/screenshots/mobile_library.jpg" alt="AuraPlayer Mobile Library" width="32%" />
  &nbsp;
  <img src="docs/screenshots/mobile_player.jpg" alt="AuraPlayer Mobile Player" width="32%" />
</p>

</div>

---

## Platform Support

| Platform | Status | Notes |
| --- | --- | --- |
| **Windows** | `Official Release (Tested)` | Installer (`.exe`) & Portable (`.zip`) in GitHub Releases. |
| **Android** | `Official Release (Tested)` | Direct `.apk` in GitHub Releases. |
| **Linux** | `Source Build / Community Help Wanted` | Builds from source; seeking community testing & packaging. |
| **macOS** | `Source Build / Community Help Wanted` | Builds from source; seeking community testing & entitlements/packaging help. |
| **iOS** | `Source Build / Community Help Wanted` | Builds from source; seeking community testing & signing/packaging help. |

---

## Key Features

### Word-by-Word Synced Lyrics & Built-in Editor
- Supports **`.ttml`** (syllable/word-level timing), **`.lrc`** (line-synced and enhanced word-level), **`.json`** timed lyrics, **`.txt`** plain lyrics, and **embedded** lyrics tags.
- Smooth spring-based word-by-word and syllable-level animation with background vocal rendering and instrumental interlude indicators.
- Built-in multi-format **Lyrics Editor** with live format detection, per-track active source override, and two-layer sidecar + embedded tag persistence.

<p align="center">
  <img src="docs/screenshots/lyrics_demo.gif" alt="AuraPlayer Word-by-Word Synced Lyrics Demo" width="75%" />
</p>

### Audio Engine & Library Management
- **Gapless playback** with a dual backend architecture: `media_kit` on desktop and `just_audio` on mobile.
- Multi-format audio support including **FLAC**, **WAV**, **M4A**, **MP3**, and **OGG**.
- Automatic missing-track recovery, fast alphabetical and date-added scrubbing, and resilient SQLite library caching.

### Embedded Metadata & Smart Organization
- Built-in **Track**, **Album**, and **Artist** metadata & cover art editor, including **deferred tag writing** for actively playing tracks so playback is never interrupted.
- Configurable **multi-artist** and **multi-genre** separator splitting with drag-and-drop chip reordering and inline editing.
- Custom playlists and smart playlists (Favorites, Recently Added, Most Played, etc.).

### Native OS Integration & Privacy
- **100% offline-first**: zero accounts, zero tracking, and zero telemetry.
- Native **Windows SMTC** (System Media Transport Controls) and **Android MediaSession** lock-screen/notification controls (including Shuffle and Repeat actions).
- Desktop keyboard shortcuts for playback, volume, search, and navigation.

---

## Installation

### Windows
1. Download **`AuraPlayer-v2.0.0-beta.1-windows-setup.exe`** (installer) or **`AuraPlayer-v2.0.0-beta.1-windows-portable.zip`** (portable) from [GitHub Releases](https://github.com/parsaalavi1382/AuraPlayer/releases).
2. If Windows Defender SmartScreen appears on unsigned beta binaries, click **More info** → **Run anyway**.

### Android
1. Download **`AuraPlayer-v2.0.0-beta.1-android.apk`** from [GitHub Releases](https://github.com/parsaalavi1382/AuraPlayer/releases).
2. Open the APK on your device and allow **Install unknown apps** for your browser or file manager if prompted.

---

## Building from Source

### Desktop (Windows / Linux / macOS)
```bash
git clone https://github.com/parsaalavi1382/AuraPlayer.git
cd AuraPlayer
flutter pub get
flutter test
```

Run on your target desktop platform:
```bash
# Windows
flutter run -d windows

# Linux (requires libmpv / mpv development libraries installed)
flutter run -d linux

# macOS
flutter run -d macos
```

### Mobile (Android / iOS)
```bash
# Android (connected device or emulator)
flutter run

# iOS (on macOS with Xcode configured)
flutter run -d ios
```

---

## Contributing & License

Contributions are warmly welcome! We are especially looking for community help testing and polishing **Linux**, **macOS**, and **iOS** builds, as well as beta feedback via [GitHub Issues](https://github.com/parsaalavi1382/AuraPlayer/issues) and [GitHub Discussions](https://github.com/parsaalavi1382/AuraPlayer/discussions).

- See [CONTRIBUTING.md](CONTRIBUTING.md) for local setup, architecture notes, and PR guidelines.
- See [CHANGELOG.md](CHANGELOG.md) for release history.

AuraPlayer is licensed under the **GNU General Public License v3.0** — see [LICENSE](LICENSE) for details.

### Acknowledgments
- Inspired by [Stash](https://github.com/rawnaldclark/Stash) for synced word-by-word lyrics rendering concepts.
