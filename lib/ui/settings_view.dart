import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import '../data/database.dart';
import '../services/app_localizations.dart';
import '../services/app_settings_service.dart';
import '../state/providers.dart';
import 'equalizer_card.dart';
import 'sync_section_view.dart';

enum SettingsSection {
  playback,
  downloads,
  sync,
  library,
  appearance,
  language,
  storage,
}

class _StorageStats {
  final int downloadsBytes;
  final int downloadsFileCount;
  final int coversBytes;
  final int databaseBytes;
  final String activeDownloadsPath;
  final String defaultDownloadsPath;

  const _StorageStats({
    required this.downloadsBytes,
    required this.downloadsFileCount,
    required this.coversBytes,
    required this.databaseBytes,
    required this.activeDownloadsPath,
    required this.defaultDownloadsPath,
  });

  int get totalBytes => downloadsBytes + coversBytes + databaseBytes;
}

class _ScannedFolderInfo {
  final String name;
  final String path;
  final int songCount;

  const _ScannedFolderInfo({
    required this.name,
    required this.path,
    required this.songCount,
  });
}

class SettingsView extends ConsumerStatefulWidget {
  final SettingsSection? activeSection;
  final ValueChanged<SettingsSection?> onSectionChanged;
  final VoidCallback onClose;

  const SettingsView({
    super.key,
    required this.activeSection,
    required this.onSectionChanged,
    required this.onClose,
  });

  @override
  ConsumerState<SettingsView> createState() => _SettingsViewState();
}

class _SettingsViewState extends ConsumerState<SettingsView> {
  final ScrollController _scrollController = ScrollController();
  late final TextEditingController _hexController;
  String? _hexError;

  double _targetScrollOffset = 0.0;
  bool _isSmoothScrolling = false;
  int _smoothScrollToken = 0;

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
    _hexController = TextEditingController(
      text: ref.read(appSettingsProvider).customAccentHex,
    );
    _refreshStorageStats();
  }

  @override
  void didUpdateWidget(covariant SettingsView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.activeSection != widget.activeSection) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _resetScroll());
    }
  }

  @override
  void dispose() {
    _hexController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _applyCustomHex(AppSettingsService settings) async {
    final ok = await settings.setCustomAccentHex(_hexController.text);
    if (!mounted) return;
    if (ok) {
      _hexController.text = settings.customAccentHex;
      _hexController.selection = TextSelection.collapsed(
        offset: _hexController.text.length,
      );
      setState(() => _hexError = null);
      _showSnack('Color aplicado: ${settings.customAccentHex}');
    } else {
      setState(() => _hexError = 'Formato inválido. Usa #RRGGBB (ej. #FF5733)');
    }
  }

  void _selectPresetColor(AppSettingsService settings, AccentColorPreset preset, String hex) {
    settings.setAccentPreset(preset);
    _hexController.text = hex;
    setState(() => _hexError = null);
  }

  void _resetScroll() {
    _isSmoothScrolling = false;
    _smoothScrollToken++;
    _targetScrollOffset = 0.0;
    if (_scrollController.hasClients) {
      _scrollController.jumpTo(0.0);
    }
  }

  void _openSection(SettingsSection section) {
    widget.onSectionChanged(section);
  }

  void _goBack() {
    widget.onClose();
  }

  void _handleDesktopPointerSignal(PointerSignalEvent event) {
    if (!Platform.isWindows || event is! PointerScrollEvent) return;
    if (!_scrollController.hasClients) return;

    final position = _scrollController.position;
    if (position.maxScrollExtent <= 0) return;

    if (!_isSmoothScrolling) {
      _targetScrollOffset = position.pixels;
    }

    _targetScrollOffset = (_targetScrollOffset + event.scrollDelta.dy * 1.1)
        .clamp(position.minScrollExtent, position.maxScrollExtent);

    _isSmoothScrolling = true;
    final token = ++_smoothScrollToken;

    _scrollController
        .animateTo(
          _targetScrollOffset,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOutQuart,
        )
        .whenComplete(() {
      if (token == _smoothScrollToken) {
        _isSmoothScrolling = false;
      }
    });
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
      final defaultDir = await settings.getDefaultDownloadDirectory();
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
          defaultDownloadsPath: defaultDir.path,
        );
        _isLoadingStorage = false;
      });
    } catch (_) {
      if (mounted) setState(() => _isLoadingStorage = false);
    }
  }

  List<_ScannedFolderInfo> _computeScannedFolders(List<Song> allSongs) {
    final excluded = <String>{};
    if (_storageStats != null) {
      excluded.add(p.normalize(_storageStats!.activeDownloadsPath).toLowerCase());
      excluded.add(p.normalize(_storageStats!.defaultDownloadsPath).toLowerCase());
    }

    final counts = <String, int>{};
    final originalPaths = <String, String>{};

    for (final s in allSongs) {
      final filePath = s.localFilePath;
      if (filePath == null || filePath.isEmpty || s.status != 'LOCAL') continue;
      final dirPath = p.normalize(p.dirname(filePath));
      final lower = dirPath.toLowerCase();

      if (lower.endsWith('mimusicadownloads') ||
          excluded.any((ex) => lower == ex || lower.startsWith('$ex${Platform.pathSeparator}'))) {
        continue;
      }

      counts[lower] = (counts[lower] ?? 0) + 1;
      originalPaths.putIfAbsent(lower, () => dirPath);
    }

    final list = counts.entries.map((e) {
      final fullPath = originalPaths[e.key]!;
      final baseName = p.basename(fullPath);
      return _ScannedFolderInfo(
        name: baseName.isNotEmpty ? baseName : fullPath,
        path: fullPath,
        songCount: e.value,
      );
    }).toList();

    list.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return list;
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
      _showSnack('Error: $e', bg: Colors.redAccent);
    }
  }

  Future<void> _resetDownloadFolder() async {
    await ref.read(appSettingsProvider).setCustomDownloadPath(null);
    await _refreshStorageStats();
    _showSnack('Carpeta restablecida por defecto');
  }

  Future<void> _updateYtDlp() async {
    if (_isUpdatingYtDlp) return;
    setState(() => _isUpdatingYtDlp = true);
    try {
      final msg = await ref.read(downloaderProvider).forceUpdateYtDlp();
      _showSnack(msg);
    } catch (e) {
      _showSnack('Error: $e', bg: Colors.redAccent);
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
      _showSnack('Error: $e', bg: Colors.redAccent);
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
      _showSnack('Error: $e', bg: Colors.redAccent);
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
            ? 'Se vincularon $count canciones con archivos locales'
            : 'No había canciones pendientes por vincular',
      );
    } catch (e) {
      ref.read(appSettingsProvider).addLog('Biblioteca', 'Error re-vinculando: $e');
      _showSnack('Error: $e', bg: Colors.redAccent);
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
      _showSnack('Error: $e', bg: Colors.redAccent);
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
            ? 'Se marcaron $missingCount archivos ausentes como pendientes'
            : 'Todos los archivos locales están en orden',
      );
    } catch (e) {
      ref.read(appSettingsProvider).addLog('Diagnóstico', 'Error verificando archivos: $e');
      _showSnack('Error: $e', bg: Colors.redAccent);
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
                      'Logs (${logs.length})',
                      style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
                    ),
                  ),
                ],
              ),
              content: SizedBox(
                width: 520,
                height: 360,
                child: logs.isEmpty
                    ? Center(
                        child: Text(
                          AppStrings.t(settings.language, 'no_logs'),
                          style: const TextStyle(color: Colors.grey, fontSize: 13),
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
                                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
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
                          .map((e) =>
                              '[${_formatLogTimestamp(e.timestamp)}] [${e.source}] ${e.message}')
                          .join('\n');
                      await Clipboard.setData(ClipboardData(text: text));
                      _showSnack('Copiado al portapapeles');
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
                  child: Text(AppStrings.t(settings.language, 'close')),
                ),
              ],
            );
          },
        );
      },
    );
  }

  String _sectionTitle(SettingsSection? section, AppLanguage lang) {
    switch (section) {
      case null:
        return AppStrings.t(lang, 'settings');
      case SettingsSection.playback:
        return AppStrings.t(lang, 'sec_playback');
      case SettingsSection.downloads:
        return AppStrings.t(lang, 'sec_downloads');
      case SettingsSection.sync:
        return AppStrings.t(lang, 'sec_sync');
      case SettingsSection.library:
        return AppStrings.t(lang, 'sec_library');
      case SettingsSection.appearance:
        return AppStrings.t(lang, 'sec_appearance');
      case SettingsSection.language:
        return AppStrings.t(lang, 'sec_language');
      case SettingsSection.storage:
        return AppStrings.t(lang, 'sec_storage');
    }
  }

  Widget _buildCategoryTile({
    required IconData icon,
    required String title,
    required String subtitle,
    required Color accent,
    required VoidCallback onTap,
    String? badge,
  }) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: const Color(0xFF181818),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFF282828)),
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(icon, size: 22, color: accent),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: const TextStyle(
                          fontSize: 15.5,
                          fontWeight: FontWeight.bold,
                          color: Colors.white,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        style: const TextStyle(color: Colors.grey, fontSize: 12),
                      ),
                    ],
                  ),
                ),
                if (badge != null)
                  Container(
                    margin: const EdgeInsets.only(right: 8),
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      badge,
                      style: const TextStyle(color: Colors.white70, fontSize: 11),
                    ),
                  ),
                const Icon(Icons.chevron_right, color: Colors.white54),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Ecualizador: controles en Android, aviso honesto en Windows y nada en
  /// otras plataformas. Si devuelve elementos, termina con un divisor.
  List<Widget> _buildEqualizerTiles(AppSettingsService settings, Color accent, Widget div) {
    final lang = settings.language;

    if (Platform.isWindows) {
      return [
        ListTile(
          leading: const Icon(Icons.info_outline, color: Colors.grey),
          title: Text(AppStrings.t(lang, 'eq_title')),
          subtitle: Text(
            AppStrings.t(lang, 'eq_unavailable_windows'),
            style: const TextStyle(color: Colors.grey, fontSize: 12),
          ),
        ),
        div,
      ];
    }
    if (!Platform.isAndroid) return const [];

    return [
      SwitchListTile(
        title: Text(AppStrings.t(lang, 'eq_title')),
        subtitle: Text(
          AppStrings.t(lang, 'eq_sub'),
          style: const TextStyle(color: Colors.grey, fontSize: 12),
        ),
        value: settings.equalizer.enabled,
        onChanged: settings.setEqEnabled,
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 14),
        child: EqualizerCard(settings: settings, accent: accent),
      ),
      div,
    ];
  }

  Widget _buildOptionGroup(List<Widget> children) {
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      decoration: BoxDecoration(
        color: const Color(0xFF181818),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFF282828)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: children,
      ),
    );
  }

  Widget _buildLanguageRow({
    required AppLanguage value,
    required AppLanguage current,
    required String title,
    required String code,
    required Color accent,
    required ValueChanged<AppLanguage> onSelect,
  }) {
    final selected = value == current;
    return ListTile(
      leading: Icon(
        selected ? Icons.radio_button_checked : Icons.radio_button_unchecked,
        color: selected ? accent : Colors.white54,
      ),
      title: Text(
        title,
        style: TextStyle(
          color: selected ? Colors.white : Colors.white70,
          fontWeight: selected ? FontWeight.bold : FontWeight.normal,
        ),
      ),
      subtitle: Text(code, style: const TextStyle(color: Colors.grey, fontSize: 12)),
      trailing: selected ? Icon(Icons.check, color: accent, size: 20) : null,
      onTap: () => onSelect(value),
    );
  }

  Widget _buildAccentChip({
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
          color: selected ? color.withValues(alpha: 0.22) : const Color(0xFF222222),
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

  List<Widget> _buildMainCategories(AppSettingsService settings, Color accent) {
    final lang = settings.language;
    return [
      _buildCategoryTile(
        icon: Icons.graphic_eq,
        title: AppStrings.t(lang, 'sec_playback'),
        subtitle: AppStrings.t(lang, 'sec_playback_sub'),
        accent: accent,
        onTap: () => _openSection(SettingsSection.playback),
      ),
      _buildCategoryTile(
        icon: Icons.download_for_offline_outlined,
        title: AppStrings.t(lang, 'sec_downloads'),
        subtitle: AppStrings.t(lang, 'sec_downloads_sub'),
        accent: accent,
        onTap: () => _openSection(SettingsSection.downloads),
      ),
      _buildCategoryTile(
        icon: Icons.sync_rounded,
        title: AppStrings.t(lang, 'sec_sync'),
        subtitle: AppStrings.t(lang, 'sec_sync_sub'),
        accent: accent,
        onTap: () => _openSection(SettingsSection.sync),
      ),
      _buildCategoryTile(
        icon: Icons.library_music_outlined,
        title: AppStrings.t(lang, 'sec_library'),
        subtitle: AppStrings.t(lang, 'sec_library_sub'),
        accent: accent,
        onTap: () => _openSection(SettingsSection.library),
      ),
      _buildCategoryTile(
        icon: Icons.palette_outlined,
        title: AppStrings.t(lang, 'sec_appearance'),
        subtitle: AppStrings.t(lang, 'sec_appearance_sub'),
        accent: accent,
        onTap: () => _openSection(SettingsSection.appearance),
      ),
      _buildCategoryTile(
        icon: Icons.language,
        title: AppStrings.t(lang, 'sec_language'),
        subtitle: AppStrings.t(lang, 'sec_language_sub'),
        accent: accent,
        onTap: () => _openSection(SettingsSection.language),
      ),
      _buildCategoryTile(
        icon: Icons.storage_outlined,
        title: AppStrings.t(lang, 'sec_storage'),
        subtitle: AppStrings.t(lang, 'sec_storage_sub'),
        accent: accent,
        onTap: () => _openSection(SettingsSection.storage),
      ),
    ];
  }

  List<Widget> _buildSectionDetails(
    SettingsSection section,
    AppSettingsService settings,
    List<Song> allSongs,
    Color accent,
  ) {
    final lang = settings.language;
    const div = Divider(height: 1, color: Color(0xFF242424));

    switch (section) {
      case SettingsSection.playback:
        return [
          _buildOptionGroup([
            SwitchListTile(
              title: Text(AppStrings.t(lang, 'remember_session')),
              subtitle: Text(
                AppStrings.t(lang, 'remember_session_sub'),
                style: const TextStyle(color: Colors.grey, fontSize: 12),
              ),
              value: settings.rememberLastSession,
              onChanged: settings.setRememberLastSession,
            ),
            div,
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(AppStrings.t(lang, 'crossfade'), style: const TextStyle(fontSize: 15)),
                      Text(
                        settings.crossfadeSeconds == 0
                            ? AppStrings.t(lang, 'disabled')
                            : '${settings.crossfadeSeconds.round()} s',
                        style: TextStyle(color: accent, fontWeight: FontWeight.bold, fontSize: 13),
                      ),
                    ],
                  ),
                  Text(
                    AppStrings.t(lang, 'crossfade_sub'),
                    style: const TextStyle(color: Colors.grey, fontSize: 12),
                  ),
                  Slider(
                    min: 0,
                    max: 12,
                    divisions: 12,
                    value: settings.crossfadeSeconds,
                    onChanged: settings.setCrossfadeSeconds,
                  ),
                ],
              ),
            ),
            if (Platform.isAndroid) ...[
              div,
              SwitchListTile(
                title: Text(AppStrings.t(lang, 'pause_disconnect')),
                subtitle: Text(
                  AppStrings.t(lang, 'pause_disconnect_sub'),
                  style: const TextStyle(color: Colors.grey, fontSize: 12),
                ),
                value: settings.pauseOnAudioDisconnect,
                onChanged: settings.setPauseOnAudioDisconnect,
              ),
            ],
            div,
            if (Platform.isAndroid)
              SwitchListTile(
                title: Text(AppStrings.t(lang, 'normalize_vol')),
                subtitle: Text(
                  AppStrings.t(lang, 'normalize_vol_sub'),
                  style: const TextStyle(color: Colors.grey, fontSize: 12),
                ),
                value: settings.normalizeVolume,
                onChanged: settings.setNormalizeVolume,
              )
            else
              ListTile(
                title: Text(AppStrings.t(lang, 'normalize_vol')),
                subtitle: Text(
                  AppStrings.t(lang, 'normalize_unavailable_windows'),
                  style: const TextStyle(color: Colors.grey, fontSize: 12),
                ),
              ),
            if (Platform.isAndroid) ...[
              div,
              SwitchListTile(
                title: Text(AppStrings.t(lang, 'skip_silence')),
                subtitle: Text(
                  AppStrings.t(lang, 'skip_silence_sub'),
                  style: const TextStyle(color: Colors.grey, fontSize: 12),
                ),
                value: settings.skipSilence,
                onChanged: settings.setSkipSilence,
              ),
            ],
            div,
            ..._buildEqualizerTiles(settings, accent, div),
            ListTile(
              title: Text(AppStrings.t(lang, 'queue_end')),
              subtitle: Text(
                AppStrings.t(lang, 'queue_end_sub'),
                style: const TextStyle(color: Colors.grey, fontSize: 12),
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
                    items: [
                      DropdownMenuItem(
                        value: QueueEndBehavior.stop,
                        child: Text(AppStrings.t(lang, 'stop')),
                      ),
                      DropdownMenuItem(
                        value: QueueEndBehavior.repeatAll,
                        child: Text(AppStrings.t(lang, 'auto_loop')),
                      ),
                    ],
                    onChanged: (v) {
                      if (v != null) settings.setQueueEndBehavior(v);
                    },
                  ),
                ),
              ),
            ),
          ]),
        ];

      case SettingsSection.downloads:
        return [
          _buildOptionGroup([
            ListTile(
              title: Text(AppStrings.t(lang, 'audio_quality')),
              subtitle: Text(
                AppStrings.t(lang, 'audio_quality_sub'),
                style: const TextStyle(color: Colors.grey, fontSize: 12),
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
                    items: [
                      DropdownMenuItem(
                        value: DownloadQuality.high,
                        child: Text(AppStrings.t(lang, 'q_high')),
                      ),
                      DropdownMenuItem(
                        value: DownloadQuality.balanced,
                        child: Text(AppStrings.t(lang, 'q_balanced')),
                      ),
                      DropdownMenuItem(
                        value: DownloadQuality.saver,
                        child: Text(AppStrings.t(lang, 'q_saver')),
                      ),
                    ],
                    onChanged: (v) {
                      if (v != null) settings.setDownloadQuality(v);
                    },
                  ),
                ),
              ),
            ),
            div,
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(AppStrings.t(lang, 'concurrent_dl'),
                          style: const TextStyle(fontSize: 15)),
                      Text(
                        '${settings.maxConcurrentDownloads} ${AppStrings.t(lang, 'at_once')}',
                        style: TextStyle(color: accent, fontWeight: FontWeight.bold, fontSize: 13),
                      ),
                    ],
                  ),
                  Text(
                    AppStrings.t(lang, 'concurrent_dl_sub'),
                    style: const TextStyle(color: Colors.grey, fontSize: 12),
                  ),
                  Slider(
                    min: 1,
                    max: 6,
                    divisions: 5,
                    value: settings.maxConcurrentDownloads.toDouble(),
                    onChanged: (v) => settings.setMaxConcurrentDownloads(v.round()),
                  ),
                ],
              ),
            ),
            if (Platform.isAndroid) ...[
              div,
              SwitchListTile(
                title: Text(AppStrings.t(lang, 'wifi_only')),
                subtitle: Text(
                  AppStrings.t(lang, 'wifi_only_sub'),
                  style: const TextStyle(color: Colors.grey, fontSize: 12),
                ),
                value: settings.wifiOnlyDownloads,
                onChanged: settings.setWifiOnlyDownloads,
              ),
            ],
            div,
            ListTile(
              title: Text(AppStrings.t(lang, 'custom_folder')),
              subtitle: Text(
                settings.customDownloadPath ??
                    (_storageStats?.activeDownloadsPath ?? AppStrings.t(lang, 'default_folder')),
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
                      child: Text(
                        AppStrings.t(lang, 'default_folder'),
                        style: const TextStyle(color: Colors.grey, fontSize: 12),
                      ),
                    ),
                  OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white,
                      side: const BorderSide(color: Color(0xFF3E3E3E)),
                    ),
                    onPressed: _pickCustomDownloadFolder,
                    child: Text(AppStrings.t(lang, 'change')),
                  ),
                ],
              ),
            ),
            if (Platform.isAndroid) ...[
              div,
              SwitchListTile(
                title: Text(AppStrings.t(lang, 'ytdlp_auto_update')),
                subtitle: Text(
                  AppStrings.t(lang, 'ytdlp_auto_update_sub'),
                  style: const TextStyle(color: Colors.grey, fontSize: 12),
                ),
                value: settings.ytDlpAutoUpdate,
                onChanged: settings.setYtDlpAutoUpdate,
              ),
            ],
            div,
            ListTile(
              title: Text(AppStrings.t(lang, 'update_ytdlp')),
              subtitle: Text(
                AppStrings.t(lang, 'update_ytdlp_sub'),
                style: const TextStyle(color: Colors.grey, fontSize: 12),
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
                        child: CircularProgressIndicator(strokeWidth: 2, color: Colors.black),
                      )
                    : const Icon(Icons.system_update_alt, size: 17),
                label: Text(_isUpdatingYtDlp
                    ? AppStrings.t(lang, 'updating')
                    : AppStrings.t(lang, 'update')),
              ),
            ),
          ]),
        ];

      case SettingsSection.sync:
        return [
          const SyncSectionView(),
        ];

      case SettingsSection.library:
        final scannedFolders = _computeScannedFolders(allSongs);
        return [
          _buildOptionGroup([
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              AppStrings.t(lang, 'scanned_folders'),
                              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              AppStrings.t(lang, 'scanned_folders_sub'),
                              style: const TextStyle(color: Colors.grey, fontSize: 12),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton.icon(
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
                            : Icon(Icons.create_new_folder_outlined, size: 17, color: accent),
                        label: Text(_isScanningFolder
                            ? AppStrings.t(lang, 'scanning')
                            : AppStrings.t(lang, 'scan_folder')),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  if (scannedFolders.isEmpty)
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: const Color(0xFF131313),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: const Color(0xFF262626)),
                      ),
                      child: Text(
                        AppStrings.t(lang, 'no_scanned_folders'),
                        style: const TextStyle(color: Colors.grey, fontSize: 12.5),
                      ),
                    )
                  else
                    Container(
                      decoration: BoxDecoration(
                        color: const Color(0xFF131313),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: const Color(0xFF262626)),
                      ),
                      child: Column(
                        children: [
                          for (int i = 0; i < scannedFolders.length; i++) ...[
                            if (i > 0) const Divider(height: 1, color: Color(0xFF242424)),
                            Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Icon(Icons.folder, color: accent, size: 22),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          scannedFolders[i].name,
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontWeight: FontWeight.w600,
                                            fontSize: 13.5,
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        SelectableText(
                                          scannedFolders[i].path,
                                          style: const TextStyle(
                                            color: Colors.grey,
                                            fontSize: 11.5,
                                            fontFamily: 'monospace',
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Container(
                                    padding:
                                        const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                    decoration: BoxDecoration(
                                      color: accent.withValues(alpha: 0.14),
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    child: Text(
                                      '${scannedFolders[i].songCount}',
                                      style: TextStyle(
                                        color: accent,
                                        fontWeight: FontWeight.bold,
                                        fontSize: 11.5,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                ],
              ),
            ),
            div,
            SwitchListTile(
              title: Text(AppStrings.t(lang, 'auto_metadata')),
              subtitle: Text(
                AppStrings.t(lang, 'auto_metadata_sub'),
                style: const TextStyle(color: Colors.grey, fontSize: 12),
              ),
              value: settings.autoEnrichMetadata,
              onChanged: settings.setAutoEnrichMetadata,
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
                    label: Text(AppStrings.t(lang, 'enrich_now')),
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
                    label: Text(AppStrings.t(lang, 'relink_lib')),
                  ),
                ],
              ),
            ),
            div,
            SwitchListTile(
              title: Text(AppStrings.t(lang, 'auto_lyrics')),
              subtitle: Text(
                AppStrings.t(lang, 'auto_lyrics_sub'),
                style: const TextStyle(color: Colors.grey, fontSize: 12),
              ),
              value: settings.autoFetchLyrics,
              onChanged: settings.setAutoFetchLyrics,
            ),
            div,
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(AppStrings.t(lang, 'lyrics_size'),
                          style: const TextStyle(fontSize: 15)),
                      Text(
                        '${settings.lyricsFontSize.round()} pt',
                        style: TextStyle(color: accent, fontWeight: FontWeight.bold, fontSize: 13),
                      ),
                    ],
                  ),
                  Slider(
                    min: 12,
                    max: 48,
                    divisions: 36,
                    value: settings.lyricsFontSize.clamp(12.0, 48.0),
                    onChanged: settings.setLyricsFontSize,
                  ),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: const Color(0xFF131313),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: const Color(0xFF262626)),
                    ),
                    child: Text(
                      AppStrings.t(lang, 'lyrics_preview'),
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: settings.lyricsFontSize.clamp(12.0, 48.0),
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ]),
        ];

      case SettingsSection.appearance:
        final previewColor = AppSettingsService.parseHexColor(_hexController.text);
        final customSavedColor =
            AppSettingsService.parseHexColor(settings.customAccentHex) ?? accent;

        return [
          _buildOptionGroup([
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(AppStrings.t(lang, 'accent_color'), style: const TextStyle(fontSize: 15)),
                  const SizedBox(height: 4),
                  Text(
                    AppStrings.t(lang, 'accent_color_sub'),
                    style: const TextStyle(color: Colors.grey, fontSize: 12),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      _buildAccentChip(
                        label: 'Verde',
                        color: const Color(0xFF1DB954),
                        selected: settings.accentPreset == AccentColorPreset.green,
                        onTap: () => _selectPresetColor(
                          settings,
                          AccentColorPreset.green,
                          '#1DB954',
                        ),
                      ),
                      _buildAccentChip(
                        label: 'Azul',
                        color: const Color(0xFF38BDF8),
                        selected: settings.accentPreset == AccentColorPreset.blue,
                        onTap: () => _selectPresetColor(
                          settings,
                          AccentColorPreset.blue,
                          '#38BDF8',
                        ),
                      ),
                      _buildAccentChip(
                        label: 'Morado',
                        color: const Color(0xFFA855F7),
                        selected: settings.accentPreset == AccentColorPreset.purple,
                        onTap: () => _selectPresetColor(
                          settings,
                          AccentColorPreset.purple,
                          '#A855F7',
                        ),
                      ),
                      _buildAccentChip(
                        label: 'Naranja',
                        color: const Color(0xFFF97316),
                        selected: settings.accentPreset == AccentColorPreset.orange,
                        onTap: () => _selectPresetColor(
                          settings,
                          AccentColorPreset.orange,
                          '#F97316',
                        ),
                      ),
                      _buildAccentChip(
                        label: 'Rosa',
                        color: const Color(0xFFEC4899),
                        selected: settings.accentPreset == AccentColorPreset.pink,
                        onTap: () => _selectPresetColor(
                          settings,
                          AccentColorPreset.pink,
                          '#EC4899',
                        ),
                      ),
                      if (settings.accentPreset == AccentColorPreset.custom)
                        _buildAccentChip(
                          label: settings.customAccentHex,
                          color: customSavedColor,
                          selected: true,
                          onTap: () {},
                        ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Text(
                    AppStrings.t(lang, 'custom_hex_color'),
                    style: const TextStyle(
                      color: Colors.white70,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Container(
                        width: 36,
                        height: 36,
                        decoration: BoxDecoration(
                          color: previewColor ?? const Color(0xFF2A2A2A),
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: previewColor != null ? Colors.white38 : Colors.redAccent,
                            width: 2,
                          ),
                        ),
                        child: previewColor == null
                            ? const Icon(Icons.question_mark, size: 16, color: Colors.white54)
                            : null,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextField(
                          controller: _hexController,
                          textCapitalization: TextCapitalization.characters,
                          inputFormatters: [
                            FilteringTextInputFormatter.allow(RegExp(r'[#0-9a-fA-FxX]')),
                            LengthLimitingTextInputFormatter(10),
                          ],
                          onChanged: (_) {
                            setState(() {
                              _hexError = null;
                            });
                          },
                          onSubmitted: (_) => _applyCustomHex(settings),
                          style: const TextStyle(
                            color: Colors.white,
                            fontFamily: 'monospace',
                            fontSize: 14,
                            letterSpacing: 0.8,
                          ),
                          decoration: InputDecoration(
                            isDense: true,
                            hintText: '#1DB954',
                            hintStyle: const TextStyle(color: Colors.grey),
                            filled: true,
                            fillColor: const Color(0xFF131313),
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 11,
                            ),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(10),
                              borderSide: const BorderSide(color: Color(0xFF333333)),
                            ),
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(10),
                              borderSide: BorderSide(
                                color: _hexError != null
                                    ? Colors.redAccent
                                    : const Color(0xFF333333),
                              ),
                            ),
                            focusedBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(10),
                              borderSide: BorderSide(
                                color: previewColor ?? accent,
                                width: 1.5,
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: previewColor ?? accent,
                          foregroundColor: Colors.black,
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                        ),
                        onPressed: () => _applyCustomHex(settings),
                        child: Text(
                          AppStrings.t(lang, 'apply'),
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                      ),
                    ],
                  ),
                  if (_hexError != null) ...[
                    const SizedBox(height: 6),
                    Text(
                      _hexError!,
                      style: const TextStyle(color: Colors.redAccent, fontSize: 12),
                    ),
                  ],
                ],
              ),
            ),
            div,
            SwitchListTile(
              title: Text(AppStrings.t(lang, 'marquee')),
              subtitle: Text(
                AppStrings.t(lang, 'marquee_sub'),
                style: const TextStyle(color: Colors.grey, fontSize: 12),
              ),
              value: settings.enableMarquee,
              onChanged: settings.setEnableMarquee,
            ),
            div,
            SwitchListTile(
              title: Text(AppStrings.t(lang, 'offline_mode')),
              subtitle: Text(
                AppStrings.t(lang, 'offline_mode_sub'),
                style: const TextStyle(color: Colors.grey, fontSize: 12),
              ),
              value: settings.offlineOnlyMode,
              onChanged: settings.setOfflineOnlyMode,
            ),
          ]),
        ];

      case SettingsSection.language:
        return [
          _buildOptionGroup([
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    AppStrings.t(lang, 'lang_title'),
                    style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    AppStrings.t(lang, 'lang_desc'),
                    style: const TextStyle(color: Colors.grey, fontSize: 12),
                  ),
                ],
              ),
            ),
            div,
            _buildLanguageRow(
              value: AppLanguage.esEs,
              current: settings.language,
              title: 'Español (España)',
              code: 'es-ES',
              accent: accent,
              onSelect: settings.setLanguage,
            ),
            div,
            _buildLanguageRow(
              value: AppLanguage.en,
              current: settings.language,
              title: 'English',
              code: 'en',
              accent: accent,
              onSelect: settings.setLanguage,
            ),
            div,
            _buildLanguageRow(
              value: AppLanguage.de,
              current: settings.language,
              title: 'Deutsch',
              code: 'de',
              accent: accent,
              onSelect: settings.setLanguage,
            ),
          ]),
        ];

      case SettingsSection.storage:
        final usedDownloads = _storageStats?.downloadsBytes ?? 0;
        final limitRatio = settings.storageLimitBytes > 0
            ? (usedDownloads / settings.storageLimitBytes).clamp(0.0, 1.0)
            : 0.0;

        return [
          _buildOptionGroup([
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          AppStrings.t(lang, 'storage_usage'),
                          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                        ),
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(Icons.refresh, size: 19, color: Colors.white70),
                        onPressed: _isLoadingStorage ? null : _refreshStorageStats,
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  if (_isLoadingStorage || _storageStats == null)
                    const LinearProgressIndicator(minHeight: 2)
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
                                '${AppStrings.t(lang, 'dl_songs')} (${_storageStats!.downloadsFileCount})',
                            value: _formatBytes(_storageStats!.downloadsBytes),
                          ),
                          const SizedBox(height: 6),
                          _StorageRow(
                            label: AppStrings.t(lang, 'custom_covers'),
                            value: _formatBytes(_storageStats!.coversBytes),
                          ),
                          const SizedBox(height: 6),
                          _StorageRow(
                            label: AppStrings.t(lang, 'database'),
                            value: _formatBytes(_storageStats!.databaseBytes),
                          ),
                          const Divider(height: 16, color: Color(0xFF2A2A2A)),
                          _StorageRow(
                            label: AppStrings.t(lang, 'total_used'),
                            value: _formatBytes(_storageStats!.totalBytes),
                            highlightColor: accent,
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            div,
            SwitchListTile(
              title: Text(AppStrings.t(lang, 'limit_storage')),
              subtitle: Text(
                AppStrings.t(lang, 'limit_storage_sub'),
                style: const TextStyle(color: Colors.grey, fontSize: 12),
              ),
              value: settings.storageLimitEnabled,
              onChanged: settings.setStorageLimitEnabled,
            ),
            if (settings.storageLimitEnabled)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(AppStrings.t(lang, 'storage_limit'),
                            style: const TextStyle(fontSize: 14)),
                        Text(
                          '${settings.storageLimitGb.toStringAsFixed(1)} GB',
                          style:
                              TextStyle(color: accent, fontWeight: FontWeight.bold, fontSize: 14),
                        ),
                      ],
                    ),
                    Slider(
                      min: 0.5,
                      max: 64.0,
                      divisions: 127,
                      value: settings.storageLimitGb,
                      onChanged: settings.setStorageLimitGb,
                    ),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFF131313),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: const Color(0xFF262626)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                AppStrings.t(lang, 'approx_songs'),
                                style: const TextStyle(color: Colors.white70, fontSize: 12.5),
                              ),
                              Text(
                                '≈ ${settings.estimatedSongsForLimit} ${AppStrings.t(lang, 'songs_unit')}',
                                style: TextStyle(
                                  color: accent,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 13.5,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '(~${settings.estimatedMbPerSong.toStringAsFixed(1)} MB / ${AppStrings.t(lang, 'song_singular')})',
                            style: const TextStyle(color: Colors.grey, fontSize: 11),
                          ),
                          const SizedBox(height: 10),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(4),
                            child: LinearProgressIndicator(
                              value: limitRatio,
                              minHeight: 6,
                              backgroundColor: Colors.white12,
                              valueColor: AlwaysStoppedAnimation<Color>(
                                limitRatio >= 0.9 ? Colors.redAccent : accent,
                              ),
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            '${_formatBytes(usedDownloads)} / ${settings.storageLimitGb.toStringAsFixed(1)} GB',
                            style: const TextStyle(color: Colors.white70, fontSize: 11.5),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            div,
            ListTile(
              title: Text(AppStrings.t(lang, 'clean_temp')),
              subtitle: Text(
                AppStrings.t(lang, 'clean_temp_sub'),
                style: const TextStyle(color: Colors.grey, fontSize: 12),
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
                    : const Icon(Icons.cleaning_services_outlined, size: 17, color: Colors.amber),
                label: Text(AppStrings.t(lang, 'clean')),
              ),
            ),
            div,
            ListTile(
              title: Text(AppStrings.t(lang, 'verify_files')),
              subtitle: Text(
                AppStrings.t(lang, 'verify_files_sub'),
                style: const TextStyle(color: Colors.grey, fontSize: 12),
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
                label: Text(AppStrings.t(lang, 'verify')),
              ),
            ),
            div,
            ListTile(
              title: Text(AppStrings.t(lang, 'error_logs')),
              subtitle: Text(
                settings.logs.isEmpty
                    ? AppStrings.t(lang, 'no_logs')
                    : '${settings.logs.length} logs',
                style: const TextStyle(color: Colors.grey, fontSize: 12),
              ),
              trailing: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.white,
                  side: const BorderSide(color: Color(0xFF3E3E3E)),
                ),
                onPressed: () => _openLogsDialog(settings),
                icon: const Icon(Icons.receipt_long_outlined, size: 17, color: Colors.amber),
                label: Text(AppStrings.t(lang, 'view_logs')),
              ),
            ),
          ]),
        ];
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(appSettingsProvider);
    final allSongs = ref.watch(songsStreamProvider).value ?? const <Song>[];
    final activeSection = widget.activeSection;

    return ListenableBuilder(
      listenable: settings,
      builder: (context, _) {
        final accent = settings.accentColor;
        final lang = settings.language;

        return LayoutBuilder(
          builder: (context, constraints) {
            final isMobile = constraints.maxWidth < 700;

            return Container(
              color: const Color(0xFF121212),
              child: Column(
                children: [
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
                          tooltip: AppStrings.t(lang, 'back'),
                          icon: const Icon(Icons.arrow_back, color: Colors.white),
                          onPressed: _goBack,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                _sectionTitle(activeSection, lang),
                                style: const TextStyle(
                                  fontSize: 21,
                                  fontWeight: FontWeight.bold,
                                  color: Colors.white,
                                ),
                              ),
                              if (activeSection == null)
                                Text(
                                  AppStrings.t(lang, 'settings_subtitle'),
                                  style: const TextStyle(color: Colors.grey, fontSize: 12),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: Listener(
                      onPointerSignal: _handleDesktopPointerSignal,
                      child: SingleChildScrollView(
                        controller: _scrollController,
                        padding: EdgeInsets.all(isMobile ? 12 : 24),
                        physics: Platform.isWindows
                            ? const NeverScrollableScrollPhysics()
                            : const BouncingScrollPhysics(
                                parent: AlwaysScrollableScrollPhysics(),
                              ),
                        child: Center(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 820),
                            child: AnimatedSwitcher(
                              duration: const Duration(milliseconds: 160),
                              child: Column(
                                key: ValueKey(activeSection?.name ?? 'root'),
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: activeSection == null
                                    ? _buildMainCategories(settings, accent)
                                    : _buildSectionDetails(
                                        activeSection,
                                        settings,
                                        allSongs,
                                        accent,
                                      ),
                              ),
                            ),
                          ),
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