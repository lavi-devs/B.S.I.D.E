# Arquitectura del Proyecto: Reproductor de Música Local & LAN Sync

## 1. Stack Tecnológico
- **Framework:** Flutter (Dart) para Windows Desktop y Android.
- **Gestión de Estado:** `flutter_riverpod`.
- **Base de Datos Local:** SQLite mediante `drift`.
- **Reproducción de Audio:** `just_audio` + `just_audio_windows` / `audio_service`.
- **Descarga y Metadatos:** `youtube_explode_dart` (streams de audio), `audiotags` (lectura/escritura ID3), `http` (scraping de playlists).
- **Sincronización LAN:** `bonsoir` (descubrimiento mDNS) + `shelf` y `shelf_router` (servidor HTTP local P2P).

## 2. Estructura de Carpetas (`lib/`)
- `lib/data/`: Esquema de base de datos Drift (`database.dart`), modelos y DAOs.
- `lib/services/`:
  - `audio_player_service.dart`: Cola de reproducción y control de audio.
  - `playlist_importer_service.dart`: Extracción de metadatos desde URLs de Spotify/Apple Music y API de Deezer.
  - `downloader_service.dart`: Búsqueda en YouTube Music con filtro de duración (+-2s) y descarga.
  - `lan_sync_service.dart`: Descubrimiento mDNS y servidor HTTP para transferir archivos por Wi-Fi.
- `lib/state/`: Providers de Riverpod que conectan los servicios con la UI.
- `lib/ui/`: Pantallas adaptativas (Sidebar en Windows, BottomBar en Android) y barra de reproducción persistente.

## 3. Esquema de Base de Datos (Tablas en Drift)
1. **Songs**:
   - `id` (Text, Primary Key, UUID o ISRC)
   - `title` (Text), `artist` (Text), `album` (Text)
   - `durationSeconds` (Int)
   - `coverUrl` (Text, nullable), `localCoverPath` (Text, nullable)
   - `localFilePath` (Text, nullable)
   - `fileHash` (Text, nullable - SHA256 para verificar integridad en LAN)
   - `status` (Text: 'CLOUD_ONLY', 'DOWNLOADING', 'LOCAL')
   - `updatedAt` (DateTime)
2. **Playlists**:
   - `id` (Text, Primary Key), `name` (Text), `sourceUrl` (Text, nullable), `updatedAt` (DateTime)
3. **PlaylistSongs**:
   - `playlistId` (Text), `songId` (Text), `position` (Int)

## 4. Reglas de Código para el Asistente IA
- Todo acceso a disco o descarga debe ser asíncrono y manejar errores sin bloquear el hilo principal.
- Nunca mezclar lógica de negocio ni consultas SQL dentro de widgets en `lib/ui/`.
- Respetar estrictamente los nombres de archivos y columnas definidos en este documento.