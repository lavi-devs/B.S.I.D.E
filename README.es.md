# B.S.I.D.E.

**Beyond Streaming: Independent, Direct, Effortless**

Español · [English](README.md)

B.S.I.D.E. es un reproductor y gestor de música privado para **Windows** y **Android**. Funciona primero sin conexión: tu biblioteca vive en tus propios dispositivos, en una base de datos local, sin cuentas ni nube. Gestiona una biblioteca local e híbrida (archivos locales más elementos de fuentes compatibles con [yt-dlp](https://github.com/yt-dlp/yt-dlp)) y sincroniza la biblioteca entre el PC y el móvil directamente por la red local.

> **Tu responsabilidad.** Eres responsable de tener los derechos sobre el contenido que añadas, descargues o sincronices con esta aplicación. B.S.I.D.E. es un reproductor y gestor de biblioteca, y no otorga ningún derecho sobre contenido de terceros.

## Capturas

### Android

<p align="center">
  <img src="fastlane/metadata/android/en-US/images/phoneScreenshots/01_player.png" width="200" alt="Reproductor" />
  <img src="fastlane/metadata/android/en-US/images/phoneScreenshots/02_library.png" width="200" alt="Biblioteca" />
  <img src="fastlane/metadata/android/en-US/images/phoneScreenshots/03_menu.png" width="200" alt="Menú" />
  <img src="fastlane/metadata/android/en-US/images/phoneScreenshots/04_config.png" width="200" alt="Configuración" />
</p>

### Escritorio (Windows)

<p align="center">
  <img src="docs/screenshots/desktop_windows.png" width="760" alt="B.S.I.D.E. en Windows" />
</p>

## Características

| Característica | Windows | Android |
|---|:---:|:---:|
| Biblioteca local (MP3, FLAC, M4A, WAV, OGG, Opus) con lectura de etiquetas | ✅ | ✅ |
| Biblioteca híbrida: elementos de fuentes compatibles con yt-dlp, guardados sin conexión | ✅ | ✅ |
| Playlists y carpetas, cola, temporizador de apagado | ✅ | ✅ |
| Crossfade con doble reproductor (0–12 s) | ✅ | ✅ |
| Letras sincronizadas (LRCLIB o un `.lrc` junto al audio) | ✅ | ✅ |
| Búsqueda online y enriquecimiento de metadatos y portadas | ✅ | ✅ |
| Sincronización directa PC ↔ móvil en la red local | ✅ | ✅ |
| **Ecualizador** | ❌ aún no disponible | ✅ |
| **Normalizar volumen** (realce de +5 dB con limitador) | ❌ aún no disponible | ✅ |
| Saltar silencios, pausar al desconectar auriculares | – | ✅ |
| Mostrar el QR de emparejamiento | ✅ | ✅ |
| Escanear el QR de emparejamiento | – | ✅ |

El ecualizador y el realce de volumen usan los efectos de audio nativos de Android. El motor de audio de Windows que usa la aplicación no tiene equivalente, así que Windows muestra un aviso explicativo en lugar de un control que no hace nada.

Idiomas de la interfaz: español (es-ES), inglés y alemán.

### Modo solo offline

*Ajustes → Modo solo offline* detiene toda consulta online: búsqueda online, enriquecimiento de metadatos y portadas, y descarga de letras. La biblioteca, la reproducción y la sincronización por red local siguen funcionando.

### Sincronización por red local

- El PC ejecuta un pequeño servidor HTTP (TCP `45890`) y se anuncia por UDP (`45891`) en la red local.
- Los dispositivos se emparejan con un PIN de 6 dígitos, válido 5 minutos, o escaneando un código QR. Tras emparejar, cada dispositivo usa un token privado.
- Nada pasa por un servidor nuestro: no existe.
- **Firewall de Windows.** El instalador tiene una tarea opcional, marcada por defecto, que crea dos reglas *entrantes* para `mi_musica_app.exe`: TCP 45890 y UDP 45891, limitadas a la **subred local** y solo a redes **Privadas**. Pide permiso de administrador solo para ese paso, y el desinstalador elimina las reglas. Si Android no encuentra tu PC, comprueba que tu red Wi-Fi o Ethernet esté configurada como **Privada** en Windows.

### Acceso a la red y privacidad

La aplicación no tiene cuentas, analítica ni anuncios. Según lo que uses, puede conectarse a:

| Servicio | Para qué |
|---|---|
| API de Deezer, iTunes Search | Búsqueda online, metadatos y portadas |
| LRCLIB | Letras sincronizadas y sin sincronizar |
| Página pública de inserción de Spotify, Deezer | Importar la lista de canciones de una URL pública de playlist |
| yt-dlp (y los sitios que soporta) | Añadir y descargar elementos de fuentes compatibles |
| Releases de GitHub | Descargar y actualizar el motor `yt-dlp` |

En Android, el motor yt-dlp puede actualizarse antes de reintentar tras una descarga fallida. Puedes desactivarlo en *Ajustes* (la build de F-Droid lo trae desactivado). Usa el modo solo offline para evitar todas las consultas online.

## Descarga

Las builds las genera GitHub Actions (`.github/workflows/build.yml`): un instalador de Windows (`BSIDE_Setup.exe`), una carpeta portable de Windows y un APK de Android. Los instaladores aún no están firmados.

## Compilar desde el código

Requisitos:

- [Flutter](https://docs.flutter.dev/get-started/install) **3.50.0** (Dart 3.14), fijado en `pubspec.yaml`
- Windows: Visual Studio con *Desarrollo para el escritorio con C++*. Los paquetes `flutter_zxing` y `sqlite3` compilan código nativo con build hooks, así que hace falta un compilador de C/C++ para `flutter run`, `flutter build` y también `flutter test`.
- Android: Android SDK y la versión de NDK que seleccione Flutter, JDK 17
- Opcional: [Inno Setup 6](https://jrsoftware.org/isinfo.php) para generar el instalador de Windows

```bash
flutter pub get
dart run build_runner build --delete-conflicting-outputs   # genera el código de Drift

flutter analyze
flutter test

flutter run -d windows
flutter build windows --release
flutter build apk --release

# Instalador de Windows (versión sin el sufijo +build)
iscc /DMyAppVersion=1.0.0 installer/mi_musica.iss
```

Las notas específicas de F-Droid están en [docs/FDROID.md](docs/FDROID.md).

## Estructura del proyecto

```
lib/
  data/       Base de datos Drift (SQLite) y código generado
  services/   Motor de audio, descargas, escáner, letras, metadatos, sincronización LAN, ajustes, traducciones
  state/      Providers de Riverpod
  ui/         Pantallas y widgets (diseños de escritorio y móvil)
android/      Runner de Android (Kotlin: servicio de descargas, notificación de letra)
windows/      Runner de Windows
installer/    Script de Inno Setup
fastlane/     Metadatos de tienda para F-Droid
docs/         Documentación adicional
test/         Tests unitarios
```

Más detalle en [ARCHITECTURE.md](ARCHITECTURE.md).

## Licencia

B.S.I.D.E. es software libre bajo la **GNU General Public License v3.0 o posterior** (ver [LICENSE](LICENSE)). Usa bibliotecas de código abierto con sus propias licencias, entre ellas `youtubedl-android` (GPL-3.0), `flutter_zxing` (MIT) y `zxing-cpp` (Apache-2.0).
