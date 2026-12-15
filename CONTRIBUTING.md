# Contributing to AuraPlayer

Thank you for your interest in contributing to **AuraPlayer**!

## How to Contribute

- **Bug Reports & Feature Requests:** Open an issue using the templates in [GitHub Issues](https://github.com/parsaalavi1382/AuraPlayer/issues) or start a conversation in [GitHub Discussions](https://github.com/parsaalavi1382/AuraPlayer/discussions).
- **Pull Requests:** Bug fixes, tests, documentation improvements, and especially **Linux**, **macOS**, and **iOS** testing and native packaging polish are very welcome.

## Local Development Setup

```bash
git clone https://github.com/parsaalavi1382/AuraPlayer.git
cd AuraPlayer
flutter pub get
flutter analyze
flutter test
```

### Desktop Native Prerequisites
- **Linux:** Ensure `libmpv` / `mpv` development libraries (`libmpv-dev` on Debian/Ubuntu) and standard GTK3 build dependencies are installed for `media_kit`.
- **Windows:** Visual Studio Build Tools with C++ Desktop Development workload.
- **macOS / iOS:** Xcode and CocoaPods.

## Codebase Architecture Map

- **Shared Modules:**
  - `lib/ui/` — Views, overlays, player widgets, lyrics UI, and settings.
  - `lib/core/lyrics/` — `.ttml`, `.lrc`, `.json` parsers, motion math, and sidecar/embedded lyrics storage.
  - `lib/core/metadata/` — Tag scanning, embedded metadata/cover writers, and deferred tag-write queue.
  - `lib/core/database/` — SQLite persistence (`app_database.dart`).
- **Platform-Specific Bridges & Runners:**
  - `lib/core/audio/desktop_media_kit_bridge.dart` — Desktop `media_kit` playback & gapless windowing.
  - `lib/core/audio/mobile_just_audio_bridge.dart` — Mobile `just_audio` & `audio_session` integration.
  - `lib/core/audio/aura_audio_handler.dart` — Android `audio_service` MediaSession notification controls.
  - `windows/`, `android/`, `linux/`, `macos/`, `ios/` — Native platform runners and build configurations.

## Pull Request Guidelines

1. **Isolate Platform Changes:** Guard Linux/macOS/iOS changes behind explicit platform checks (`Platform.isLinux`, `Platform.isMacOS`, `Platform.isIOS`) without regressing Windows or Android.
2. **Keep Checks Green:** `flutter analyze` must pass with **0 issues** and `flutter test` must pass cleanly.
3. **Add Tests:** Include unit or widget tests in `test/` for new logic in `lib/core/` or UI behavior changes.
4. **Clean Diffs:** Keep PRs focused and never commit local build artifacts, `.env` files, or signing keys.

## Code of Conduct

Please keep all issues, discussions, and code reviews constructive, respectful, and welcoming to contributors of all experience levels.
