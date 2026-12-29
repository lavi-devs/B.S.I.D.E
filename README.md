# B.S.I.D.E.

**Beyond Streaming: Independent, Direct, Effortless**

[Español](README.es.md) · English

B.S.I.D.E. is a private music player and library manager for **Windows** and **Android**. It is offline-first: your library lives on your own devices, in a local database, with no accounts and no cloud. It can manage a local library and a hybrid one (local files plus items from sources supported by [yt-dlp](https://github.com/yt-dlp/yt-dlp)), and it syncs your library between your PC and your phone directly over your local network.

> **Your responsibility.** You are responsible for having the rights to any content you add, download or sync with this app. B.S.I.D.E. is a player and library manager, and it does not grant any right over third-party content.

## Screenshots

### Android

<p align="center">
  <img src="fastlane/metadata/android/en-US/images/phoneScreenshots/01_player.png" width="200" alt="Player" />
  <img src="fastlane/metadata/android/en-US/images/phoneScreenshots/02_library.png" width="200" alt="Library" />
  <img src="fastlane/metadata/android/en-US/images/phoneScreenshots/03_menu.png" width="200" alt="Menu" />
  <img src="fastlane/metadata/android/en-US/images/phoneScreenshots/04_config.png" width="200" alt="Settings" />
</p>

### Desktop (Windows)

<p align="center">
  <img src="docs/screenshots/desktop_windows.png" width="760" alt="B.S.I.D.E. on Windows" />
</p>

## Features

| Feature | Windows | Android |
|---|:---:|:---:|
| Local library (MP3, FLAC, M4A, WAV, OGG, Opus) with tag reading | ✅ | ✅ |
| Hybrid library: items from sources supported by yt-dlp, kept offline | ✅ | ✅ |
| Playlists and folders, queue, sleep timer | ✅ | ✅ |
| Dual-deck crossfade (0–12 s) | ✅ | ✅ |
| Synced lyrics (LRCLIB or a `.lrc` file next to the audio) | ✅ | ✅ |
| Online search and metadata/cover enrichment | ✅ | ✅ |
| Direct PC ↔ phone sync on the local network | ✅ | ✅ |
| **Equalizer** | ❌ not available yet | ✅ |
| **Normalize volume** (+5 dB loudness boost with limiter) | ❌ not available yet | ✅ |
| Skip silences, pause on headphone disconnect | – | ✅ |
| Show the pairing QR code | ✅ | ✅ |
| Scan the pairing QR code | – | ✅ |

The equalizer and the volume boost use Android's native audio effects. The Windows audio engine used by the app has no equivalent, so Windows shows an explanatory notice instead of a control that does nothing.

Interface languages: Spanish (es-ES), English and German.

### Offline-only mode

*Settings → Offline-only mode* stops every online lookup: online search, metadata and cover enrichment, and lyrics downloads. Your library, playback and local network sync keep working.

### Local network sync

- The PC runs a small HTTP server (TCP `45890`) and announces itself over UDP (`45891`) on the local network.
- Devices pair with a 6-digit PIN, valid for 5 minutes, or by scanning a QR code. After pairing, each device uses a private token.
- Nothing goes through a server of ours: there is none.
- **Windows Firewall.** The installer has an optional, pre-selected task that creates two *inbound* rules for `mi_musica_app.exe`: TCP 45890 and UDP 45891, limited to the **local subnet** and to **Private** networks only. It asks for administrator permission only for that step, and the uninstaller removes the rules. If Android cannot find your PC, check that your Wi-Fi or Ethernet network is set to **Private** in Windows.

### Network access and privacy

The app has no accounts, analytics or ads. Depending on what you use, it may contact:

| Service | Used for |
|---|---|
| Deezer API, iTunes Search | Online search, album/cover metadata |
| LRCLIB | Synced and plain lyrics |
| Spotify public embed page, Deezer | Importing the track list of a public playlist URL |
| yt-dlp (and the sites it supports) | Adding and downloading items from supported sources |
| GitHub releases | Downloading and updating the `yt-dlp` engine |

On Android, the yt-dlp engine can update itself before a retry after a failed download. You can turn this off in *Settings* (the F-Droid build ships with it off). Use the offline-only mode to avoid all online lookups.

## Download

Builds are produced by GitHub Actions (`.github/workflows/build.yml`): a Windows installer (`BSIDE_Setup.exe`), a portable Windows folder and an Android APK. Installers are not code-signed yet.

## Building from source

Requirements:

- [Flutter](https://docs.flutter.dev/get-started/install) **3.50.0** (Dart 3.14), pinned in `pubspec.yaml`
- Windows: Visual Studio with *Desktop development with C++*. The `flutter_zxing` and `sqlite3` packages compile native code with build hooks, so a C/C++ compiler is needed for `flutter run`, `flutter build` and also `flutter test`.
- Android: Android SDK and the NDK version Flutter selects, JDK 17
- Optional: [Inno Setup 6](https://jrsoftware.org/isinfo.php) to build the Windows installer

```bash
flutter pub get
dart run build_runner build --delete-conflicting-outputs   # generates the Drift code

flutter analyze
flutter test

flutter run -d windows
flutter build windows --release
flutter build apk --release

# Windows installer (version without the +build suffix)
iscc /DMyAppVersion=1.0.0 installer/mi_musica.iss
```

F-Droid specific notes are in [docs/FDROID.md](docs/FDROID.md).

## Project structure

```
lib/
  data/       Drift database (SQLite) and generated code
  services/   Audio engine, downloads, scanner, lyrics, metadata, LAN sync, settings, translations
  state/      Riverpod providers
  ui/         Screens and widgets (desktop and mobile layouts)
android/      Android runner (Kotlin: download service, lyrics notification)
windows/      Windows runner
installer/    Inno Setup script
fastlane/     Store metadata for F-Droid
docs/         Extra documentation
test/         Unit tests
```

More detail in [ARCHITECTURE.md](ARCHITECTURE.md).

## License

B.S.I.D.E. is free software under the **GNU General Public License v3.0 or later** (see [LICENSE](LICENSE)). It uses open source libraries under their own licenses, including `youtubedl-android` (GPL-3.0), `flutter_zxing` (MIT) and `zxing-cpp` (Apache-2.0).
