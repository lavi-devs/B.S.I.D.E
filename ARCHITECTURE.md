# Arquitectura de B.S.I.D.E.

## 1. Stack
- **Framework:** Flutter 3.50.0 / Dart 3.14 para Windows Desktop y Android.
- **Estado:** `flutter_riverpod` (providers en `lib/state/providers.dart`).
- **Base de datos:** SQLite con `drift`. Archivo `mi_musica_db.sqlite`, `schemaVersion 4`. El nombre del archivo y las migraciones no se pueden romper: contienen la biblioteca de los usuarios actuales.
- **Audio:** `just_audio` con dos reproductores (doble deck) para crossfade simétrico de 0 a 12 s. En Android: `audio_service`, `AndroidEqualizer` y `AndroidLoudnessEnhancer`. En Windows: `just_audio_windows`, sin ecualizador ni realce de volumen.
- **Metadatos locales:** `audio_metadata_reader`.
- **Fuentes online y descargas:** `yt-dlp`. En Windows se descarga `yt-dlp.exe` a la carpeta de datos de la aplicación. En Android se usa `youtubedl-android` (Gradle) a través de un `MethodChannel`. `youtube_explode_dart` busca candidatos por duración.
- **Búsqueda y metadatos online:** APIs públicas de Deezer e iTunes Search, letras de LRCLIB. Todo se corta con el modo solo offline.
- **Sincronización PC ↔ móvil:** servidor HTTP propio con `dart:io` (TCP `45890`) y descubrimiento por UDP (`45891`). Emparejamiento por PIN de 6 dígitos o QR. Mostrar el QR: `qr_flutter`. Escanearlo (solo Android): `flutter_zxing` (zxing-cpp, sin ML Kit ni Google Play Services).
- **Ventana de escritorio:** `window_manager`.

## 2. Estructura de `lib/`
- `lib/main.dart`: arranque, ventana de escritorio y tema.
- `lib/data/`: esquema Drift (`database.dart`) y código generado (`database.g.dart`).
- `lib/services/`:
  - `audio_player_service.dart`: cola, doble deck, crossfade, efectos de Android y notificación multimedia.
  - `downloader_service.dart`: descargas con yt-dlp (Windows por proceso, Android por canal nativo).
  - `local_scanner_service.dart`: importación de carpetas de música.
  - `playlist_importer_service.dart`: importación de playlists públicas.
  - `online_search_service.dart`, `metadata_service.dart`, `lyrics_service.dart`: consultas online.
  - `sync_service.dart`: servidor HTTP, descubrimiento UDP, emparejamiento y fusión de bibliotecas.
  - `app_settings_service.dart`: ajustes persistidos en `app_settings.json`.
  - `app_localizations.dart`: textos en `es-ES`, `en` y `de` (`AppStrings.t`).
  - `equalizer_model.dart`, `sleep_timer_service.dart`.
- `lib/state/`: providers de Riverpod que conectan servicios y UI.
- `lib/ui/`: pantallas adaptativas (barra lateral en escritorio, navegación inferior en móvil).

## 3. Código nativo
- `android/app/src/main/kotlin/io/github/lavidevs/bside/`: `MainActivity` (canales `mi_musica/yt_dlp` y `mi_musica/lyrics_notification`), servicio en primer plano de descargas y notificación de letra.
- `windows/runner/`: runner de Windows. `Runner.rc` define `CompanyName` y `ProductName`, que determinan la carpeta de datos (`%APPDATA%\<CompanyName>\<ProductName>`). Cambiarlos hace que la aplicación no encuentre la biblioteca existente.
- `installer/mi_musica.iss`: instalador de Inno Setup, con tarea opcional de reglas del Firewall (solo red privada).

## 4. Identificadores que no deben cambiar sin una migración
- `mi_musica_db.sqlite` y `schemaVersion`.
- `AppId` de Inno Setup.
- Nombre del paquete Dart (`mi_musica_app`) y del ejecutable de Windows (`mi_musica_app.exe`).
- Payload del QR (`mi_musica_sync`) y nombres de los `MethodChannel`.
- Carpeta de descargas por defecto `MiMusicaDownloads`.
- `applicationId` de Android (`io.github.lavidevs.bside`) una vez publicada la app.

## 5. Reglas de código
- Todo texto visible nuevo se añade a la vez en `es-ES`, `en` y `de`. `test/translations_test.dart` comprueba que los tres tienen las mismas claves.
- No se muestran controles que no hagan nada en una plataforma: se implementa o se muestra un aviso traducido.
- Acceso a disco, red y descargas, siempre asíncrono y con manejo de errores.
- Sin lógica de negocio ni consultas SQL dentro de widgets de `lib/ui/`.
- Tras cambiar código Dart: `flutter analyze` y `flutter test`.
