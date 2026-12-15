# Changelog

All notable changes to **AuraPlayer** will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [2.0.0-beta.1] - 2026-12-15

### Changed
- Complete architectural rewrite from Python/PyQt6 (`v1.x`) to **Flutter & Dart** (`v2.0.0-beta.1`).

### Added
- **Dual Audio Engine:** Gapless playback powered by `media_kit` on desktop and `just_audio` + `audio_session` on mobile, supporting `FLAC`, `WAV`, `M4A`, `MP3`, and `OGG`.
- **Word-by-Word Synced Lyrics & Built-in Editor:** Support for `.ttml` (syllable/word-level), `.lrc` (line-synced and enhanced), `.json`, `.txt`, and embedded lyrics tags, plus an in-app multi-format lyrics editor.
- **Embedded Metadata & Artwork Editor:** Track, album, and artist metadata/cover editing with a persistent deferred tag-write queue for actively playing tracks.
- **Library & Organization:** Configurable multi-artist and multi-genre separator splitting, custom and smart playlists, and automatic missing-track recovery.
- **Native OS Integration:** Windows SMTC and Android MediaSession lock-screen/notification controls (including Shuffle and Repeat actions).
- **Testing & CI/CD:** 81 automated unit and widget tests, plus GitHub Actions workflows for CI (`ci.yml`) and multi-platform releases (`release.yml`).

### Known Limitations
- Pre-built release binaries are currently provided for **Windows** (`.exe` installer and `.zip` portable) and **Android** (`.apk`).
- **Linux**, **macOS**, and **iOS** are available as source builds awaiting community testing and packaging.
