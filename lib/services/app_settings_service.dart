import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

enum DownloadQuality { high, balanced, saver }
enum QueueEndBehavior { stop, repeatAll }
enum AccentColorPreset { green, blue, purple, orange, pink, dynamicCover }

class AppLogEntry {
  final DateTime timestamp;
  final String source;
  final String message;

  const AppLogEntry({
    required this.timestamp,
    required this.source,
    required this.message,
  });

  Map<String, dynamic> toJson() => {
        'timestamp': timestamp.toIso8601String(),
        'source': source,
        'message': message,
      };

  factory AppLogEntry.fromJson(Map<String, dynamic> json) {
    return AppLogEntry(
      timestamp: DateTime.tryParse(json['timestamp']?.toString() ?? '') ?? DateTime.now(),
      source: (json['source'] ?? 'App').toString(),
      message: (json['message'] ?? '').toString(),
    );
  }
}

class AppSettingsService extends ChangeNotifier {
  static const int _maxLogEntries = 150;

  // 1. Reproducción y Audio
  bool _rememberLastSession = true;
  double _crossfadeSeconds = 0.0;
  bool _pauseOnAudioDisconnect = true;
  bool _normalizeVolume = false;
  bool _skipSilence = false;
  QueueEndBehavior _queueEndBehavior = QueueEndBehavior.stop;

  // 2. Descargas y Motor (yt-dlp)
  DownloadQuality _downloadQuality = DownloadQuality.high;
  int _maxConcurrentDownloads = Platform.isWindows ? 4 : 3;
  bool _wifiOnlyDownloads = false;
  String? _customDownloadPath;

  // 4. Biblioteca, Metadatos y Letras
  bool _autoEnrichMetadata = true;
  bool _autoFetchLyrics = true;
  double _lyricsFontSize = 20.0;

  // 5. Apariencia e Interfaz
  AccentColorPreset _accentPreset = AccentColorPreset.green;
  bool _enableMarquee = true;
  bool _offlineOnlyMode = false;

  // 6. Registro de errores
  final List<AppLogEntry> _logs = [];
  bool _loaded = false;

  AppSettingsService() {
    unawaited(_loadFromDisk());
  }

  bool get isLoaded => _loaded;

  // Getters
  bool get rememberLastSession => _rememberLastSession;
  double get crossfadeSeconds => _crossfadeSeconds;
  bool get pauseOnAudioDisconnect => _pauseOnAudioDisconnect;
  bool get normalizeVolume => _normalizeVolume;
  bool get skipSilence => _skipSilence;
  QueueEndBehavior get queueEndBehavior => _queueEndBehavior;

  DownloadQuality get downloadQuality => _downloadQuality;
  int get maxConcurrentDownloads => _maxConcurrentDownloads;
  bool get wifiOnlyDownloads => _wifiOnlyDownloads;
  String? get customDownloadPath => _customDownloadPath;

  bool get autoEnrichMetadata => _autoEnrichMetadata;
  bool get autoFetchLyrics => _autoFetchLyrics;
  double get lyricsFontSize => _lyricsFontSize;

  AccentColorPreset get accentPreset => _accentPreset;
  bool get enableMarquee => _enableMarquee;
  bool get offlineOnlyMode => _offlineOnlyMode;

  List<AppLogEntry> get logs => List.unmodifiable(_logs);

  Color get accentColor {
    switch (_accentPreset) {
      case AccentColorPreset.green:
      case AccentColorPreset.dynamicCover:
        return const Color(0xFF1DB954);
      case AccentColorPreset.blue:
        return const Color(0xFF38BDF8);
      case AccentColorPreset.purple:
        return const Color(0xFFA855F7);
      case AccentColorPreset.orange:
        return const Color(0xFFF97316);
      case AccentColorPreset.pink:
        return const Color(0xFFEC4899);
    }
  }

  // Setters con persistencia automática
  Future<void> setRememberLastSession(bool value) =>
      _update(() => _rememberLastSession = value);

  Future<void> setCrossfadeSeconds(double value) =>
      _update(() => _crossfadeSeconds = value.clamp(0.0, 12.0));

  Future<void> setPauseOnAudioDisconnect(bool value) =>
      _update(() => _pauseOnAudioDisconnect = value);

  Future<void> setNormalizeVolume(bool value) =>
      _update(() => _normalizeVolume = value);

  Future<void> setSkipSilence(bool value) =>
      _update(() => _skipSilence = value);

  Future<void> setQueueEndBehavior(QueueEndBehavior value) =>
      _update(() => _queueEndBehavior = value);

  Future<void> setDownloadQuality(DownloadQuality value) =>
      _update(() => _downloadQuality = value);

  Future<void> setMaxConcurrentDownloads(int value) =>
      _update(() => _maxConcurrentDownloads = value.clamp(1, 6));

  Future<void> setWifiOnlyDownloads(bool value) =>
      _update(() => _wifiOnlyDownloads = value);

  Future<void> setCustomDownloadPath(String? path) => _update(() {
        final trimmed = path?.trim();
        _customDownloadPath = (trimmed == null || trimmed.isEmpty) ? null : trimmed;
      });

  Future<void> setAutoEnrichMetadata(bool value) =>
      _update(() => _autoEnrichMetadata = value);

  Future<void> setAutoFetchLyrics(bool value) =>
      _update(() => _autoFetchLyrics = value);

  Future<void> setLyricsFontSize(double value) =>
      _update(() => _lyricsFontSize = value.clamp(14.0, 28.0));

  Future<void> setAccentPreset(AccentColorPreset value) =>
      _update(() => _accentPreset = value);

  Future<void> setEnableMarquee(bool value) =>
      _update(() => _enableMarquee = value);

  Future<void> setOfflineOnlyMode(bool value) =>
      _update(() => _offlineOnlyMode = value);

  Future<Directory> getDefaultDownloadDirectory() async {
    final docsDir = await getApplicationDocumentsDirectory();
    return Directory(p.join(docsDir.path, 'MiMusicaDownloads'));
  }

  Future<Directory> resolveDownloadDirectory() async {
    final custom = _customDownloadPath;
    if (custom != null && custom.isNotEmpty) {
      final dir = Directory(custom);
      try {
        if (!await dir.exists()) {
          await dir.create(recursive: true);
        }
        return dir;
      } catch (e) {
        addLog('Descargas', 'No se pudo usar la carpeta personalizada ($custom): $e');
      }
    }
    final defaultDir = await getDefaultDownloadDirectory();
    if (!await defaultDir.exists()) {
      await defaultDir.create(recursive: true);
    }
    return defaultDir;
  }

  /// Comprueba en Android si existe una interfaz Wi-Fi o Ethernet activa
  Future<bool> isWifiConnected() async {
    if (!Platform.isAndroid) return true;
    try {
      final interfaces = await NetworkInterface.list(
        includeLoopback: false,
        type: InternetAddressType.IPv4,
      );
      if (interfaces.isEmpty) return false;
      for (final iface in interfaces) {
        final name = iface.name.toLowerCase();
        if (name.startsWith('wlan') ||
            name.startsWith('wifi') ||
            name.startsWith('eth') ||
            name.startsWith('ap')) {
          return true;
        }
      }
      return false;
    } catch (_) {
      return true;
    }
  }

  void addLog(String source, String message) {
    final trimmed = message.trim();
    if (trimmed.isEmpty) return;

    _logs.insert(
      0,
      AppLogEntry(
        timestamp: DateTime.now(),
        source: source,
        message: trimmed,
      ),
    );
    if (_logs.length > _maxLogEntries) {
      _logs.removeRange(_maxLogEntries, _logs.length);
    }
    notifyListeners();
    unawaited(_saveLogsToDisk());
  }

  Future<void> clearLogs() async {
    _logs.clear();
    notifyListeners();
    await _saveLogsToDisk();
  }

  Future<void> _update(VoidCallback mutator) async {
    mutator();
    notifyListeners();
    await _saveToDisk();
  }

  Future<File> _settingsFile() async {
    final supportDir = await getApplicationSupportDirectory();
    return File(p.join(supportDir.path, 'app_settings.json'));
  }

  Future<File> _logsFile() async {
    final supportDir = await getApplicationSupportDirectory();
    return File(p.join(supportDir.path, 'app_logs.json'));
  }

  Future<void> _loadFromDisk() async {
    try {
      final file = await _settingsFile();
      if (await file.exists()) {
        final raw = await file.readAsString();
        final decoded = jsonDecode(raw);
        if (decoded is Map<String, dynamic>) {
          _rememberLastSession = decoded['rememberLastSession'] as bool? ?? true;
          _crossfadeSeconds =
              ((decoded['crossfadeSeconds'] as num?)?.toDouble() ?? 0.0).clamp(0.0, 12.0);
          _pauseOnAudioDisconnect = decoded['pauseOnAudioDisconnect'] as bool? ?? true;
          _normalizeVolume = decoded['normalizeVolume'] as bool? ?? false;
          _skipSilence = decoded['skipSilence'] as bool? ?? false;
          _queueEndBehavior = _parseEnum(
            QueueEndBehavior.values,
            decoded['queueEndBehavior']?.toString(),
            QueueEndBehavior.stop,
          );

          _downloadQuality = _parseEnum(
            DownloadQuality.values,
            decoded['downloadQuality']?.toString(),
            DownloadQuality.high,
          );
          _maxConcurrentDownloads =
              ((decoded['maxConcurrentDownloads'] as num?)?.toInt() ??
                      (Platform.isWindows ? 4 : 3))
                  .clamp(1, 6);
          _wifiOnlyDownloads = decoded['wifiOnlyDownloads'] as bool? ?? false;
          final savedPath = decoded['customDownloadPath']?.toString().trim();
          _customDownloadPath = (savedPath == null || savedPath.isEmpty) ? null : savedPath;

          _autoEnrichMetadata = decoded['autoEnrichMetadata'] as bool? ?? true;
          _autoFetchLyrics = decoded['autoFetchLyrics'] as bool? ?? true;
          _lyricsFontSize =
              ((decoded['lyricsFontSize'] as num?)?.toDouble() ?? 20.0).clamp(14.0, 28.0);

          _accentPreset = _parseEnum(
            AccentColorPreset.values,
            decoded['accentPreset']?.toString(),
            AccentColorPreset.green,
          );
          _enableMarquee = decoded['enableMarquee'] as bool? ?? true;
          _offlineOnlyMode = decoded['offlineOnlyMode'] as bool? ?? false;
        }
      }
    } catch (e) {
      debugPrint('Error cargando ajustes: $e');
    }

    try {
      final logFile = await _logsFile();
      if (await logFile.exists()) {
        final raw = await logFile.readAsString();
        final decoded = jsonDecode(raw);
        if (decoded is List) {
          _logs.clear();
          for (final item in decoded) {
            if (item is Map) {
              _logs.add(
                AppLogEntry.fromJson(
                  Map<String, dynamic>.from(item),
                ),
              );
              if (_logs.length >= _maxLogEntries) break;
            }
          }
        }
      }
    } catch (e) {
      debugPrint('Error cargando logs: $e');
    }

    _loaded = true;
    notifyListeners();
  }

  Future<void> _saveToDisk() async {
    try {
      final file = await _settingsFile();
      final payload = {
        'rememberLastSession': _rememberLastSession,
        'crossfadeSeconds': _crossfadeSeconds,
        'pauseOnAudioDisconnect': _pauseOnAudioDisconnect,
        'normalizeVolume': _normalizeVolume,
        'skipSilence': _skipSilence,
        'queueEndBehavior': _queueEndBehavior.name,
        'downloadQuality': _downloadQuality.name,
        'maxConcurrentDownloads': _maxConcurrentDownloads,
        'wifiOnlyDownloads': _wifiOnlyDownloads,
        'customDownloadPath': _customDownloadPath,
        'autoEnrichMetadata': _autoEnrichMetadata,
        'autoFetchLyrics': _autoFetchLyrics,
        'lyricsFontSize': _lyricsFontSize,
        'accentPreset': _accentPreset.name,
        'enableMarquee': _enableMarquee,
        'offlineOnlyMode': _offlineOnlyMode,
      };
      await file.writeAsString(jsonEncode(payload), flush: true);
    } catch (e) {
      debugPrint('Error guardando ajustes: $e');
    }
  }

  Future<void> _saveLogsToDisk() async {
    try {
      final file = await _logsFile();
      await file.writeAsString(
        jsonEncode(_logs.map((e) => e.toJson()).toList()),
        flush: true,
      );
    } catch (e) {
      debugPrint('Error guardando logs: $e');
    }
  }

  T _parseEnum<T extends Enum>(List<T> values, String? name, T fallback) {
    if (name == null) return fallback;
    for (final v in values) {
      if (v.name == name) return v;
    }
    return fallback;
  }
}