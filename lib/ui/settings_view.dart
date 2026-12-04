import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import '../services/app_settings_service.dart';
import '../state/providers.dart';

class _StorageStats {
  final int downloadsBytes;
  final int downloadsFileCount;
  final int coversBytes;
  final int databaseBytes;
  final String activeDownloadsPath;

  const _StorageStats({
    required this.downloadsBytes,
    required this.downloadsFileCount,
    required this.coversBytes,
    required this.databaseBytes,
    required this.activeDownloadsPath,
  });

  int get totalBytes => downloadsBytes + coversBytes + databaseBytes;
}

class SettingsView extends ConsumerStatefulWidget {
  final VoidCallback onClose;

  const SettingsView({
    super.key,
    required this.onClose,
  });

  @override
  ConsumerState<SettingsView> createState() => _SettingsViewState();
}

class _SettingsViewState extends ConsumerState<SettingsView> {
  bool _isUpdatingYtDlp = false;
  bool _isScanningFolder = false;
  bool _isEnrichingMetadata = false;
  bool _isRelinkingLibrary = false;
  bool _isCleaningTemp = false;
  bool _isVerifyingFiles = false;
  bool _isLoadingStorage = true;
  _StorageStats? _storageStats;

  @override
  void initState() {
    super.initState();
    _refreshStorageStats();
  }

  void _showSnack(String message, {Color? bg}) {
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: bg,
        duration: const Duration(seconds: 3),
      ),
    );
  }

  String _formatBytes(int bytes) {
    if (bytes <= 0) return '0 B';
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    if (bytes < 1024 * 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
  }

  Future<({int bytes, int count})> _measureDirectory(Directory dir) async {
    int totalBytes = 0;
    int fileCount = 0;
    try {
      if (!await dir.exists()) return (bytes: 0, count: 0);
      await for (final entity in dir.list(recursive: true, followLinks: false)) {
        if (entity is File) {
          try {
            totalBytes += await entity.length();
            fileCount++;
          } catch (_) {}
        }
      }
    } catch (_) {}
    return (bytes: totalBytes, count: fileCount);
  }

  Future<void> _refreshStorageStats() async {
    if (mounted) setState(() => _isLoadingStorage = true);
    try {
      final settings = ref.read(appSettingsProvider);
      final supportDir = await getApplicationSupportDirectory();
      final downloadDir = await settings.resolveDownloadDirectory();
      final coversDir = Directory(p.join(supportDir.path, 'playlist_covers'));
      final dbFile = File(p.join(supportDir.path, 'mi_musica_db.sqlite'));

      final downloadsMeasure = await _measureDirectory(downloadDir);
      final coversMeasure = await _measureDirectory(coversDir);
      int dbBytes = 0;
      if (await dbFile.exists()) {
        try {
          dbBytes = await dbFile.length();
        } catch (_) {}
      }

      if (!mounted) return;
      setState(() {
        _storageStats = _StorageStats(
          downloadsBytes: downloadsMeasure.bytes,
          downloadsFileCount: downloadsMeasure.count,
          coversBytes: coversMeasure.bytes,
          databaseBytes: dbBytes,
          activeDownloadsPath: downloadDir.path,
        );
        _isLoadingStorage = false;
      });
    } catch (_) {
      if (mounted) setState(() => _isLoadingStorage = false);
    }
  }

  Future<void> _pickCustomDownloadFolder() async {
    try {
      final selected = await FilePicker.getDirectoryPath();
      if (selected == null || selected.trim().isEmpty) return;
      await ref.read(appSettingsProvider).setCustomDownloadPath(selected);
      await _refreshStorageStats();
      _showSnack('Carpeta de descargas actualizada');
    } catch (e) {
      ref.read(appSettingsProvider).addLog('Ajustes', 'Error eligiendo carpeta: $e');
      _showSnack('No se pudo seleccionar la carpeta: $e', bg: Colors.redAccent);
    }
  }

  Future<void> _resetDownloadFolder() async {
    await ref.read(appSettingsProvider).setCustomDownloadPath(null);
    await _refreshStorageStats();
    _showSnack('Carpeta de descargas restablecida por defecto');
  }

  Future<void> _updateYtDlp() async {
    if (_isUpdatingYtDlp) return;
    setState(() => _isUpdatingYtDlp = true);
    try {
      final msg = await ref.read(downloaderProvider).forceUpdateYtDlp();
      _showSnack(msg);
    } catch (e) {
      _showSnack('Error al actualizar yt-dlp: $e', bg: Colors.redAccent);
    } finally {
      if (mounted) setState(() => _isUpdatingYtDlp = false);
    }
  }

  Future<void> _rescanLocalFolder() async {
    if (_isScanningFolder) return;
    setState(() => _isScanningFolder = true);
    try {
      final count = await ref.read(localScannerProvider).pickAndScanFolder();
      final linked = await ref.read(databaseProvider).relinkCloudSongsWithLocal();
      await _refreshStorageStats();
      _showSnack(
        linked > 0
            ? 'Importadas $count canciones locales y vinculadas $linked'
            : 'Importadas $count canciones locales nuevas',
      );
    } catch (e) {
      ref.read(appSettingsProvider).addLog('Escáner', 'Error escaneando carpeta: $e');
      _showSnack('Error al escanear: $e', bg: Colors.redAccent);
    } finally {
      if (mounted) setState(() => _isScanningFolder = false);
    }
  }

  Future<void> _runEnrichMetadata() async {
    if (_isEnrichingMetadata) return;
    setState(() => _isEnrichingMetadata = true);
    try {
      await ref.read(metadataServiceProvider).enrichMissingMetadata();
      _showSnack('Metadatos y portadas actualizados');
    } catch (e) {
      ref.read(appSettingsProvider).addLog('Metadatos', 'Error completando metadatos: $e');
      _showSnack('Error al completar metadatos: $e', bg: Colors.redAccent);
    } finally {
      if (mounted) setState(() => _isEnrichingMetadata = false);
    }
  }

  Future<void> _runRelinkLibrary() async {
    if (_isRelinkingLibrary) return;
    setState(() => _isRelinkingLibrary = true);
    try {
      final count = await ref.read(databaseProvider).relinkCloudSongsWithLocal();
      _showSnack(
        count > 0
            ? 'Se vincularon $count ${count == 1 ? 'canción' : 'canciones'} con archivos locales'
            : 'No había canciones pendientes por vincular',
      );
    } catch (e) {
      ref.read(appSettingsProvider).addLog('Biblioteca', 'Error re-vinculando: $e');
      _showSnack('Error al re-vincular: $e', bg: Colors.redAccent);
    } finally {
      if (mounted) setState(() => _isRelinkingLibrary = false);
    }
  }

  Future<void> _cleanTemporaryFiles() async {
    if (_isCleaningTemp) return;
    setState(() => _isCleaningTemp = true);
    int removedFiles = 0;
    int freedBytes = 0;

    try {
      final settings = ref.read(appSettingsProvider);
      final dirsToCheck = <String>{
        (await settings.getDefaultDownloadDirectory()).path,
        (await settings.resolveDownloadDirectory()).path,
      };

      for (final dirPath in dirsToCheck) {
        final dir = Directory(dirPath);
        if (!await dir.exists()) continue;
        await for (final entity in dir.list(followLinks: false)) {
          if (entity is File) {
            final name = p.basename(entity.path).toLowerCase();
            if (name.endsWith('.temp.audio') || name.endsWith('.part') || name.endsWith('.tmp')) {
              try {
                freedBytes += await entity.length();
                await entity.delete();
                removedFiles++;
              } catch (_) {}
            }
          }
        }
      }

      // Limpiar caché de imágenes en memoria
      PaintingBinding.instance.imageCache.clear();
      PaintingBinding.instance.imageCache.clearLiveImages();

      await _refreshStorageStats();
      _showSnack(
        removedFiles > 0
            ? 'Eliminados $removedFiles temporales (${_formatBytes(freedBytes)}) y caché limpiada'
            : 'Caché limpiada. No había archivos temporales pendientes.',
      );
    } catch (e) {
      ref.read(appSettingsProvider).addLog('Almacenamiento', 'Error limpiando temporales: $e');
      _showSnack('Error limpiando temporales: $e', bg: Colors.redAccent);
    } finally {
      if (mounted) setState(() => _isCleaningTemp = false);
    }
  }

  Future<void> _verifyLocalFiles() async {
    if (_isVerifyingFiles) return;
    setState(() => _isVerifyingFiles = true);

    try {
      final db = ref.read(databaseProvider);
      final allSongs = await db.watchAllSongs().first;
      int missingCount = 0;

      for (final song in allSongs) {
        if (song.status == 'LOCAL') {
          final path = song.localFilePath;
          final exists = path != null && path.isNotEmpty && await File(path).exists();
          if (!exists) {
            await db.updateSongDownloadStatus(songId: song.id, status: 'CLOUD_ONLY');
            missingCount++;
          }
        }
      }

      await _refreshStorageStats();
      _showSnack(
        missingCount > 0
            ? 'Se detectaron $missingCount archivos ausentes y se marcaron como pendientes'
            : 'Todos los archivos locales están en orden',
      );
    } catch (e) {
      ref.read(appSettingsProvider).addLog('Diagnóstico', 'Error verificando archivos: $e');
      _showSnack('Error verificando archivos: $e', bg: Colors.redAccent);
    } finally {
      if (mounted) setState(() => _isVerifyingFiles = false);
    }
  }

  String _formatLogTimestamp(DateTime dt) {
    final d = dt.day.toString().padLeft(2, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final h = dt.hour.toString().padLeft(2, '0');
    final min = dt.minute.toString().padLeft(2, '0');
    final s = dt.second.toString().padLeft(2, '0');
    return '$d/$m $h:$min:$s';
  }

  Future<void> _openLogsDialog(AppSettingsService settings) async {
    await showDialog<void>(
      context: context,
      builder: (dialogCtx) {
        return ListenableBuilder(
          listenable: settings,
          builder: (context, _) {
            final logs = settings.logs;
            return AlertDialog(
              backgroundColor: const Color(0xFF1E1E1E),
              title: Row(
                children: [
                  const Icon(Icons.bug_report_outlined, color: Colors.amber),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Registro de errores (${logs.length})',
                      style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
                    ),
                  ),
                ],
              ),
              content: SizedBox(
                width: 520,
                height: 360,
                child: logs.isEmpty
                    ? const Center(
                        child: Text(
                          'No hay errores registrados.\nLos fallos de descargas o del sistema aparecerán aquí.',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: Colors.grey, fontSize: 13),
                        ),
                      )
                    : ListView.separated(
                        itemCount: logs.length,
                        separatorBuilder: (_, _) =>
                            const Divider(height: 12, color: Color(0xFF2E2E2E)),
                        itemBuilder: (context, index) {
                          final entry = logs[index];
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 6,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: Colors.amber.withValues(alpha: 0.16),
                                      borderRadius: BorderRadius.circular(4),
                                    ),
                                    child: Text(
                                      entry.source,
                                      style: const TextStyle(
                                        color: Colors.amber,
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    _formatLogTimestamp(entry.timestamp),
                                    style: const TextStyle(color: Colors.grey, fontSize: 11),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 4),
                              SelectableText(
                                entry.message,
                                style: const TextStyle(
                                  color: Colors.white70,
                                  fontSize: 12.5,
                                  fontFamily: 'monospace',
                                ),
                              ),
                            ],
                          );
                        },
                      ),
              ),
              actions: [
                if (logs.isNotEmpty) ...[
                  TextButton.icon(
                    icon: const Icon(Icons.copy, size: 16, color: Colors.white70),
                    label: const Text('Copiar', style: TextStyle(color: Colors.white70)),
                    onPressed: () async {
                      final text = logs
                          .map((e) => '[${_formatLogTimestamp(e.timestamp)}] [${e.source}] ${e.message}')
                          .join('\n');
                      await Clipboard.setData(ClipboardData(text: text));
                      _showSnack('Registro copiado al portapapeles');
                    },
                  ),
                  TextButton.icon(
                    icon: const Icon(Icons.delete_outline, size: 16, color: Colors.redAccent),
                    label: const Text('Vaciar', style: TextStyle(color: Colors.redAccent)),
                    onPressed: () => settings.clearLogs(),
                  ),
                ],
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: settings.accentColor,
                    foregroundColor: Colors.black,
                  ),
                  onPressed: () => Navigator.pop(dialogCtx),
                  child: const Text('Cerrar'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Widget _buildSectionCard({
    required IconData icon,
    required String title,
    required Color accent,
    required List<Widget> children,
    String? badge,
  }) {
    return Container(
      margin: const EdgeInsets.only(bottom: 18),
      decoration: BoxDecoration(
        color: const Color(0xFF181818),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFF282828)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(7),
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Icon(icon, size: 19, color: accent),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    title,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: Colors.white,
                    ),
                  ),
                ),
                if (badge != null)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      badge,
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const Divider(height: 1, color: Color(0xFF262626)),
          ...children,
        ],
      ),
    );
  }

  Widget _buildAccentOption({
    required AccentColorPreset preset,
    required String label,
    required Color color,
    required bool selected,
    required VoidCallback onTap,
    IconData? icon,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(20),
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: selected ? color.withValues(alpha: 0.2) : const Color(0xFF222222),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: selected ? color : const Color(0xFF333333),
            width: selected ? 1.5 : 1,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null)
              Icon(icon, size: 14, color: color)
            else
              Container(
                width: 12,
                height: 12,
                decoration: BoxDecoration(color: color, shape: BoxShape.circle),
              ),
            const SizedBox(width: 7),
            Text(
              label,
              style: TextStyle(
                color: selected ? Colors.white : Colors.white70,
                fontSize: 12,
                fontWeight: selected ? FontWeight.bold : FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(appSettingsProvider);

    return ListenableBuilder(
      listenable: settings,
      builder: (context, _) {
        final accent = settings.accentColor;

        return LayoutBuilder(
          builder: (context, constraints) {
            final isMobile = constraints.maxWidth < 700;

            return Container(
              color: const Color(0xFF121212),
              child: Column(
                children: [
                  // Cabecera
                  Container(
                    padding: EdgeInsets.fromLTRB(
                      isMobile ? 12 : 24,
                      isMobile ? 12 : 20,
                      isMobile ? 12 : 24,
                      12,
                    ),
                    decoration: const BoxDecoration(
                      border: Border(bottom: BorderSide(color: Color(0xFF242424))),
                    ),
                    child: Row(
                      children: [
                        IconButton(
                          tooltip: 'Volver',
                          icon: const Icon(Icons.arrow_back, color: Colors.white),
                          onPressed: widget.onClose,
                        ),
                        const SizedBox(width: 6),
                        const Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Configuración',
                                style: TextStyle(
                                  fontSize: 22,
                                  fontWeight: FontWeight.bold,
                                  color: Colors.white,
                                ),
                              ),
                              Text(
                                'Personaliza reproducción, descargas, biblioteca y diagnóstico',
                                style: TextStyle(color: Colors.grey, fontSize: 12),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),

                  // Contenido desplazable
                  Expanded(
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 860),
                        child: ListView(
                          padding: EdgeInsets.all(isMobile ? 12 : 24),
                          physics: const BouncingScrollPhysics(
                            parent: AlwaysScrollableScrollPhysics(),
                          ),
                          children: [
                            // ==================== 1. REPRODUCCIÓN Y AUDIO ====================
                            _buildSectionCard(
                              icon: Icons.graphic_eq,
                              title: '1. Reproducción y Audio',
                              accent: accent,
                              children: [
                                SwitchListTile(
                                  activeThumbColor: accent,
                                  title: const Text('Recordar última sesión'),
                                  subtitle: const Text(
                                    'Restaurar la canción, la cola y el minuto exacto al abrir la app',
                                    style: TextStyle(color: Colors.grey, fontSize: 12),
                                  ),
                                  value: settings.rememberLastSession,
                                  onChanged: (v) => settings.setRememberLastSession(v),
                                ),
                                const Divider(height: 1, color: Color(0xFF242424)),
                                Padding(
                                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                        children: [
                                          const Text(
                                            'Transición suave (Crossfade)',
                                            style: TextStyle(fontSize: 15),
                                          ),
                                          Text(
                                            settings.crossfadeSeconds == 0
                                                ? 'Desactivado'
                                                : '${settings.crossfadeSeconds.round()} s',
                                            style: TextStyle(
                                              color: accent,
                                              fontWeight: FontWeight.bold,
                                              fontSize: 13,
                                            ),
                                          ),
                                        ],
                                      ),
                                      const Text(
                                        'Mezcla el final de una canción con el inicio de la siguiente',
                                        style: TextStyle(color: Colors.grey, fontSize: 12),
                                      ),
                                      Slider(
                                        activeColor: accent,
                                        inactiveColor: Colors.white24,
                                        min: 0,
                                        max: 12,
                                        divisions: 12,
                                        value: settings.crossfadeSeconds,
                                        onChanged: (v) => settings.setCrossfadeSeconds(v),
                                      ),
                                    ],
                                  ),
                                ),
                                if (Platform.isAndroid) ...[
                                  const Divider(height: 1, color: Color(0xFF242424)),
                                  SwitchListTile(
                                    activeThumbColor: accent,
                                    title: const Text('Pausar al desconectar auriculares / Bluetooth'),
                                    subtitle: const Text(
                                      'Detiene el audio automáticamente si se desconecta la salida',
                                      style: TextStyle(color: Colors.grey, fontSize: 12),
                                    ),
                                    value: settings.pauseOnAudioDisconnect,
                                    onChanged: (v) => settings.setPauseOnAudioDisconnect(v),
                                  ),
                                ],
                                const Divider(height: 1, color: Color(0xFF242424)),
                                SwitchListTile(
                                  activeThumbColor: accent,
                                  title: const Text('Normalizar volumen'),
                                  subtitle: const Text(
                                    'Iguala el nivel de volumen entre pistas descargadas',
                                    style: TextStyle(color: Colors.grey, fontSize: 12),
                                  ),
                                  value: settings.normalizeVolume,
                                  onChanged: (v) => settings.setNormalizeVolume(v),
                                ),
                                const Divider(height: 1, color: Color(0xFF242424)),
                                SwitchListTile(
                                  activeThumbColor: accent,
                                  title: const Text('Saltar silencios'),
                                  subtitle: const Text(
                                    'Acorta silencios prolongados al inicio o final de las pistas',
                                    style: TextStyle(color: Colors.grey, fontSize: 12),
                                  ),
                                  value: settings.skipSilence,
                                  onChanged: (v) => settings.setSkipSilence(v),
                                ),
                                const Divider(height: 1, color: Color(0xFF242424)),
                                ListTile(
                                  title: const Text('Comportamiento al terminar la cola'),
                                  subtitle: const Text(
                                    'Elige qué hacer al finalizar la última canción',
                                    style: TextStyle(color: Colors.grey, fontSize: 12),
                                  ),
                                  trailing: Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 10),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFF242424),
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    child: DropdownButtonHideUnderline(
                                      child: DropdownButton<QueueEndBehavior>(
                                        value: settings.queueEndBehavior,
                                        dropdownColor: const Color(0xFF282828),
                                        style: const TextStyle(color: Colors.white, fontSize: 13),
                                        items: const [
                                          DropdownMenuItem(
                                            value: QueueEndBehavior.stop,
                                            child: Text('Detener'),
                                          ),
                                          DropdownMenuItem(
                                            value: QueueEndBehavior.repeatAll,
                                            child: Text('Bucle automático'),
                                          ),
                                        ],
                                        onChanged: (v) {
                                          if (v != null) settings.setQueueEndBehavior(v);
                                        },
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),

                            // ==================== 2. DESCARGAS Y MOTOR (yt-dlp) ====================
                            _buildSectionCard(
                              icon: Icons.download_for_offline_outlined,
                              title: '2. Descargas y Motor (yt-dlp)',
                              accent: accent,
                              children: [
                                ListTile(
                                  title: const Text('Calidad y formato de audio'),
                                  subtitle: const Text(
                                    'Define el bitrate objetivo al descargar nuevas canciones',
                                    style: TextStyle(color: Colors.grey, fontSize: 12),
                                  ),
                                  trailing: Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 10),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFF242424),
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    child: DropdownButtonHideUnderline(
                                      child: DropdownButton<DownloadQuality>(
                                        value: settings.downloadQuality,
                                        dropdownColor: const Color(0xFF282828),
                                        style: const TextStyle(color: Colors.white, fontSize: 13),
                                        items: const [
                                          DropdownMenuItem(
                                            value: DownloadQuality.high,
                                            child: Text('Máxima (M4A/Opus)'),
                                          ),
                                          DropdownMenuItem(
                                            value: DownloadQuality.balanced,
                                            child: Text('Equilibrada (192 kbps)'),
                                          ),
                                          DropdownMenuItem(
                                            value: DownloadQuality.saver,
                                            child: Text('Ahorro (128 kbps)'),
                                          ),
                                        ],
                                        onChanged: (v) {
                                          if (v != null) settings.setDownloadQuality(v);
                                        },
                                      ),
                                    ),
                                  ),
                                ),
                                const Divider(height: 1, color: Color(0xFF242424)),
                                Padding(
                                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                        children: [
                                          const Text(
                                            'Descargas simultáneas',
                                            style: TextStyle(fontSize: 15),
                                          ),
                                          Text(
                                            '${settings.maxConcurrentDownloads} a la vez',
                                            style: TextStyle(
                                              color: accent,
                                              fontWeight: FontWeight.bold,
                                              fontSize: 13,
                                            ),
                                          ),
                                        ],
                                      ),
                                      const Text(
                                        'Más descargas en paralelo aceleran lotes grandes pero consumen más recursos',
                                        style: TextStyle(color: Colors.grey, fontSize: 12),
                                      ),
                                      Slider(
                                        activeColor: accent,
                                        inactiveColor: Colors.white24,
                                        min: 1,
                                        max: 6,
                                        divisions: 5,
                                        value: settings.maxConcurrentDownloads.toDouble(),
                                        onChanged: (v) =>
                                            settings.setMaxConcurrentDownloads(v.round()),
                                      ),
                                    ],
                                  ),
                                ),
                                if (Platform.isAndroid) ...[
                                  const Divider(height: 1, color: Color(0xFF242424)),
                                  SwitchListTile(
                                    activeThumbColor: accent,
                                    title: const Text('Solo descargar por Wi-Fi'),
                                    subtitle: const Text(
                                      'Evita descargas cuando estés usando datos móviles',
                                      style: TextStyle(color: Colors.grey, fontSize: 12),
                                    ),
                                    value: settings.wifiOnlyDownloads,
                                    onChanged: (v) => settings.setWifiOnlyDownloads(v),
                                  ),
                                ],
                                const Divider(height: 1, color: Color(0xFF242424)),
                                ListTile(
                                  title: const Text('Carpeta de descargas personalizada'),
                                  subtitle: Text(
                                    settings.customDownloadPath ??
                                        (_storageStats?.activeDownloadsPath ?? 'Carpeta por defecto'),
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(color: Colors.grey, fontSize: 12),
                                  ),
                                  trailing: Wrap(
                                    spacing: 6,
                                    children: [
                                      if (settings.customDownloadPath != null)
                                        TextButton(
                                          onPressed: _resetDownloadFolder,
                                          child: const Text(
                                            'Por defecto',
                                            style: TextStyle(color: Colors.grey, fontSize: 12),
                                          ),
                                        ),
                                      OutlinedButton(
                                        style: OutlinedButton.styleFrom(
                                          foregroundColor: Colors.white,
                                          side: const BorderSide(color: Color(0xFF3E3E3E)),
                                        ),
                                        onPressed: _pickCustomDownloadFolder,
                                        child: const Text('Cambiar'),
                                      ),
                                    ],
                                  ),
                                ),
                                const Divider(height: 1, color: Color(0xFF242424)),
                                ListTile(
                                  title: const Text('Actualizar motor yt-dlp'),
                                  subtitle: const Text(
                                    'Fuerza la actualización del motor si empiezan a fallar las descargas',
                                    style: TextStyle(color: Colors.grey, fontSize: 12),
                                  ),
                                  trailing: ElevatedButton.icon(
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: accent,
                                      foregroundColor: Colors.black,
                                    ),
                                    onPressed: _isUpdatingYtDlp ? null : _updateYtDlp,
                                    icon: _isUpdatingYtDlp
                                        ? const SizedBox(
                                            width: 14,
                                            height: 14,
                                            child: CircularProgressIndicator(
                                              strokeWidth: 2,
                                              color: Colors.black,
                                            ),
                                          )
                                        : const Icon(Icons.system_update_alt, size: 17),
                                    label: Text(_isUpdatingYtDlp ? 'Actualizando...' : 'Actualizar'),
                                  ),
                                ),
                              ],
                            ),

                            // ==================== 3. SINCRONIZACIÓN (PC ↔ MÓVIL) ====================
                            _buildSectionCard(
                              icon: Icons.sync_rounded,
                              title: '3. Sincronización (PC ↔ Móvil)',
                              accent: accent,
                              badge: 'Próximamente...',
                              children: const [
                                ListTile(
                                  leading: Icon(Icons.devices_other, color: Colors.white54),
                                  title: Text(
                                    'Próximamente...',
                                    style: TextStyle(
                                      color: Colors.white70,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  subtitle: Text(
                                    'Aquí podrás vincular tu PC y tu móvil para sincronizar playlists, biblioteca y descargas.',
                                    style: TextStyle(color: Colors.grey, fontSize: 12),
                                  ),
                                ),
                              ],
                            ),

                            // ==================== 4. BIBLIOTECA, METADATOS Y LETRAS ====================
                            _buildSectionCard(
                              icon: Icons.library_music_outlined,
                              title: '4. Biblioteca, Metadatos y Letras',
                              accent: accent,
                              children: [
                                ListTile(
                                  title: const Text('Carpetas locales escaneadas'),
                                  subtitle: const Text(
                                    'Importa o vuelve a escanear una carpeta de música en este dispositivo',
                                    style: TextStyle(color: Colors.grey, fontSize: 12),
                                  ),
                                  trailing: OutlinedButton.icon(
                                    style: OutlinedButton.styleFrom(
                                      foregroundColor: Colors.white,
                                      side: const BorderSide(color: Color(0xFF3E3E3E)),
                                    ),
                                    onPressed: _isScanningFolder ? null : _rescanLocalFolder,
                                    icon: _isScanningFolder
                                        ? const SizedBox(
                                            width: 14,
                                            height: 14,
                                            child: CircularProgressIndicator(strokeWidth: 2),
                                          )
                                        : Icon(Icons.folder_open, size: 17, color: accent),
                                    label: Text(_isScanningFolder ? 'Escaneando...' : 'Escanear'),
                                  ),
                                ),
                                const Divider(height: 1, color: Color(0xFF242424)),
                                SwitchListTile(
                                  activeThumbColor: accent,
                                  title: const Text('Completar metadatos automáticamente'),
                                  subtitle: const Text(
                                    'Busca portadas, álbumes y fotos de artistas que falten en tu biblioteca',
                                    style: TextStyle(color: Colors.grey, fontSize: 12),
                                  ),
                                  value: settings.autoEnrichMetadata,
                                  onChanged: (v) => settings.setAutoEnrichMetadata(v),
                                ),
                                Padding(
                                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                                  child: Wrap(
                                    spacing: 10,
                                    runSpacing: 8,
                                    children: [
                                      OutlinedButton.icon(
                                        style: OutlinedButton.styleFrom(
                                          foregroundColor: Colors.white,
                                          side: const BorderSide(color: Color(0xFF3E3E3E)),
                                        ),
                                        onPressed: _isEnrichingMetadata ? null : _runEnrichMetadata,
                                        icon: _isEnrichingMetadata
                                            ? const SizedBox(
                                                width: 14,
                                                height: 14,
                                                child: CircularProgressIndicator(strokeWidth: 2),
                                              )
                                            : Icon(Icons.auto_fix_high, size: 17, color: accent),
                                        label: Text(
                                          _isEnrichingMetadata
                                              ? 'Completando...'
                                              : 'Completar metadatos ahora',
                                        ),
                                      ),
                                      OutlinedButton.icon(
                                        style: OutlinedButton.styleFrom(
                                          foregroundColor: Colors.white,
                                          side: const BorderSide(color: Color(0xFF3E3E3E)),
                                        ),
                                        onPressed: _isRelinkingLibrary ? null : _runRelinkLibrary,
                                        icon: _isRelinkingLibrary
                                            ? const SizedBox(
                                                width: 14,
                                                height: 14,
                                                child: CircularProgressIndicator(strokeWidth: 2),
                                              )
                                            : Icon(Icons.link, size: 17, color: accent),
                                        label: Text(
                                          _isRelinkingLibrary
                                              ? 'Vinculando...'
                                              : 'Re-vincular biblioteca',
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const Divider(height: 1, color: Color(0xFF242424)),
                                SwitchListTile(
                                  activeThumbColor: accent,
                                  title: const Text('Descarga automática de letras'),
                                  subtitle: const Text(
                                    'Obtiene letras sincronizadas al abrir la pantalla de letra',
                                    style: TextStyle(color: Colors.grey, fontSize: 12),
                                  ),
                                  value: settings.autoFetchLyrics,
                                  onChanged: (v) => settings.setAutoFetchLyrics(v),
                                ),
                                const Divider(height: 1, color: Color(0xFF242424)),
                                Padding(
                                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                        children: [
                                          const Text(
                                            'Tamaño de fuente de las letras',
                                            style: TextStyle(fontSize: 15),
                                          ),
                                          Text(
                                            '${settings.lyricsFontSize.round()} pt',
                                            style: TextStyle(
                                              color: accent,
                                              fontWeight: FontWeight.bold,
                                              fontSize: 13,
                                            ),
                                          ),
                                        ],
                                      ),
                                      Slider(
                                        activeColor: accent,
                                        inactiveColor: Colors.white24,
                                        min: 14,
                                        max: 28,
                                        divisions: 14,
                                        value: settings.lyricsFontSize,
                                        onChanged: (v) => settings.setLyricsFontSize(v),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),

                            // ==================== 5. APARIENCIA E INTERFAZ ====================
                            _buildSectionCard(
                              icon: Icons.palette_outlined,
                              title: '5. Apariencia e Interfaz',
                              accent: accent,
                              children: [
                                Padding(
                                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      const Text(
                                        'Color de acento',
                                        style: TextStyle(fontSize: 15),
                                      ),
                                      const SizedBox(height: 4),
                                      const Text(
                                        'Elige el color principal de los controles e indicadores',
                                        style: TextStyle(color: Colors.grey, fontSize: 12),
                                      ),
                                      const SizedBox(height: 12),
                                      Wrap(
                                        spacing: 8,
                                        runSpacing: 8,
                                        children: [
                                          _buildAccentOption(
                                            preset: AccentColorPreset.green,
                                            label: 'Verde clásico',
                                            color: const Color(0xFF1DB954),
                                            selected:
                                                settings.accentPreset == AccentColorPreset.green,
                                            onTap: () =>
                                                settings.setAccentPreset(AccentColorPreset.green),
                                          ),
                                          _buildAccentOption(
                                            preset: AccentColorPreset.blue,
                                            label: 'Azul',
                                            color: const Color(0xFF38BDF8),
                                            selected:
                                                settings.accentPreset == AccentColorPreset.blue,
                                            onTap: () =>
                                                settings.setAccentPreset(AccentColorPreset.blue),
                                          ),
                                          _buildAccentOption(
                                            preset: AccentColorPreset.purple,
                                            label: 'Morado',
                                            color: const Color(0xFFA855F7),
                                            selected:
                                                settings.accentPreset == AccentColorPreset.purple,
                                            onTap: () =>
                                                settings.setAccentPreset(AccentColorPreset.purple),
                                          ),
                                          _buildAccentOption(
                                            preset: AccentColorPreset.orange,
                                            label: 'Naranja',
                                            color: const Color(0xFFF97316),
                                            selected:
                                                settings.accentPreset == AccentColorPreset.orange,
                                            onTap: () =>
                                                settings.setAccentPreset(AccentColorPreset.orange),
                                          ),
                                          _buildAccentOption(
                                            preset: AccentColorPreset.pink,
                                            label: 'Rosa',
                                            color: const Color(0xFFEC4899),
                                            selected:
                                                settings.accentPreset == AccentColorPreset.pink,
                                            onTap: () =>
                                                settings.setAccentPreset(AccentColorPreset.pink),
                                          ),
                                          _buildAccentOption(
                                            preset: AccentColorPreset.dynamicCover,
                                            label: 'Dinámico (portada)',
                                            color: const Color(0xFF1DB954),
                                            icon: Icons.auto_awesome,
                                            selected: settings.accentPreset ==
                                                AccentColorPreset.dynamicCover,
                                            onTap: () => settings.setAccentPreset(
                                              AccentColorPreset.dynamicCover,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                                const Divider(height: 1, color: Color(0xFF242424)),
                                SwitchListTile(
                                  activeThumbColor: accent,
                                  title: const Text('Texto deslizante (Marquee)'),
                                  subtitle: const Text(
                                    'Desplaza automáticamente los títulos largos en el reproductor',
                                    style: TextStyle(color: Colors.grey, fontSize: 12),
                                  ),
                                  value: settings.enableMarquee,
                                  onChanged: (v) => settings.setEnableMarquee(v),
                                ),
                                const Divider(height: 1, color: Color(0xFF242424)),
                                SwitchListTile(
                                  activeThumbColor: accent,
                                  title: const Text('Modo solo offline'),
                                  subtitle: const Text(
                                    'Prioriza la música ya descargada y evita peticiones online',
                                    style: TextStyle(color: Colors.grey, fontSize: 12),
                                  ),
                                  value: settings.offlineOnlyMode,
                                  onChanged: (v) => settings.setOfflineOnlyMode(v),
                                ),
                              ],
                            ),

                            // ==================== 6. ALMACENAMIENTO Y DIAGNÓSTICO ====================
                            _buildSectionCard(
                              icon: Icons.storage_outlined,
                              title: '6. Almacenamiento y Diagnóstico',
                              accent: accent,
                              children: [
                                Padding(
                                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          const Expanded(
                                            child: Text(
                                              'Uso de espacio',
                                              style: TextStyle(
                                                fontSize: 15,
                                                fontWeight: FontWeight.w600,
                                              ),
                                            ),
                                          ),
                                          IconButton(
                                            tooltip: 'Recalcular espacio',
                                            visualDensity: VisualDensity.compact,
                                            icon: const Icon(
                                              Icons.refresh,
                                              size: 19,
                                              color: Colors.white70,
                                            ),
                                            onPressed:
                                                _isLoadingStorage ? null : _refreshStorageStats,
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 8),
                                      if (_isLoadingStorage || _storageStats == null)
                                        const Padding(
                                          padding: EdgeInsets.symmetric(vertical: 8),
                                          child: LinearProgressIndicator(minHeight: 2),
                                        )
                                      else
                                        Container(
                                          padding: const EdgeInsets.all(12),
                                          decoration: BoxDecoration(
                                            color: const Color(0xFF131313),
                                            borderRadius: BorderRadius.circular(10),
                                            border: Border.all(color: const Color(0xFF262626)),
                                          ),
                                          child: Column(
                                            children: [
                                              _StorageRow(
                                                label:
                                                    'Canciones descargadas (${_storageStats!.downloadsFileCount})',
                                                value:
                                                    _formatBytes(_storageStats!.downloadsBytes),
                                              ),
                                              const SizedBox(height: 6),
                                              _StorageRow(
                                                label: 'Portadas personalizadas',
                                                value: _formatBytes(_storageStats!.coversBytes),
                                              ),
                                              const SizedBox(height: 6),
                                              _StorageRow(
                                                label: 'Base de datos (SQLite)',
                                                value: _formatBytes(_storageStats!.databaseBytes),
                                              ),
                                              const Divider(height: 16, color: Color(0xFF2A2A2A)),
                                              _StorageRow(
                                                label: 'Total ocupado',
                                                value: _formatBytes(_storageStats!.totalBytes),
                                                highlightColor: accent,
                                              ),
                                            ],
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                                const Divider(height: 1, color: Color(0xFF242424)),
                                ListTile(
                                  title: const Text('Limpiar archivos temporales'),
                                  subtitle: const Text(
                                    'Elimina descargas incompletas (.temp.audio) y limpia caché de imágenes',
                                    style: TextStyle(color: Colors.grey, fontSize: 12),
                                  ),
                                  trailing: OutlinedButton.icon(
                                    style: OutlinedButton.styleFrom(
                                      foregroundColor: Colors.white,
                                      side: const BorderSide(color: Color(0xFF3E3E3E)),
                                    ),
                                    onPressed: _isCleaningTemp ? null : _cleanTemporaryFiles,
                                    icon: _isCleaningTemp
                                        ? const SizedBox(
                                            width: 14,
                                            height: 14,
                                            child: CircularProgressIndicator(strokeWidth: 2),
                                          )
                                        : const Icon(
                                            Icons.cleaning_services_outlined,
                                            size: 17,
                                            color: Colors.amber,
                                          ),
                                    label: Text(_isCleaningTemp ? 'Limpiando...' : 'Limpiar'),
                                  ),
                                ),
                                const Divider(height: 1, color: Color(0xFF242424)),
                                ListTile(
                                  title: const Text('Verificar archivos locales'),
                                  subtitle: const Text(
                                    'Detecta canciones borradas fuera de la app y las vuelve a marcar como pendientes',
                                    style: TextStyle(color: Colors.grey, fontSize: 12),
                                  ),
                                  trailing: OutlinedButton.icon(
                                    style: OutlinedButton.styleFrom(
                                      foregroundColor: Colors.white,
                                      side: const BorderSide(color: Color(0xFF3E3E3E)),
                                    ),
                                    onPressed: _isVerifyingFiles ? null : _verifyLocalFiles,
                                    icon: _isVerifyingFiles
                                        ? const SizedBox(
                                            width: 14,
                                            height: 14,
                                            child: CircularProgressIndicator(strokeWidth: 2),
                                          )
                                        : Icon(Icons.fact_check_outlined, size: 17, color: accent),
                                    label: Text(_isVerifyingFiles ? 'Revisando...' : 'Verificar'),
                                  ),
                                ),
                                const Divider(height: 1, color: Color(0xFF242424)),
                                ListTile(
                                  title: const Text('Registro de errores (Logs)'),
                                  subtitle: Text(
                                    settings.logs.isEmpty
                                        ? 'Sin errores registrados'
                                        : '${settings.logs.length} ${settings.logs.length == 1 ? 'evento registrado' : 'eventos registrados'}',
                                    style: const TextStyle(color: Colors.grey, fontSize: 12),
                                  ),
                                  trailing: OutlinedButton.icon(
                                    style: OutlinedButton.styleFrom(
                                      foregroundColor: Colors.white,
                                      side: const BorderSide(color: Color(0xFF3E3E3E)),
                                    ),
                                    onPressed: () => _openLogsDialog(settings),
                                    icon: const Icon(
                                      Icons.receipt_long_outlined,
                                      size: 17,
                                      color: Colors.amber,
                                    ),
                                    label: const Text('Ver logs'),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }
}

class _StorageRow extends StatelessWidget {
  final String label;
  final String value;
  final Color? highlightColor;

  const _StorageRow({
    required this.label,
    required this.value,
    this.highlightColor,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Expanded(
          child: Text(
            label,
            style: TextStyle(
              color: highlightColor != null ? Colors.white : Colors.white70,
              fontSize: 13,
              fontWeight: highlightColor != null ? FontWeight.bold : FontWeight.normal,
            ),
          ),
        ),
        Text(
          value,
          style: TextStyle(
            color: highlightColor ?? Colors.white,
            fontSize: 13,
            fontWeight: FontWeight.bold,
          ),
        ),
      ],
    );
  }
}