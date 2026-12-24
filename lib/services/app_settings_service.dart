import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'equalizer_model.dart';

enum DownloadQuality { high, balanced, saver }
enum QueueEndBehavior { stop, repeatAll }
enum AccentColorPreset { green, blue, purple, orange, pink, dynamicCover, custom }
enum AppLanguage { esEs, en, de }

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

  bool _rememberLastSession = true;
  double _crossfadeSeconds = 0.0;
  bool _pauseOnAudioDisconnect = true;
  bool _normalizeVolume = false;
  bool _skipSilence = false;
  QueueEndBehavior _queueEndBehavior = QueueEndBehavior.stop;

  EqualizerSettings _equalizer = EqualizerSettings.defaults;
  EqDeviceProfile? _eqDeviceProfile;

  DownloadQuality _downloadQuality = DownloadQuality.high;
  int _maxConcurrentDownloads = Platform.isWindows ? 4 : 3;
  bool _wifiOnlyDownloads = false;
  String? _customDownloadPath;

  /// Valor por defecto del ajuste de actualización automática de yt-dlp (Android).
  /// Las builds para F-Droid lo desactivan con
  /// `--dart-define=BSIDE_YTDLP_AUTO_UPDATE=false`.
  static const bool defaultYtDlpAutoUpdate =
      bool.fromEnvironment('BSIDE_YTDLP_AUTO_UPDATE', defaultValue: true);

  bool _ytDlpAutoUpdate = defaultYtDlpAutoUpdate;

  bool _autoEnrichMetadata = true;
  bool _autoFetchLyrics = true;
  double _lyricsFontSize = 20.0;

  AccentColorPreset _accentPreset = AccentColorPreset.green;
  String _customAccentHex = '#1DB954';
  bool _enableMarquee = true;
  bool _offlineOnlyMode = false;

  AppLanguage _language = AppLanguage.esEs;

  bool _storageLimitEnabled = false;
  double _storageLimitGb = 5.0;

  final List<AppLogEntry> _logs = [];
  bool _loaded = false;

  AppSettingsService() {
    unawaited(_loadFromDisk());
  }

  /// Normaliza una cadena hexadecimal (#RRGGBB, RRGGBB, 0xFFRRGGBB) a formato #RRGGBB
  static String? normalizeHex(String input) {
    var cleaned = input.trim().toUpperCase();
    if (cleaned.startsWith('#')) {
      cleaned = cleaned.substring(1);
    } else if (cleaned.startsWith('0X')) {
      cleaned = cleaned.substring(2);
    }
    if (cleaned.length == 8) {
      cleaned = cleaned.substring(2);
    }
    if (cleaned.length != 6 || !RegExp(r'^[0-9A-F]{6}$').hasMatch(cleaned)) {
      return null;
    }
    return '#$cleaned';
  }

  static Color? parseHexColor(String input) {
    final normalized = normalizeHex(input);
    if (normalized == null) return null;
    final value = int.tryParse('FF${normalized.substring(1)}', radix: 16);
    if (value == null) return null;
    return Color(value);
  }

  bool get isLoaded => _loaded;
  bool get rememberLastSession => _rememberLastSession;
  double get crossfadeSeconds => _crossfadeSeconds;
  bool get pauseOnAudioDisconnect => _pauseOnAudioDisconnect;
  bool get normalizeVolume => _normalizeVolume;
  bool get skipSilence => _skipSilence;
  QueueEndBehavior get queueEndBehavior => _queueEndBehavior;
  EqualizerSettings get equalizer => _equalizer;
  EqDeviceProfile? get eqDeviceProfile => _eqDeviceProfile;

  DownloadQuality get downloadQuality => _downloadQuality;
  int get maxConcurrentDownloads => _maxConcurrentDownloads;
  bool get wifiOnlyDownloads => _wifiOnlyDownloads;
  String? get customDownloadPath => _customDownloadPath;

  bool get ytDlpAutoUpdate => _ytDlpAutoUpdate;
  bool get autoEnrichMetadata => _autoEnrichMetadata;
  bool get autoFetchLyrics => _autoFetchLyrics;
  double get lyricsFontSize => _lyricsFontSize;

  AccentColorPreset get accentPreset => _accentPreset;
  String get customAccentHex => _customAccentHex;
  bool get enableMarquee => _enableMarquee;
  bool get offlineOnlyMode => _offlineOnlyMode;

  AppLanguage get language => _language;

  bool get storageLimitEnabled => _storageLimitEnabled;
  double get storageLimitGb => _storageLimitGb;
  int get storageLimitBytes => (_storageLimitGb * 1024 * 1024 * 1024).round();

  double get estimatedMbPerSong {
    switch (_downloadQuality) {
      case DownloadQuality.high:
        return 6.5;
      case DownloadQuality.balanced:
        return 5.0;
      case DownloadQuality.saver:
        return 3.4;
    }
  }

  int get estimatedSongsForLimit =>
      ((_storageLimitGb * 1024.0) / estimatedMbPerSong).round();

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
      case AccentColorPreset.custom:
        return parseHexColor(_customAccentHex) ?? const Color(0xFF1DB954);
    }
  }

  Future<void> setRememberLastSession(bool v) => _update(() => _rememberLastSession = v);
  Future<void> setCrossfadeSeconds(double v) =>
      _update(() => _crossfadeSeconds = v.clamp(0.0, 12.0));
  Future<void> setPauseOnAudioDisconnect(bool v) => _update(() => _pauseOnAudioDisconnect = v);
  Future<void> setNormalizeVolume(bool v) => _update(() => _normalizeVolume = v);
  Future<void> setSkipSilence(bool v) => _update(() => _skipSilence = v);
  Future<void> setQueueEndBehavior(QueueEndBehavior v) => _update(() => _queueEndBehavior = v);

  Future<void> setEqEnabled(bool v) =>
      _update(() => _equalizer = _equalizer.copyWith(enabled: v));

  Future<void> setEqPreset(EqPreset v) =>
      _update(() => _equalizer = _equalizer.copyWith(preset: v));

  /// Vuelve al preset Plano y descarta la curva personalizada.
  /// Conserva el estado activado/desactivado.
  Future<void> resetEqualizer() => _update(
        () => _equalizer = EqualizerSettings(enabled: _equalizer.enabled, preset: EqPreset.flat),
      );

  /// Rango de dB que ofrece la interfaz: el real del dispositivo si ya se
  /// detectó, o ±[kEqDefaultRangeDb] mientras tanto.
  double get eqMinDb => _eqDeviceProfile?.minDb ?? -kEqDefaultRangeDb;
  double get eqMaxDb => _eqDeviceProfile?.maxDb ?? kEqDefaultRangeDb;

  /// Cambia una de las 6 bandas visuales en memoria (para arrastrar) sin escribir
  /// en disco, y pasa el preset a Personalizado. Funciona sin perfil de
  /// dispositivo. Llama a [commitEqualizer] al soltar.
  void previewEqBandGain(int index, double db) {
    if (index < 0 || index >= kEqVisualHz.length) return;
    final minDb = eqMinDb;
    final maxDb = eqMaxDb;
    final current = _equalizer.visualGains(minDb: minDb, maxDb: maxDb)[index];
    if (snapEqDb(db, minDb, maxDb) == current) return;
    _equalizer = _equalizer.withVisualBandEdited(index, db, minDb: minDb, maxDb: maxDb);
    notifyListeners();
  }

  Future<void> commitEqualizer() => _saveToDisk();

  /// Guarda el perfil de bandas del dispositivo. No hace nada si no ha cambiado.
  Future<void> updateEqDeviceProfile(EqDeviceProfile profile) async {
    if (_eqDeviceProfile == profile) return;
    await _update(() => _eqDeviceProfile = profile);
  }

  Future<void> setDownloadQuality(DownloadQuality v) => _update(() => _downloadQuality = v);
  Future<void> setMaxConcurrentDownloads(int v) =>
      _update(() => _maxConcurrentDownloads = v.clamp(1, 6));
  Future<void> setWifiOnlyDownloads(bool v) => _update(() => _wifiOnlyDownloads = v);
  Future<void> setCustomDownloadPath(String? path) => _update(() {
        final trimmed = path?.trim();
        _customDownloadPath = (trimmed == null || trimmed.isEmpty) ? null : trimmed;
      });

  Future<void> setYtDlpAutoUpdate(bool v) => _update(() => _ytDlpAutoUpdate = v);
  Future<void> setAutoEnrichMetadata(bool v) => _update(() => _autoEnrichMetadata = v);
  Future<void> setAutoFetchLyrics(bool v) => _update(() => _autoFetchLyrics = v);
  Future<void> setLyricsFontSize(double v) =>
      _update(() => _lyricsFontSize = v.clamp(12.0, 48.0));

  Future<void> setAccentPreset(AccentColorPreset v) => _update(() => _accentPreset = v);

  Future<bool> setCustomAccentHex(String rawHex) async {
    final normalized = normalizeHex(rawHex);
    if (normalized == null) return false;
    await _update(() {
      _customAccentHex = normalized;
      _accentPreset = AccentColorPreset.custom;
    });
    return true;
  }

  Future<void> setEnableMarquee(bool v) => _update(() => _enableMarquee = v);
  Future<void> setOfflineOnlyMode(bool v) => _update(() => _offlineOnlyMode = v);

  Future<void> setLanguage(AppLanguage v) => _update(() => _language = v);

  Future<void> setStorageLimitEnabled(bool v) => _update(() => _storageLimitEnabled = v);
  Future<void> setStorageLimitGb(double v) =>
      _update(() => _storageLimitGb = (v.clamp(0.5, 64.0) * 2).round() / 2.0);

  Future<Directory> getDefaultDownloadDirectory() async {
    final docsDir = await getApplicationDocumentsDirectory();
    return Directory(p.join(docsDir.path, 'MiMusicaDownloads'));
  }

  Future<Directory> resolveDownloadDirectory() async {
    final custom = _customDownloadPath;
    if (custom != null && custom.isNotEmpty) {
      final dir = Directory(custom);
      try {
        if (!await dir.exists()) await dir.create(recursive: true);
        return dir;
      } catch (e) {
        addLog('Descargas', 'No se pudo usar la carpeta personalizada ($custom): $e');
      }
    }
    final defaultDir = await getDefaultDownloadDirectory();
    if (!await defaultDir.exists()) await defaultDir.create(recursive: true);
    return defaultDir;
  }

  Future<int> getDownloadsDirectoryBytes() async {
    int total = 0;
    try {
      final dir = await resolveDownloadDirectory();
      if (!await dir.exists()) return 0;
      await for (final entity in dir.list(recursive: true, followLinks: false)) {
        if (entity is File) {
          try {
            total += await entity.length();
          } catch (_) {}
        }
      }
    } catch (_) {}
    return total;
  }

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
      AppLogEntry(timestamp: DateTime.now(), source: source, message: trimmed),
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
        final decoded = jsonDecode(await file.readAsString());
        if (decoded is Map) {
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
          _equalizer = EqualizerSettings.fromJson(decoded['equalizer']);
          _eqDeviceProfile = EqDeviceProfile.fromJson(decoded['eqDeviceProfile']);
          _downloadQuality = _parseEnum(
            DownloadQuality.values,
            decoded['downloadQuality']?.toString(),
            DownloadQuality.high,
          );
          _maxConcurrentDownloads = ((decoded['maxConcurrentDownloads'] as num?)?.toInt() ??
                  (Platform.isWindows ? 4 : 3))
              .clamp(1, 6);
          _wifiOnlyDownloads = decoded['wifiOnlyDownloads'] as bool? ?? false;
          final savedPath = decoded['customDownloadPath']?.toString().trim();
          _customDownloadPath = (savedPath == null || savedPath.isEmpty) ? null : savedPath;

          _ytDlpAutoUpdate = decoded['ytDlpAutoUpdate'] as bool? ?? defaultYtDlpAutoUpdate;
          _autoEnrichMetadata = decoded['autoEnrichMetadata'] as bool? ?? true;
          _autoFetchLyrics = decoded['autoFetchLyrics'] as bool? ?? true;
          _lyricsFontSize =
              ((decoded['lyricsFontSize'] as num?)?.toDouble() ?? 20.0).clamp(12.0, 48.0);

          _accentPreset = _parseEnum(
            AccentColorPreset.values,
            decoded['accentPreset']?.toString(),
            AccentColorPreset.green,
          );
          final savedHex = normalizeHex(decoded['customAccentHex']?.toString() ?? '');
          if (savedHex != null) {
            _customAccentHex = savedHex;
          }
          _enableMarquee = decoded['enableMarquee'] as bool? ?? true;
          _offlineOnlyMode = decoded['offlineOnlyMode'] as bool? ?? false;
          _language = _parseEnum(
            AppLanguage.values,
            decoded['language']?.toString(),
            AppLanguage.esEs,
          );
          _storageLimitEnabled = decoded['storageLimitEnabled'] as bool? ?? false;
          _storageLimitGb =
              ((decoded['storageLimitGb'] as num?)?.toDouble() ?? 5.0).clamp(0.5, 64.0);
        }
      }
    } catch (e) {
      debugPrint('Error cargando ajustes: $e');
    }

    try {
      final logFile = await _logsFile();
      if (await logFile.exists()) {
        final decoded = jsonDecode(await logFile.readAsString());
        if (decoded is List) {
          _logs.clear();
          for (final item in decoded) {
            if (item is Map) {
              _logs.add(AppLogEntry.fromJson(Map<String, dynamic>.from(item)));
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
      await file.writeAsString(
        jsonEncode({
          'rememberLastSession': _rememberLastSession,
          'crossfadeSeconds': _crossfadeSeconds,
          'pauseOnAudioDisconnect': _pauseOnAudioDisconnect,
          'normalizeVolume': _normalizeVolume,
          'skipSilence': _skipSilence,
          'queueEndBehavior': _queueEndBehavior.name,
          'equalizer': _equalizer.toJson(),
          'eqDeviceProfile': _eqDeviceProfile?.toJson(),
          'downloadQuality': _downloadQuality.name,
          'maxConcurrentDownloads': _maxConcurrentDownloads,
          'wifiOnlyDownloads': _wifiOnlyDownloads,
          'customDownloadPath': _customDownloadPath,
          'ytDlpAutoUpdate': _ytDlpAutoUpdate,
          'autoEnrichMetadata': _autoEnrichMetadata,
          'autoFetchLyrics': _autoFetchLyrics,
          'lyricsFontSize': _lyricsFontSize,
          'accentPreset': _accentPreset.name,
          'customAccentHex': _customAccentHex,
          'enableMarquee': _enableMarquee,
          'offlineOnlyMode': _offlineOnlyMode,
          'language': _language.name,
          'storageLimitEnabled': _storageLimitEnabled,
          'storageLimitGb': _storageLimitGb,
        }),
        flush: true,
      );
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