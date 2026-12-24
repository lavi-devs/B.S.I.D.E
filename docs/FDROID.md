# Notas para publicar B.S.I.D.E. en F-Droid

Estado: **preparado, no enviado**. Estas notas sirven de base para escribir la receta en `fdroiddata`. Lo marcado como *sin probar* no se ha verificado en un servidor de F-Droid.

## Identidad
- `applicationId` / `namespace`: `io.github.lavidevs.bside`.
- Licencia: GPL-3.0-or-later (`LICENSE`).
- Repositorio: <https://github.com/lavi-devs/B.S.I.D.E>.
- Metadatos de tienda: `fastlane/metadata/android/{en-US,es-ES,de-DE}/` (título, descripción corta de máximo 80 caracteres, descripción completa y `changelogs/1.txt`, cuyo nombre es el `versionCode`; hay que crear uno nuevo por cada versión).
- **Pendiente de aportar (imágenes):** `images/icon.png` (512×512), `images/featureGraphic.png` (opcional) e `images/phoneScreenshots/1.png`, `2.png`... en cada idioma o al menos en `en-US`. No se generan automáticamente.
- `versionCode` y `versionName` salen de `version:` en `pubspec.yaml` (`1.0.0+1`).

## Qué se ha comprobado en el código
- No hay Google Play Services, Firebase, anuncios ni analítica en `pubspec.lock` ni en Gradle.
- El escáner QR de Android usa `flutter_zxing` (zxing-cpp). No usa ML Kit. `mobile_scanner` se eliminó.
- El manifiesto elimina `RECORD_AUDIO` y `WRITE_EXTERNAL_STORAGE`, que añade el plugin de cámara. `CAMERA` se conserva solo para el escáner, y la cámara es opcional (`uses-feature ... required="false"`).
- No se piden `MANAGE_EXTERNAL_STORAGE` ni permisos de ejecución al arrancar, salvo `POST_NOTIFICATIONS`.
- `build.gradle.kts` desactiva `dependenciesInfo` (el bloque de metadatos cifrado con clave de Google).

Para volver a comprobar los permisos finales tras una build:

```
build/app/intermediates/merged_manifest/release/**/AndroidManifest.xml
```

## Requisitos de compilación
- **Flutter 3.50.0**, fijado en `environment.flutter` de `pubspec.yaml`.
- **JDK 17** y el **Android SDK / NDK** que seleccione Flutter (`flutter.ndkVersion`).
- **`flutter_zxing` 4.2.0**: no usa CMake ni `externalNativeBuild` de Gradle. Un build hook compila zxing-cpp desde el código incluido en el paquete con `native_toolchain_c`, y solo necesita el NDK. No descarga binarios.
- **`sqlite3` 3.9.x**: su build hook descarga por defecto bibliotecas precompiladas de GitHub. F-Droid compila desde el código fuente, así que hay que compilar SQLite. Según la documentación del paquete, se hace con una sección en `pubspec.yaml` que la receta puede añadir en `prebuild`:

  ```yaml
  hooks:
    user_defines:
      sqlite3:
        source: source
        path: path/to/sqlite3.c   # amalgamación de SQLite descargada y verificada por la receta
  ```

  *Sin probar:* de dónde se obtiene `sqlite3.c` (srclib con hash) y las opciones de compilación equivalentes a las de la build por defecto.
- Los archivos generados de Drift (`database.g.dart`) están versionados, pero la receta puede regenerarlos con `dart run build_runner build --delete-conflicting-outputs`.

## Opciones de compilación para F-Droid
- Desactivar la actualización automática de yt-dlp en Android:

  ```
  flutter build apk --release --dart-define=BSIDE_YTDLP_AUTO_UPDATE=false
  ```

  El ajuste sigue disponible para el usuario en *Ajustes*, y el botón *Actualizar yt-dlp* funciona igual.
- Para generar un APK por ABI, Flutter ofrece `--split-per-abi` o `--target-platform android-arm64`. *Sin probar* cuál encaja mejor con las reglas de `versionCode` por ABI de F-Droid.

## Puntos a revisar antes de enviar
1. **`youtubedl-android` 0.17.2** (`io.github.junkfood02.youtubedl-android:library`, GPL-3.0). Es una dependencia de Maven Central que incluye binarios nativos (Python, ffmpeg y yt-dlp). F-Droid analiza las dependencias binarias. Seal, que usa la misma biblioteca, está en F-Droid con la Anti-Feature `NonFreeNet`, pero hay que comprobar si su receta necesita pasos adicionales para estas librerías.
2. **Anti-Features probables:** `NonFreeNet`. La aplicación puede consultar servicios de terceros que no son libres (Deezer, iTunes Search, LRCLIB, la página de inserción de Spotify, sitios compatibles con yt-dlp y GitHub para el motor yt-dlp). Es decisión del equipo de F-Droid cuáles aplica.
3. **Firma de la release:** `release` usa hoy `signingConfig = debug`. La firma queda fuera de esta tarea. F-Droid firma con su propia clave, o con la tuya si se usa *reproducible builds*.
4. **Versiones de herramientas:** el proyecto usa AGP 9.3.1, Gradle 9.5.0 y `compileSdk 37`. Comprobar que el servidor de compilación de F-Droid los soporta.
5. **`org.gradle.jvmargs=-Xmx8G`** en `android/gradle.properties` es el valor de la plantilla de Flutter. Puede ser demasiado para el servidor de F-Droid, y la receta lo puede ajustar.
6. **Tráfico en claro:** `usesCleartextTraffic="true"` es necesario porque la sincronización LAN usa HTTP con IPs dinámicas. No se envía a internet.

## Borrador de metadatos de la receta (a completar)

```yaml
Categories:
  - Multimedia
License: GPL-3.0-or-later
SourceCode: https://github.com/lavi-devs/B.S.I.D.E
IssueTracker: https://github.com/lavi-devs/B.S.I.D.E/issues
AntiFeatures:
  NonFreeNet:
    en-US: Looks up metadata, lyrics and supported sources on third-party online services.
```

## Fuera del alcance actual (anotado)
- Reescribir el historial de Git (los commits actuales contienen un email personal).
- Verificar el checksum `SHA2-256SUMS` de `yt-dlp.exe` en Windows.
- Límite de intentos fallidos del PIN de emparejamiento.
- `network_security_config.xml` para restringir el tráfico en claro a redes locales.
- Pasar a traducciones los textos escritos a mano que quedan (diálogos de `home_screen.dart`, notificaciones de Kotlin, etc.).
- Firma de código y certificados.
