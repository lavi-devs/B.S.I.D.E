import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';
import '../data/database.dart';
import 'app_localizations.dart';
import 'app_settings_service.dart';
import 'lyrics_service.dart';

class DownloaderService extends ChangeNotifier {
  static const MethodChannel _androidYtDlpChannel = MethodChannel('mi_musica/yt_dlp');

  final AppDatabase _db;
  final AppSettingsService _settings;
  final LyricsService _lyricsService;

  bool _isBatchDownloading = false;
  bool _cancelBatchRequested = false;
  int _completedCount = 0;
  int _totalToDownload = 0;

  final Set<String> _batchTargetIds = {};
  final Set<String> _batchFinishedIds = {};
  final Set<String> _cancelledSongIds = {};
  final Map<String, double> _songProgress = {};
  final Map<String, Process> _activeProcesses = {};
  final Map<String, Future<bool>> _activeDownloadFutures = {};

  Future<String>? _ytDlpInitFuture;
  Future<void>? _androidUpdateFuture;

  int get _maxConcurrentDownloads => _settings.maxConcurrentDownloads.clamp(1, 6);

  bool get isBatchDownloading => _isBatchDownloading;
  int get completedCount => _completedCount;
  int get totalToDownload => _totalToDownload;

  double getProgress(String songId) => _songProgress[songId] ?? 0.0;

  DownloaderService(this._db, this._settings, this._lyricsService) {
    if (Platform.isAndroid) {
      _androidYtDlpChannel.setMethodCallHandler((call) async {
        if (call.method == 'onProgress') {
          final args = call.arguments as Map?;
          final songId = args?['songId'] as String?;
          final progress = (args?['progress'] as num?)?.toDouble();
          if (songId != null && progress != null && !_cancelledSongIds.contains(songId)) {
            _songProgress[songId] = progress.clamp(0.02, 0.99);
            notifyListeners();
          }
        }
      });
    }
  }

  /// Fuerza la actualización manual del motor yt-dlp desde Ajustes
  Future<String> forceUpdateYtDlp() async {
    if (Platform.isWindows) {
      try {
        final supportDir = await getApplicationSupportDirectory();
        final exeFile = File(p.join(supportDir.path, 'bin', 'yt-dlp.exe'));
        if (await exeFile.exists()) {
          await exeFile.delete();
        }
        _ytDlpInitFuture = null;
        await _ensureYtDlpBinary();
        _settings.addLog('yt-dlp', 'Motor yt-dlp.exe actualizado correctamente.');
        return 'Motor yt-dlp actualizado correctamente.';
      } catch (e) {
        _settings.addLog('yt-dlp', 'Error actualizando yt-dlp.exe: $e');
        rethrow;
      }
    } else if (Platform.isAndroid) {
      try {
        _androidUpdateFuture = null;
        await _androidYtDlpChannel.invokeMethod('update');
        _settings.addLog('yt-dlp', 'Motor yt-dlp Android actualizado correctamente.');
        return 'Motor yt-dlp actualizado correctamente.';
      } catch (e) {
        _settings.addLog('yt-dlp', 'Error actualizando yt-dlp Android: $e');
        rethrow;
      }
    }
    return 'Actualización no necesaria en esta plataforma.';
  }

  String _windowsFormatSelector() {
    switch (_settings.downloadQuality) {
      case DownloadQuality.high:
        return 'ba[ext=m4a][acodec^=mp4a]/ba[ext=m4a]/ba[acodec^=mp4a]/ba';
      case DownloadQuality.balanced:
        return 'ba[ext=m4a][abr<=192]/ba[abr<=192]/ba[ext=m4a]/ba';
      case DownloadQuality.saver:
        return 'ba[ext=m4a][abr<=128]/ba[abr<=128]/ba[ext=m4a]/ba';
    }
  }

  Future<String> _detectAudioExtension(File file) async {
    try {
      final header = await file.openRead(0, 12).expand((chunk) => chunk).toList();
      if (header.length >= 4) {
        if (header[0] == 0x1A && header[1] == 0x45 && header[2] == 0xDF && header[3] == 0xA3) {
          return '.webm';
        }
        if (header[0] == 0x4F && header[1] == 0x67 && header[2] == 0x67 && header[3] == 0x53) {
          return '.ogg';
        }
        if ((header[0] == 0x49 && header[1] == 0x44 && header[2] == 0x33) ||
            (header[0] == 0xFF && (header[1] & 0xE0) == 0xE0)) {
          return '.mp3';
        }
      }
    } catch (_) {}
    return '.m4a';
  }

  String _buildYoutubeSearchTitle(String rawTitle) {
    var title = rawTitle.trim();
    title = title.replaceAll(
      RegExp(
        r'[\(\[][^\)\]]*(remaster\w*|deluxe|anniversary|mono|stereo|19\d\d|20\d\d)[^\)\]]*[\)\]]',
        caseSensitive: false,
      ),
      ' ',
    );
    title = title.replaceAll(
      RegExp(r'\s+[-–—/]\s+.*(remaster\w*|19\d\d|20\d\d).*$', caseSensitive: false),
      ' ',
    );
    title = title.replaceAll(RegExp(r'\s+'), ' ').trim();
    return title.isNotEmpty ? title : rawTitle.trim();
  }

  Future<String> _ensureYtDlpBinary() {
    _ytDlpInitFuture ??= _downloadYtDlpIfNeeded();
    return _ytDlpInitFuture!;
  }

  Future<String> _downloadYtDlpIfNeeded() async {
    final supportDir = await getApplicationSupportDirectory();
    final binDir = Directory(p.join(supportDir.path, 'bin'));
    if (!await binDir.exists()) {
      await binDir.create(recursive: true);
    }

    final exePath = p.join(binDir.path, 'yt-dlp.exe');
    final exeFile = File(exePath);

    if (await exeFile.exists() && await exeFile.length() > 1000000) {
      return exePath;
    }

    debugPrint('Descargando motor yt-dlp.exe en AppData...');
    final url = Uri.parse(
      'https://github.com/yt-dlp/yt-dlp/releases/latest/download/yt-dlp.exe',
    );
    final response = await http.get(url).timeout(const Duration(seconds: 60));

    if (response.statusCode != 200) {
      _ytDlpInitFuture = null;
      throw Exception('No se pudo inicializar el motor de descargas (HTTP ${response.statusCode})');
    }

    await exeFile.writeAsBytes(response.bodyBytes, flush: true);
    return exePath;
  }

  Future<void> _ensureAndroidYtDlpUpdatedOnce() {
    _androidUpdateFuture ??= _androidYtDlpChannel
        .invokeMethod('update')
        .then((_) {})
        .catchError((e) {
      debugPrint('Error actualizando yt-dlp Android: $e');
      _settings.addLog('yt-dlp', 'Error actualizando yt-dlp Android: $e');
    });
    return _androidUpdateFuture!;
  }

  Future<void> cancelSongDownload(String songId) async {
    _cancelledSongIds.add(songId);

    if (_isBatchDownloading && _batchTargetIds.remove(songId)) {
      _batchFinishedIds.remove(songId);
      _totalToDownload = _batchTargetIds.length;
      _completedCount = _batchFinishedIds.length;
    }

    if (Platform.isWindows) {
      _activeProcesses[songId]?.kill();
      _activeProcesses.remove(songId);
    } else if (Platform.isAndroid) {
      try {
        await _androidYtDlpChannel.invokeMethod('cancel', {'songId': songId});
      } catch (_) {}
    }

    _songProgress.remove(songId);
    await _db.updateSongDownloadStatus(songId: songId, status: 'CLOUD_ONLY');
    notifyListeners();
  }

  Future<void> cancelAllDownloads() async {
    _cancelBatchRequested = true;

    if (Platform.isWindows) {
      for (final entry in _activeProcesses.entries) {
        entry.value.kill();
      }
      _activeProcesses.clear();
    }

    final activeIds = {..._songProgress.keys, ..._activeDownloadFutures.keys};
    for (final songId in activeIds) {
      _cancelledSongIds.add(songId);
      if (Platform.isAndroid) {
        try {
          await _androidYtDlpChannel.invokeMethod('cancel', {'songId': songId});
        } catch (_) {}
      }
      await _db.updateSongDownloadStatus(songId: songId, status: 'CLOUD_ONLY');
    }

    if (Platform.isAndroid) {
      try {
        await _androidYtDlpChannel.invokeMethod('endBackgroundSession');
      } catch (_) {}
    }

    _songProgress.clear();
    _batchTargetIds.clear();
    _batchFinishedIds.clear();
    _completedCount = 0;
    _totalToDownload = 0;
    _isBatchDownloading = false;
    notifyListeners();
  }

  Future<bool> redownloadSong(Song song) async {
    if (_activeDownloadFutures.containsKey(song.id)) return false;

    if (song.localFilePath != null) {
      final oldFile = File(song.localFilePath!);
      if (await oldFile.exists()) {
        try {
          await oldFile.delete();
        } catch (e) {
          debugPrint('No se pudo borrar archivo previo (${song.title}): $e');
        }
      }
    }

    await _db.updateSongDownloadStatus(songId: song.id, status: 'CLOUD_ONLY');
    return downloadSingleSong(song);
  }

  Future<void> downloadPendingSongs(List<Song> songs) async {
    final pending = songs.where((s) => s.status == 'CLOUD_ONLY').toList();
    if (pending.isEmpty || _isBatchDownloading) return;

    if (Platform.isAndroid && _settings.wifiOnlyDownloads) {
      final onWifi = await _settings.isWifiConnected();
      if (!onWifi) {
        _settings.addLog(
          'Descargas',
          'Descarga por lotes bloqueada: opción "Solo descargar por Wi-Fi" activa.',
        );
        return;
      }
    }

    if (_settings.storageLimitEnabled) {
      final usedBytes = await _settings.getDownloadsDirectoryBytes();
      if (usedBytes >= _settings.storageLimitBytes) {
        _settings.addLog(
          'Almacenamiento',
          'Límite de ${_settings.storageLimitGb.toStringAsFixed(1)} GB alcanzado.',
        );
        return;
      }
    }

    _isBatchDownloading = true;
    _cancelBatchRequested = false;
    _batchTargetIds
      ..clear()
      ..addAll(pending.map((s) => s.id));
    _batchFinishedIds.clear();
    _completedCount = 0;
    _totalToDownload = _batchTargetIds.length;
    notifyListeners();

    if (Platform.isAndroid) {
      try {
        await _androidYtDlpChannel.invokeMethod('beginBackgroundSession', {
          'total': _totalToDownload,
        });
      } catch (_) {}
    }

    final queue = List<Song>.from(pending);
    final workerCount = math.min(_maxConcurrentDownloads, queue.length);

    try {
      final workers = List.generate(workerCount, (_) async {
        while (queue.isNotEmpty && !_cancelBatchRequested) {
          final song = queue.removeAt(0);

          if (!_batchTargetIds.contains(song.id) ||
              _batchFinishedIds.contains(song.id) ||
              _activeDownloadFutures.containsKey(song.id)) {
            continue;
          }

          await downloadSingleSong(song);
        }
      });

      await Future.wait(workers);

      if (!_cancelBatchRequested) {
        final inFlightBatchFutures = _batchTargetIds
            .map((id) => _activeDownloadFutures[id])
            .whereType<Future<bool>>()
            .toList();
        if (inFlightBatchFutures.isNotEmpty) {
          await Future.wait(inFlightBatchFutures);
        }
      }
    } finally {
      if (Platform.isAndroid) {
        try {
          await _androidYtDlpChannel.invokeMethod('endBackgroundSession');
        } catch (_) {}
      }
      _isBatchDownloading = false;
      _cancelBatchRequested = false;
      _batchTargetIds.clear();
      _batchFinishedIds.clear();
      notifyListeners();
    }
  }

  Future<bool> _runAndroidYtDlp({
    required String songId,
    required String queryOrUrl,
    required String outputPath,
    required String songTitle,
  }) async {
    try {
      final ok = await _androidYtDlpChannel.invokeMethod<bool>('download', {
        'songId': songId,
        'queryOrUrl': queryOrUrl,
        'outputPath': outputPath,
        'songTitle': songTitle,
      });
      return ok == true;
    } on PlatformException catch (e) {
      debugPrint('Error inicial yt-dlp Android: ${e.message}');
      _settings.addLog('yt-dlp', 'Error inicial ($songTitle): ${e.message ?? e.code}');
      if (_cancelledSongIds.contains(songId) || _cancelBatchRequested) {
        return false;
      }

      if (!_settings.ytDlpAutoUpdate) {
        // Sin actualización automática: no hay petición de red extra, solo un aviso.
        _settings.addLog(
          'yt-dlp',
          AppStrings.t(_settings.language, 'ytdlp_download_failed_hint'),
        );
      } else if (_androidUpdateFuture == null) {
        debugPrint('Actualizando yt-dlp nativo en Android...');
        await _ensureAndroidYtDlpUpdatedOnce();
        if (_cancelledSongIds.contains(songId) || _cancelBatchRequested) {
          return false;
        }
        try {
          final retryOk = await _androidYtDlpChannel.invokeMethod<bool>('download', {
            'songId': songId,
            'queryOrUrl': queryOrUrl,
            'outputPath': outputPath,
            'songTitle': songTitle,
          });
          return retryOk == true;
        } catch (retryErr) {
          debugPrint('Error tras actualizar yt-dlp Android: $retryErr');
          _settings.addLog('yt-dlp', 'Reintento fallido ($songTitle): $retryErr');
        }
      }
      return false;
    }
  }

  Future<bool> downloadSingleSong(Song song) {
    final existing = _activeDownloadFutures[song.id];
    if (existing != null) return existing;

    final future = _executeSingleDownload(song);
    _activeDownloadFutures[song.id] = future;
    future.whenComplete(() => _activeDownloadFutures.remove(song.id));
    return future;
  }

  Future<bool> _executeSingleDownload(Song song) async {
    if (Platform.isAndroid && _settings.wifiOnlyDownloads) {
      final onWifi = await _settings.isWifiConnected();
      if (!onWifi) {
        _settings.addLog(
          'Descargas',
          'No se descargó "${song.title}": solo se permiten descargas por Wi-Fi.',
        );
        return false;
      }
    }

    if (_settings.storageLimitEnabled) {
      final usedBytes = await _settings.getDownloadsDirectoryBytes();
      if (usedBytes >= _settings.storageLimitBytes) {
        _settings.addLog(
          'Almacenamiento',
          'Límite de ${_settings.storageLimitGb.toStringAsFixed(1)} GB alcanzado. No se descargó "${song.title}".',
        );
        return false;
      }
    }

    _cancelledSongIds.remove(song.id);
    _songProgress[song.id] = 0.02;
    notifyListeners();

    final yt = YoutubeExplode();
    File? tempFile;

    try {
      await _db.updateSongDownloadStatus(songId: song.id, status: 'DOWNLOADING');

      final searchTitle = _buildYoutubeSearchTitle(song.title);
      final searchQuery = '${song.artist} - $searchTitle Official Audio';
      String targetQueryOrUrl = 'ytsearch1:$searchQuery';
      int finalDuration = song.durationSeconds;

      try {
        final primaryResults = await yt.search
            .search(searchQuery)
            .timeout(const Duration(seconds: 10));
        final allCandidates = List<Video>.from(primaryResults);
        Video? selectedVideo = _selectBestMatch(allCandidates, song.durationSeconds, song.title);

        if (song.durationSeconds > 0) {
          final bestDur = selectedVideo?.duration?.inSeconds ?? 0;
          final bestDiff = bestDur > 0 ? (bestDur - song.durationSeconds).abs() : 999999;

          if (bestDiff > 10) {
            final bool needsShorterEdit =
                bestDur > 0 && (bestDur - song.durationSeconds) > 45;
            final fallbackQuery = needsShorterEdit
                ? '${song.artist} - $searchTitle radio edit single version'
                : '${song.artist} - $searchTitle';
            try {
              final extraResults = await yt.search
                  .search(fallbackQuery)
                  .timeout(const Duration(seconds: 8));
              final seen = allCandidates.map((v) => v.id.value).toSet();
              for (final v in extraResults) {
                if (seen.add(v.id.value)) {
                  allCandidates.add(v);
                }
              }
              selectedVideo = _selectBestMatch(allCandidates, song.durationSeconds, song.title);
            } catch (_) {}
          }
        }

        if (selectedVideo != null) {
          targetQueryOrUrl = 'https://www.youtube.com/watch?v=${selectedVideo.id.value}';
          finalDuration = selectedVideo.duration?.inSeconds ?? song.durationSeconds;
        }
      } catch (e) {
        debugPrint('Usando búsqueda directa en yt-dlp: $e');
      }

      if (_cancelledSongIds.contains(song.id) || _cancelBatchRequested) {
        await _db.updateSongDownloadStatus(songId: song.id, status: 'CLOUD_ONLY');
        return false;
      }

      final downloadDir = await _settings.resolveDownloadDirectory();
      final safeName = '${song.artist} - ${song.title}'
          .replaceAll(RegExp(r'[<>:"/\\|?*]'), '_')
          .trim();
      final shortId = song.id.length >= 6 ? song.id.substring(0, 6) : song.id;
      final tempPath = p.join(downloadDir.path, '${song.id}.temp.audio');
      tempFile = File(tempPath);

      if (await tempFile.exists()) {
        await tempFile.delete();
      }

      if (Platform.isWindows) {
        final ytDlpExe = await _ensureYtDlpBinary();
        final args = [
          targetQueryOrUrl,
          '-f',
          _windowsFormatSelector(),
          '-o',
          tempPath,
          '--no-playlist',
          '--no-part',
          '--newline',
          '--force-overwrites',
          '--no-warnings',
        ];

        final process = await Process.start(ytDlpExe, args, runInShell: false);
        _activeProcesses[song.id] = process;

        final stderrBuffer = StringBuffer();
        process.stderr
            .map((chunk) => utf8.decode(chunk, allowMalformed: true))
            .listen(stderrBuffer.write);

        final progressRegex = RegExp(r'\[download\]\s+(\d+\.?\d*)%');
        process.stdout
            .map((chunk) => utf8.decode(chunk, allowMalformed: true))
            .transform(const LineSplitter())
            .listen((line) {
          final match = progressRegex.firstMatch(line);
          if (match != null) {
            final pct = double.tryParse(match.group(1)!) ?? 0.0;
            _songProgress[song.id] = (pct / 100.0).clamp(0.02, 0.99);
            notifyListeners();
          }
        });

        final exitCode = await process.exitCode;
        _activeProcesses.remove(song.id);

        if (_cancelledSongIds.contains(song.id) || _cancelBatchRequested || exitCode != 0) {
          if (exitCode != 0 && !_cancelledSongIds.contains(song.id) && !_cancelBatchRequested) {
            final errMsg = stderrBuffer.toString().trim();
            _settings.addLog(
              'yt-dlp',
              'Fallo al descargar "${song.title}" (código $exitCode)${errMsg.isNotEmpty ? ': $errMsg' : ''}',
            );
          }
          if (await tempFile.exists()) await tempFile.delete();
          await _db.updateSongDownloadStatus(songId: song.id, status: 'CLOUD_ONLY');
          return false;
        }
      } else if (Platform.isAndroid) {
        final ok = await _runAndroidYtDlp(
          songId: song.id,
          queryOrUrl: targetQueryOrUrl,
          outputPath: tempPath,
          songTitle: '${song.artist} - ${song.title}',
        );

        if (!ok || _cancelledSongIds.contains(song.id) || _cancelBatchRequested) {
          if (await tempFile.exists()) await tempFile.delete();
          await _db.updateSongDownloadStatus(songId: song.id, status: 'CLOUD_ONLY');
          return false;
        }
      }

      if (!await tempFile.exists() || await tempFile.length() < 10240) {
        _settings.addLog('Descargas', 'Archivo vacío o corrupto al descargar "${song.title}".');
        if (await tempFile.exists()) await tempFile.delete();
        await _db.updateSongDownloadStatus(songId: song.id, status: 'CLOUD_ONLY');
        return false;
      }

      final realExt = await _detectAudioExtension(tempFile);
      final finalPath = p.join(downloadDir.path, '$safeName [$shortId]$realExt');

      final finalFile = File(finalPath);
      if (await finalFile.exists()) {
        await finalFile.delete();
      }
      await tempFile.rename(finalPath);

      final bytes = await finalFile.readAsBytes();
      final hash = sha256.convert(bytes).toString();

      await _db.updateSongDownloadStatus(
        songId: song.id,
        status: 'LOCAL',
        localFilePath: finalFile.path,
        fileHash: hash,
        durationSeconds: finalDuration,
      );

      // Descargar automáticamente la letra junto a la canción
      if (_settings.autoFetchLyrics) {
        final savedSong = await _db.getSongById(song.id) ?? song;
        unawaited(
          _lyricsService.getLyrics(savedSong).then((_) {}).catchError((e) {
            debugPrint('No se pudo descargar letra para ${song.title}: $e');
          }),
        );
      }

      return true;
    } catch (e) {
      debugPrint('Error en downloadSingleSong (${song.title}): $e');
      _settings.addLog('Descargas', 'Error descargando "${song.title}": $e');
      if (tempFile != null && await tempFile.exists()) {
        try {
          await tempFile.delete();
        } catch (_) {}
      }
      await _db.updateSongDownloadStatus(songId: song.id, status: 'CLOUD_ONLY');
      return false;
    } finally {
      final wasIndividuallyCancelled = _cancelledSongIds.contains(song.id);
      _activeProcesses.remove(song.id);
      _songProgress.remove(song.id);
      _cancelledSongIds.remove(song.id);

      if (_isBatchDownloading &&
          !_cancelBatchRequested &&
          !wasIndividuallyCancelled &&
          _batchTargetIds.contains(song.id)) {
        _batchFinishedIds.add(song.id);
        _completedCount = _batchFinishedIds.length;
      }

      yt.close();
      notifyListeners();
    }
  }

  Video? _selectBestMatch(List<Video> candidates, int targetSeconds, String songTitle) {
    if (candidates.isEmpty) return null;
    if (targetSeconds <= 0) return candidates.first;

    final titleLower = songTitle.toLowerCase();
    final allowLive = titleLower.contains('live') || titleLower.contains('directo');

    final cleanCandidates = candidates.where((v) {
      final vTitle = v.title.toLowerCase();
      if (!allowLive && (vTitle.contains(' live ') || vTitle.contains('(live)'))) {
        return false;
      }
      return v.duration != null;
    }).toList();

    final pool = cleanCandidates.isNotEmpty ? cleanCandidates : candidates;

    Video? best;
    int minDiff = 999999;
    for (final video in pool) {
      final dur = video.duration?.inSeconds ?? 0;
      if (dur <= 0) continue;
      final diff = (dur - targetSeconds).abs();
      if (diff < minDiff) {
        minDiff = diff;
        best = video;
      }
    }

    return best ?? pool.first;
  }
}