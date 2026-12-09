import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:just_audio/just_audio.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import '../data/database.dart';
import 'app_settings_service.dart';
import 'lyrics_service.dart';

enum PlaybackContextType { library, playlist, album, artist, search, recents, onlineDetail }

class AudioPlayerService extends ChangeNotifier {
  static const MethodChannel _lyricsNotifChannel =
      MethodChannel('mi_musica/lyrics_notification');
  static Future<_MusicAudioHandler>? _androidHandlerFuture;

  late final AndroidLoudnessEnhancer? _loudnessEnhancer;
  late final AudioPlayer _player;
  final AppDatabase? _db;
  final AppSettingsService? _settings;
  final LyricsService? _lyricsService;
  final StreamController<String> _errorController = StreamController<String>.broadcast();

  Song? _currentSong;
  String _currentContextName = 'Biblioteca Local';
  PlaybackContextType _currentContextType = PlaybackContextType.library;
  String? _currentContextId;
  List<Song> _originalContext = [];
  List<Song> _upNextContext = [];
  final List<Song> _priorityQueue = [];
  final List<Song> _history = [];

  bool _isShuffle = false;
  LoopMode _loopMode = LoopMode.off;
  double _currentVolume = 1.0;

  int _lastKnownPositionMs = 0;
  Duration _restoredDuration = Duration.zero;

  bool _isLoadingTrack = false;
  bool _currentTrackFailed = false;
  bool _isRestoring = true;
  int _loadToken = 0;
  ProcessingState _lastProcessingState = ProcessingState.idle;

  // Estado de efectos y crossfade
  bool? _appliedSkipSilence;
  bool? _appliedNormalizeVolume;
  int _fadeToken = 0;
  bool _isFadingOut = false;
  bool _isFadingIn = false;

  // Estado de la notificación personalizada de letras en Android
  bool _showNotificationLyrics = false;
  bool _isLoadingNotificationLyrics = false;
  LyricsData? _notificationLyrics;
  String? _notificationLyricsSongId;
  int _lastNotificationLyricIndex = -2;
  bool? _lastNotificationIsPlaying;
  int _lyricsLoadToken = 0;

  File? _stateFile;
  String? _lastSavedJson;
  Timer? _saveDebounceTimer;
  DateTime _lastPositionSaveTime = DateTime.fromMillisecondsSinceEpoch(0);

  _MusicAudioHandler? _androidHandler;
  late final StreamSubscription<PlayerState> _playerStateSub;
  late final StreamSubscription<PlaybackEvent> _playbackEventSub;
  late final StreamSubscription<Duration?> _durationSub;
  late final StreamSubscription<Duration> _positionSub;

  AudioPlayer get player => _player;
  Song? get currentSong => _currentSong;
  String get currentContextName => _currentContextName;
  PlaybackContextType get currentContextType => _currentContextType;
  String? get currentContextId => _currentContextId;
  bool get isPlaying => _player.playing;
  bool get isShuffle => _isShuffle;
  LoopMode get loopMode => _loopMode;
  bool get showNotificationLyrics => _showNotificationLyrics;
  List<Song> get priorityQueue => List.unmodifiable(_priorityQueue);
  List<Song> get upNextQueue => List.unmodifiable(_upNextContext);
  Stream<String> get errorStream => _errorController.stream;

  double get _effectiveTargetVolume {
    if (!Platform.isAndroid && (_settings?.normalizeVolume ?? false)) {
      return (_currentVolume * 0.85).clamp(0.0, 1.0);
    }
    return _currentVolume;
  }

  Song? get nextSong {
    if (_priorityQueue.isNotEmpty) return _priorityQueue.first;
    if (_upNextContext.isNotEmpty) return _upNextContext.first;
    final bool autoRepeat = _loopMode == LoopMode.all ||
        (_settings?.queueEndBehavior == QueueEndBehavior.repeatAll);
    if (autoRepeat && _originalContext.isNotEmpty) {
      return _originalContext.first;
    }
    return null;
  }

  Duration get currentPosition {
    final playerPos = _player.position;
    if (playerPos > Duration.zero) return playerPos;
    return Duration(milliseconds: _lastKnownPositionMs);
  }

  Duration get currentDuration {
    final playerDur = _player.duration;
    if (playerDur != null && playerDur > Duration.zero) return playerDur;
    if (_restoredDuration > Duration.zero) return _restoredDuration;
    final songSec = _currentSong?.durationSeconds ?? 0;
    if (songSec > 0) return Duration(seconds: songSec);
    return Duration.zero;
  }

  AudioPlayerService([this._db, this._settings, this._lyricsService]) {
    if (Platform.isAndroid) {
      _loudnessEnhancer = AndroidLoudnessEnhancer();
      _player = AudioPlayer(
        handleInterruptions: true,
        audioPipeline: AudioPipeline(
          androidAudioEffects: [_loudnessEnhancer!],
        ),
      );
      _lyricsNotifChannel.setMethodCallHandler(_handleNativeLyricsAction);
    } else {
      _loudnessEnhancer = null;
      _player = AudioPlayer();
    }

    _settings?.addListener(_onSettingsChanged);

    _playerStateSub = _player.playerStateStream.listen((state) {
      final justCompleted = state.processingState == ProcessingState.completed &&
          _lastProcessingState != ProcessingState.completed;
      _lastProcessingState = state.processingState;

      if (justCompleted && !_isLoadingTrack && !_currentTrackFailed && !_isFadingOut) {
        _handleTrackCompleted();
      }
      _syncNotificationState();

      if (Platform.isAndroid &&
          _showNotificationLyrics &&
          _lastNotificationIsPlaying != state.playing) {
        _updateNotificationLyricForPosition(currentPosition, force: true);
      }

      notifyListeners();
    });

    _playbackEventSub = _player.playbackEventStream.listen((_) {
      _syncNotificationState();
    });

    _durationSub = _player.durationStream.listen((duration) {
      if (duration != null && duration > Duration.zero && _currentSong != null) {
        _restoredDuration = duration;
        _androidHandler?.updateSong(_currentSong!, durationOverride: duration);
        notifyListeners();
      }
    });

    _positionSub = _player.positionStream.listen((pos) {
      if (_isRestoring || _isLoadingTrack || _currentSong == null) return;
      if (_player.playing && pos.inMilliseconds > 0) {
        _lastKnownPositionMs = pos.inMilliseconds;
        final now = DateTime.now();
        if (now.difference(_lastPositionSaveTime) >= const Duration(seconds: 2)) {
          _lastPositionSaveTime = now;
          _scheduleSaveState();
        }

        // Dispara el crossfade antes de que termine la pista
        final crossfadeSec = _settings?.crossfadeSeconds ?? 0.0;
        if (crossfadeSec > 0 &&
            !_isFadingOut &&
            !_isFadingIn &&
            currentDuration.inMilliseconds > (crossfadeSec * 2000).round()) {
          final remainingMs = currentDuration.inMilliseconds - pos.inMilliseconds;
          final fadeMs = (crossfadeSec * 1000).round();
          if (remainingMs > 180 && remainingMs <= fadeMs) {
            final hasNext = _loopMode == LoopMode.one || nextSong != null;
            if (hasNext) {
              unawaited(_runCrossfadeOutAndAdvance(Duration(milliseconds: remainingMs)));
            }
          }
        }
      }
      if (Platform.isAndroid && _showNotificationLyrics) {
        _updateNotificationLyricForPosition(pos);
      }
    });

    if (Platform.isAndroid) {
      _ensureAndroidMediaHandler();
    }

    unawaited(_applyAudioSettings());
    unawaited(_restoreState());
  }

  void _onSettingsChanged() {
    unawaited(_applyAudioSettings());
  }

  Future<void> _applyAudioSettings() async {
    final settings = _settings;
    if (settings == null) return;

    final desiredSkip = settings.skipSilence;
    if (_appliedSkipSilence != desiredSkip) {
      _appliedSkipSilence = desiredSkip;
      if (Platform.isAndroid) {
        try {
          await _player.setSkipSilenceEnabled(desiredSkip);
        } catch (e) {
          debugPrint('Error aplicando skipSilence: $e');
        }
      }
    }

    final desiredNorm = settings.normalizeVolume;
    if (_appliedNormalizeVolume != desiredNorm) {
      _appliedNormalizeVolume = desiredNorm;
      if (Platform.isAndroid && _loudnessEnhancer != null) {
        try {
          await _loudnessEnhancer.setEnabled(desiredNorm);
          if (desiredNorm) {
            await _loudnessEnhancer.setTargetGain(0.3);
          }
        } catch (e) {
          debugPrint('Error aplicando normalizeVolume en Android: $e');
        }
      } else if (!_isFadingOut && !_isFadingIn) {
        try {
          await _player.setVolume(_effectiveTargetVolume);
        } catch (_) {}
      }
    }
  }

  void _cancelActiveFade({bool restoreVolume = false}) {
    final wasFading = _isFadingOut || _isFadingIn;
    _fadeToken++;
    _isFadingOut = false;
    _isFadingIn = false;
    if (restoreVolume && wasFading) {
      unawaited(_player.setVolume(_effectiveTargetVolume).catchError((_) {}));
    }
  }

  Future<void> _runCrossfadeOutAndAdvance(Duration remaining) async {
    if (_isFadingOut) return;
    _isFadingOut = true;
    _isFadingIn = false;
    final token = ++_fadeToken;

    final startVolume = _effectiveTargetVolume;
    final totalMs = remaining.inMilliseconds.clamp(300, 12000);
    const stepMs = 60;
    final steps = max(1, totalMs ~/ stepMs);

    for (int i = 1; i <= steps; i++) {
      await Future.delayed(const Duration(milliseconds: stepMs));
      if (token != _fadeToken || !_player.playing || _isLoadingTrack) {
        if (token == _fadeToken) _isFadingOut = false;
        return;
      }
      final fraction = 1.0 - (i / steps);
      try {
        await _player.setVolume((startVolume * fraction).clamp(0.0, 1.0));
      } catch (_) {}
    }

    if (token != _fadeToken) return;
    _isFadingOut = false;

    if (_loopMode == LoopMode.one && _currentSong != null) {
      _lastKnownPositionMs = 0;
      _lastNotificationLyricIndex = -2;
      await _player.seek(Duration.zero);
      unawaited(_runFadeIn());
    } else {
      await skipToNext(fromAutoComplete: true, fadeIn: true);
    }
  }

  Future<void> _runFadeIn() async {
    final crossfadeSec = _settings?.crossfadeSeconds ?? 0.0;
    if (crossfadeSec <= 0) {
      try {
        await _player.setVolume(_effectiveTargetVolume);
      } catch (_) {}
      return;
    }

    _isFadingIn = true;
    _isFadingOut = false;
    final token = ++_fadeToken;

    final targetVolume = _effectiveTargetVolume;
    final fadeInMs = (crossfadeSec * 500).round().clamp(400, 3000);
    const stepMs = 50;
    final steps = max(1, fadeInMs ~/ stepMs);

    try {
      await _player.setVolume(0.0);
    } catch (_) {}

    for (int i = 1; i <= steps; i++) {
      await Future.delayed(const Duration(milliseconds: stepMs));
      if (token != _fadeToken) return;
      final fraction = i / steps;
      try {
        await _player.setVolume((targetVolume * fraction).clamp(0.0, 1.0));
      } catch (_) {}
    }

    if (token == _fadeToken) {
      _isFadingIn = false;
      try {
        await _player.setVolume(_effectiveTargetVolume);
      } catch (_) {}
    }
  }

  Future<dynamic> _handleNativeLyricsAction(MethodCall call) async {
    if (call.method != 'onAction') return null;
    final action = call.arguments?.toString();
    switch (action) {
      case 'prev':
        await skipToPrevious();
        break;
      case 'play_pause':
        await togglePlayPause();
        break;
      case 'next':
        await skipToNext();
        break;
      case 'close':
        _showNotificationLyrics = false;
        _lastNotificationLyricIndex = -2;
        _lastNotificationIsPlaying = null;
        _syncNotificationState();
        notifyListeners();
        break;
    }
    return null;
  }

  Future<void> _showNativeLyricsNotification({
    required String songHeader,
    required String prevLine,
    required String currentLine,
    required String nextLine,
  }) async {
    if (!Platform.isAndroid) return;
    _lastNotificationIsPlaying = _player.playing;
    try {
      await _lyricsNotifChannel.invokeMethod('showOrUpdate', {
        'songHeader': songHeader,
        'prevLine': prevLine,
        'currentLine': currentLine,
        'nextLine': nextLine,
        'isPlaying': _player.playing,
      });
    } catch (e) {
      debugPrint('Error mostrando notificación de letra: $e');
    }
  }

  Future<void> _hideNativeLyricsNotification() async {
    if (!Platform.isAndroid) return;
    _lastNotificationIsPlaying = null;
    try {
      await _lyricsNotifChannel.invokeMethod('hide');
    } catch (e) {
      debugPrint('Error ocultando notificación de letra: $e');
    }
  }

  Future<void> toggleNotificationLyrics() async {
    _showNotificationLyrics = !_showNotificationLyrics;
    _lastNotificationLyricIndex = -2;

    if (!_showNotificationLyrics) {
      await _hideNativeLyricsNotification();
      _syncNotificationState();
      notifyListeners();
      return;
    }

    final song = _currentSong;
    if (song == null) {
      _showNotificationLyrics = false;
      await _hideNativeLyricsNotification();
      _syncNotificationState();
      notifyListeners();
      return;
    }

    _syncNotificationState();
    notifyListeners();

    if (_notificationLyricsSongId != song.id) {
      await _loadLyricsForNotification(song);
    } else {
      _updateNotificationLyricForPosition(currentPosition, force: true);
    }
  }

  Future<void> _loadLyricsForNotification(Song song) async {
    final service = _lyricsService;
    if (service == null) return;

    final token = ++_lyricsLoadToken;
    _isLoadingNotificationLyrics = true;
    _notificationLyricsSongId = song.id;
    _notificationLyrics = null;
    _lastNotificationLyricIndex = -2;

    if (_showNotificationLyrics && Platform.isAndroid) {
      unawaited(
        _showNativeLyricsNotification(
          songHeader: '${song.title} • ${song.artist}',
          prevLine: '',
          currentLine: 'Buscando letra...',
          nextLine: '',
        ),
      );
    }

    try {
      final data = await service.getLyrics(song);
      if (token != _lyricsLoadToken || _currentSong?.id != song.id) return;
      _notificationLyrics = data;
      _isLoadingNotificationLyrics = false;
      if (_showNotificationLyrics && Platform.isAndroid) {
        _updateNotificationLyricForPosition(currentPosition, force: true);
      }
    } catch (_) {
      if (token != _lyricsLoadToken) return;
      _notificationLyrics = null;
      _isLoadingNotificationLyrics = false;
      if (_showNotificationLyrics && Platform.isAndroid) {
        _updateNotificationLyricForPosition(currentPosition, force: true);
      }
    }
  }

  int _findActiveLyricIndex(List<LyricLine> lines, Duration effectivePos) {
    if (lines.isEmpty) return -1;
    int low = 0;
    int high = lines.length - 1;
    int result = -1;
    while (low <= high) {
      final mid = (low + high) >> 1;
      if (lines[mid].timestamp <= effectivePos) {
        result = mid;
        low = mid + 1;
      } else {
        high = mid - 1;
      }
    }
    return result;
  }

  void _updateNotificationLyricForPosition(Duration position, {bool force = false}) {
    final song = _currentSong;
    if (song == null || !_showNotificationLyrics || !Platform.isAndroid) return;
    if (_isLoadingNotificationLyrics) return;

    final data = _notificationLyrics;
    final header = '${song.title} • ${song.artist}';

    if (data == null || data.isEmpty) {
      if (force || _lastNotificationLyricIndex != -3) {
        _lastNotificationLyricIndex = -3;
        unawaited(
          _showNativeLyricsNotification(
            songHeader: header,
            prevLine: '',
            currentLine: 'Sin letra disponible',
            nextLine: '',
          ),
        );
      }
      return;
    }

    if (data.isInstrumental && !data.hasSynced && !data.hasPlain) {
      if (force || _lastNotificationLyricIndex != -4) {
        _lastNotificationLyricIndex = -4;
        unawaited(
          _showNativeLyricsNotification(
            songHeader: header,
            prevLine: '',
            currentLine: '♪ Instrumental ♪',
            nextLine: '',
          ),
        );
      }
      return;
    }

    if (!data.hasSynced) {
      if (force || _lastNotificationLyricIndex != -5) {
        _lastNotificationLyricIndex = -5;
        final nonEmptyLines = (data.plainLyrics ?? '')
            .split('\n')
            .map((l) => l.trim())
            .where((l) => l.isNotEmpty)
            .toList();
        unawaited(
          _showNativeLyricsNotification(
            songHeader: header,
            prevLine: '',
            currentLine:
                nonEmptyLines.isNotEmpty ? nonEmptyLines[0] : 'Letra sin sincronizar',
            nextLine: nonEmptyLines.length > 1 ? nonEmptyLines[1] : '',
          ),
        );
      }
      return;
    }

    final lines = data.syncedLines;
    final effectivePos = position + Duration(milliseconds: data.offsetMs);
    final activeIndex = _findActiveLyricIndex(lines, effectivePos);

    if (!force &&
        activeIndex == _lastNotificationLyricIndex &&
        _lastNotificationIsPlaying == _player.playing) {
      return;
    }
    _lastNotificationLyricIndex = activeIndex;

    final String prevLine;
    final String currentLine;
    final String nextLine;

    if (activeIndex < 0) {
      prevLine = '';
      currentLine = '♪ ${song.title}';
      nextLine = lines.isNotEmpty ? lines[0].text : '';
    } else {
      prevLine = activeIndex > 0 ? lines[activeIndex - 1].text : '';
      currentLine = lines[activeIndex].text;
      nextLine = (activeIndex + 1 < lines.length) ? lines[activeIndex + 1].text : '';
    }

    unawaited(
      _showNativeLyricsNotification(
        songHeader: header,
        prevLine: prevLine,
        currentLine: currentLine,
        nextLine: nextLine,
      ),
    );
  }

  Future<File> _getStateFile() async {
    if (_stateFile != null) return _stateFile!;
    final dir = await getApplicationSupportDirectory();
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    _stateFile = File(p.join(dir.path, 'playback_state.json'));
    return _stateFile!;
  }

  int get _effectivePositionMs {
    final playerMs = _player.position.inMilliseconds;
    if (playerMs > 0) return playerMs;
    return _lastKnownPositionMs;
  }

  Map<String, dynamic> _buildStateJson() {
    return {
      'currentSongId': _currentSong?.id,
      'contextName': _currentContextName,
      'contextType': _currentContextType.name,
      'contextId': _currentContextId,
      'positionMs': _effectivePositionMs,
      'durationMs': currentDuration.inMilliseconds,
      'volume': _currentVolume,
      'isShuffle': _isShuffle,
      'loopMode': _loopMode.name,
      'priorityQueueIds': _priorityQueue.map((s) => s.id).toList(),
      'upNextIds': _upNextContext.map((s) => s.id).toList(),
      'originalContextIds': _originalContext.map((s) => s.id).toList(),
    };
  }

  void _scheduleSaveState({Duration delay = const Duration(milliseconds: 300)}) {
    if (_isRestoring) return;
    _saveDebounceTimer?.cancel();
    _saveDebounceTimer = Timer(delay, () {
      saveStateNow();
    });
  }

  void _saveStateAtomicSync() {
    if (_isRestoring || _stateFile == null) return;
    try {
      final jsonStr = jsonEncode(_buildStateJson());
      if (jsonStr == _lastSavedJson) return;

      final tmpFile = File('${_stateFile!.path}.tmp');
      tmpFile.writeAsStringSync(jsonStr, flush: true);
      try {
        tmpFile.renameSync(_stateFile!.path);
      } catch (_) {
        _stateFile!.writeAsStringSync(jsonStr, flush: true);
        if (tmpFile.existsSync()) {
          try {
            tmpFile.deleteSync();
          } catch (_) {}
        }
      }
      _lastSavedJson = jsonStr;
    } catch (e) {
      debugPrint('Error guardando estado de reproducción: $e');
    }
  }

  Future<void> saveStateNow() async {
    if (_isRestoring) return;
    _saveDebounceTimer?.cancel();
    if (_stateFile != null) {
      _saveStateAtomicSync();
      return;
    }
    try {
      await _getStateFile();
      _saveStateAtomicSync();
    } catch (e) {
      debugPrint('Error inicializando archivo de estado: $e');
    }
  }

  Future<void> _restoreState() async {
    final restoreToken = _loadToken;
    try {
      if (_settings != null && !_settings.isLoaded) {
        final completer = Completer<void>();
        void listener() {
          if (_settings.isLoaded && !completer.isCompleted) {
            completer.complete();
          }
        }
        _settings.addListener(listener);
        await completer.future.timeout(
          const Duration(seconds: 2),
          onTimeout: () {},
        );
        _settings.removeListener(listener);
      }

      await _applyAudioSettings();

      if (_settings != null && !_settings.rememberLastSession) {
        return;
      }

      final file = await _getStateFile();
      File? sourceFile;
      if (file.existsSync() && file.lengthSync() > 2) {
        sourceFile = file;
      } else {
        final tmpFile = File('${file.path}.tmp');
        if (tmpFile.existsSync() && tmpFile.lengthSync() > 2) {
          sourceFile = tmpFile;
        }
      }
      if (sourceFile == null) return;

      final raw = sourceFile.readAsStringSync();
      if (raw.trim().isEmpty) return;

      final data = jsonDecode(raw) as Map<String, dynamic>;
      _lastSavedJson = raw;

      final savedContextName = data['contextName'] as String?;
      if (savedContextName != null && savedContextName.trim().isNotEmpty) {
        _currentContextName = savedContextName;
      }

      final savedContextType = data['contextType']?.toString();
      _currentContextType = PlaybackContextType.values.firstWhere(
        (t) => t.name == savedContextType,
        orElse: () => PlaybackContextType.library,
      );
      _currentContextId = data['contextId']?.toString();

      final savedVolume = (data['volume'] as num?)?.toDouble();
      if (savedVolume != null) {
        _currentVolume = savedVolume.clamp(0.0, 1.0);
        await _player.setVolume(_effectiveTargetVolume);
      }

      _isShuffle = data['isShuffle'] == true;
      final loopName = data['loopMode'] as String?;
      _loopMode = LoopMode.values.firstWhere(
        (m) => m.name == loopName,
        orElse: () => LoopMode.off,
      );

      final db = _db;
      if (db == null) return;

      final allSongs = await db.watchAllSongs().first;
      if (restoreToken != _loadToken) return;

      final songMap = <String, Song>{};
      for (final s in allSongs) {
        if (s.localFilePath != null && s.status == 'LOCAL' && File(s.localFilePath!).existsSync()) {
          songMap[s.id] = s;
        }
      }

      List<Song> resolveList(dynamic rawIds) {
        if (rawIds is! List) return [];
        final list = <Song>[];
        for (final id in rawIds) {
          final song = songMap[id.toString()];
          if (song != null) list.add(song);
        }
        return list;
      }

      _priorityQueue
        ..clear()
        ..addAll(resolveList(data['priorityQueueIds']));
      _upNextContext = resolveList(data['upNextIds']);
      _originalContext = resolveList(data['originalContextIds']);

      final currentSongId = data['currentSongId'] as String?;
      final savedPositionMs = (data['positionMs'] as num?)?.toInt() ?? 0;
      final savedDurationMs = (data['durationMs'] as num?)?.toInt() ?? 0;
      final restoredSong = currentSongId != null ? songMap[currentSongId] : null;

      if (restoredSong != null && restoredSong.localFilePath != null) {
        final fileObj = File(restoredSong.localFilePath!);
        if (Platform.isWindows && await _isWebmDisguisedAsM4a(fileObj)) {
          return;
        }
        if (restoreToken != _loadToken) return;

        _isLoadingTrack = true;
        _currentSong = restoredSong;
        _lastKnownPositionMs = max(0, savedPositionMs);
        _restoredDuration = savedDurationMs > 0
            ? Duration(milliseconds: savedDurationMs)
            : (restoredSong.durationSeconds > 0
                ? Duration(seconds: restoredSong.durationSeconds)
                : Duration.zero);
        notifyListeners();

        final safeInitialPos = Duration(milliseconds: _lastKnownPositionMs);
        final loadedDuration = await _player.setAudioSource(
          AudioSource.file(restoredSong.localFilePath!),
          initialPosition: safeInitialPos,
          preload: true,
        );
        if (restoreToken != _loadToken) return;

        if (loadedDuration != null && loadedDuration > Duration.zero) {
          _restoredDuration = loadedDuration;
          if (safeInitialPos > loadedDuration) {
            _lastKnownPositionMs = 0;
            await _player.seek(Duration.zero);
          } else if (safeInitialPos > Duration.zero &&
              (_player.position.inMilliseconds - safeInitialPos.inMilliseconds).abs() > 800) {
            await _player.seek(safeInitialPos);
          }
        } else if (safeInitialPos > Duration.zero) {
          await _player.seek(safeInitialPos);
        }

        if (Platform.isAndroid) {
          final handler = await _ensureAndroidMediaHandler();
          if (restoreToken == _loadToken) {
            handler?.updateSong(restoredSong, durationOverride: currentDuration);
            _syncNotificationState();
          }
        }

        _lastProcessingState = _player.processingState;
        _isLoadingTrack = false;
      }
    } catch (e) {
      debugPrint('Error restaurando estado de reproducción: $e');
    } finally {
      _isLoadingTrack = false;
      _isRestoring = false;
      notifyListeners();
    }
  }

  Future<bool> _isWebmDisguisedAsM4a(File file) async {
    if (!file.path.toLowerCase().endsWith('.m4a')) return false;
    try {
      final header = await file.openRead(0, 4).expand((chunk) => chunk).toList();
      return header.length >= 4 &&
          header[0] == 0x1A &&
          header[1] == 0x45 &&
          header[2] == 0xDF &&
          header[3] == 0xA3;
    } catch (_) {
      return false;
    }
  }

  Future<_MusicAudioHandler?> _ensureAndroidMediaHandler() async {
    if (!Platform.isAndroid) return null;
    if (_androidHandler != null) return _androidHandler;

    try {
      _androidHandlerFuture ??= AudioService.init(
        builder: () => _MusicAudioHandler(this),
        config: const AudioServiceConfig(
          androidNotificationChannelId: 'com.mimusica.app.channel.audio',
          androidNotificationChannelName: 'Reproducción de música',
          androidNotificationOngoing: false,
          androidStopForegroundOnPause: true,
          androidNotificationIcon: 'mipmap/ic_launcher',
        ),
      );
      _androidHandler = await _androidHandlerFuture;
      _androidHandler?.attachService(this);
      return _androidHandler;
    } catch (e) {
      debugPrint('Error inicializando audio_service en Android: $e');
      return null;
    }
  }

  void _syncNotificationState() {
    _androidHandler?.syncPlaybackState();
  }

  Future<void> _handleTrackCompleted() async {
    if (_isLoadingTrack || _currentTrackFailed) return;
    if (_loopMode == LoopMode.one && _currentSong != null) {
      _lastKnownPositionMs = 0;
      _lastNotificationLyricIndex = -2;
      await _player.seek(Duration.zero);
      unawaited(
        _player.play().catchError((Object e) {
          debugPrint('Error al repetir pista: $e');
        }),
      );
    } else {
      await skipToNext(fromAutoComplete: true);
    }
  }

  Future<void> stopAndRelease() async {
    _cancelActiveFade(restoreVolume: true);
    _loadToken++;
    _isLoadingTrack = false;
    _currentTrackFailed = false;
    _lastKnownPositionMs = 0;
    _restoredDuration = Duration.zero;
    _showNotificationLyrics = false;
    _notificationLyrics = null;
    _notificationLyricsSongId = null;
    _lastNotificationLyricIndex = -2;
    await _hideNativeLyricsNotification();
    try {
      await _player.stop();
    } catch (_) {}
    _syncNotificationState();
    _scheduleSaveState();
    notifyListeners();
  }

  Future<void> stopForAppExit() async {
    _cancelActiveFade();
    if (_player.position.inMilliseconds > 0) {
      _lastKnownPositionMs = _player.position.inMilliseconds;
    }
    await saveStateNow();
    _loadToken++;
    _isLoadingTrack = false;
    _showNotificationLyrics = false;
    await _hideNativeLyricsNotification();
    try {
      await _player.pause();
      await _player.stop();
    } catch (_) {}
    _androidHandler?.markStopped();
    notifyListeners();
  }

  Future<void> removeSongById(String songId) async {
    _priorityQueue.removeWhere((s) => s.id == songId);
    _upNextContext.removeWhere((s) => s.id == songId);
    _originalContext.removeWhere((s) => s.id == songId);
    _history.removeWhere((s) => s.id == songId);

    if (_currentSong?.id == songId) {
      _currentSong = null;
      await stopAndRelease();
    } else {
      _scheduleSaveState();
      notifyListeners();
    }
  }

  Future<void> playSong(
    Song song, {
    List<Song>? currentQueue,
    String? contextName,
    PlaybackContextType? contextType,
    String? contextId,
  }) async {
    if (song.localFilePath == null || !File(song.localFilePath!).existsSync()) {
      return;
    }

    _cancelActiveFade(restoreVolume: true);
    _isRestoring = false;
    if (contextName != null && contextName.trim().isNotEmpty) {
      _currentContextName = contextName.trim();
    }
    if (contextType != null) {
      _currentContextType = contextType;
      _currentContextId = contextId;
    }

    if (_currentSong != null && _currentSong!.id != song.id) {
      _pushHistory(_currentSong!);
    }

    if (currentQueue != null) {
      _originalContext = currentQueue
          .where((s) => s.localFilePath != null && s.status == 'LOCAL')
          .toList();
      _rebuildUpNextFrom(song);
    } else if (_originalContext.isEmpty) {
      _originalContext = [song];
      _upNextContext = [];
    }

    await _loadAndPlayInternal(song);
  }

  void _rebuildUpNextFrom(Song anchor) {
    if (_originalContext.isEmpty) {
      _upNextContext = [];
      return;
    }

    if (_isShuffle) {
      final others = _originalContext.where((s) => s.id != anchor.id).toList();
      others.shuffle(Random());
      _upNextContext = others;
    } else {
      final idx = _originalContext.indexWhere((s) => s.id == anchor.id);
      if (idx == -1) {
        _upNextContext = List<Song>.from(_originalContext);
      } else {
        _upNextContext = _originalContext.sublist(idx + 1);
      }
    }
  }

  void _pushHistory(Song song) {
    _history.add(song);
    if (_history.length > 100) {
      _history.removeAt(0);
    }
  }

  Future<void> _loadAndPlayInternal(Song song, {bool fadeIn = false}) async {
    _cancelActiveFade();
    final token = ++_loadToken;
    _isLoadingTrack = true;
    _currentTrackFailed = false;
    _currentSong = song;
    _lastKnownPositionMs = 0;
    _notificationLyrics = null;
    _notificationLyricsSongId = null;
    _lastNotificationLyricIndex = -2;
    _restoredDuration =
        song.durationSeconds > 0 ? Duration(seconds: song.durationSeconds) : Duration.zero;
    notifyListeners();

    if (_db != null) {
      unawaited(_db.markSongPlayed(song.id));
    }

    if (Platform.isAndroid) {
      final handler = await _ensureAndroidMediaHandler();
      if (token != _loadToken) return;
      handler?.updateSong(song);
      if (_showNotificationLyrics) {
        unawaited(_loadLyricsForNotification(song));
      }
    }

    try {
      await _player.stop();
      if (token != _loadToken) return;

      final path = song.localFilePath;
      if (path == null) {
        throw Exception('Ruta de archivo vacía');
      }

      final file = File(path);
      if (!await file.exists() || await file.length() < 1024) {
        throw Exception('Archivo inexistente o vacío');
      }

      if (Platform.isWindows && await _isWebmDisguisedAsM4a(file)) {
        throw Exception('Archivo WebM guardado con extensión .m4a (incompatible en Windows)');
      }

      final loadedDuration = await _player.setAudioSource(
        AudioSource.file(path),
        preload: true,
      );
      if (token != _loadToken) return;

      if (loadedDuration == Duration.zero) {
        throw Exception('El archivo devolvió duración 0:00');
      }

      if (loadedDuration != null && loadedDuration > Duration.zero) {
        _restoredDuration = loadedDuration;
      }

      if (Platform.isAndroid && loadedDuration != null) {
        _androidHandler?.updateSong(song, durationOverride: loadedDuration);
      }

      final shouldFadeIn = fadeIn && ((_settings?.crossfadeSeconds ?? 0.0) > 0);
      await _player.setVolume(shouldFadeIn ? 0.0 : _effectiveTargetVolume);

      _lastProcessingState = _player.processingState;
      _isLoadingTrack = false;

      unawaited(
        _player.play().catchError((Object e) {
          debugPrint('Error en play() para ${song.title}: $e');
        }),
      );

      if (shouldFadeIn) {
        unawaited(_runFadeIn());
      }
    } catch (e) {
      debugPrint('Error reproduciendo ${song.title}: $e');
      _settings?.addLog('Reproductor', 'Error reproduciendo "${song.title}": $e');
      if (token == _loadToken) {
        _currentTrackFailed = true;
        _isLoadingTrack = false;
        try {
          await _player.stop();
        } catch (_) {}
        _errorController.add(
          'Archivo dañado o incompatible: "${song.title}". Pulsa ⋮ > "Re-descargar archivo" para repararlo.',
        );
      }
    } finally {
      if (token == _loadToken) {
        _lastProcessingState = _player.processingState;
        _isLoadingTrack = false;
        _syncNotificationState();
        unawaited(saveStateNow());
        notifyListeners();
      }
    }
  }

  bool addToQueue(Song song) {
    if (song.localFilePath == null || song.status != 'LOCAL') {
      return false;
    }
    _priorityQueue.add(song);
    unawaited(saveStateNow());
    notifyListeners();
    return true;
  }

  int addSongsToQueue(List<Song> songs) {
    final localSongs =
        songs.where((s) => s.localFilePath != null && s.status == 'LOCAL').toList();
    if (localSongs.isEmpty) return 0;
    _priorityQueue.addAll(localSongs);
    unawaited(saveStateNow());
    notifyListeners();
    return localSongs.length;
  }

  void removeFromPriorityQueue(int index) {
    if (index < 0 || index >= _priorityQueue.length) return;
    _priorityQueue.removeAt(index);
    unawaited(saveStateNow());
    notifyListeners();
  }

  void reorderPriorityQueue(int oldIndex, int newIndex) {
    if (oldIndex < 0 || oldIndex >= _priorityQueue.length) return;
    if (newIndex > oldIndex) newIndex -= 1;
    final item = _priorityQueue.removeAt(oldIndex);
    _priorityQueue.insert(newIndex.clamp(0, _priorityQueue.length), item);
    unawaited(saveStateNow());
    notifyListeners();
  }

  void clearPriorityQueue() {
    if (_priorityQueue.isEmpty) return;
    _priorityQueue.clear();
    unawaited(saveStateNow());
    notifyListeners();
  }

  void removeFromUpNext(int index) {
    if (index < 0 || index >= _upNextContext.length) return;
    _upNextContext.removeAt(index);
    unawaited(saveStateNow());
    notifyListeners();
  }

  Future<void> playFromPriorityQueue(int index) async {
    if (index < 0 || index >= _priorityQueue.length) return;
    _cancelActiveFade(restoreVolume: true);
    _isRestoring = false;
    if (_currentSong != null) {
      _pushHistory(_currentSong!);
    }
    final selected = _priorityQueue.removeAt(index);
    await _loadAndPlayInternal(selected);
  }

  Future<void> playFromUpNext(int index) async {
    if (index < 0 || index >= _upNextContext.length) return;
    _cancelActiveFade(restoreVolume: true);
    _isRestoring = false;
    if (_currentSong != null) {
      _pushHistory(_currentSong!);
    }
    final selected = _upNextContext[index];
    _upNextContext = _upNextContext.sublist(index + 1);
    await _loadAndPlayInternal(selected);
  }

  Future<void> play() async {
    if (_currentTrackFailed && _currentSong != null) {
      await _loadAndPlayInternal(_currentSong!);
      return;
    }
    if (_currentSong == null && _priorityQueue.isNotEmpty) {
      await playFromPriorityQueue(0);
      return;
    }
    _cancelActiveFade(restoreVolume: true);
    if (Platform.isAndroid && _currentSong != null) {
      final handler = await _ensureAndroidMediaHandler();
      handler?.updateSong(_currentSong!, durationOverride: currentDuration);
    }
    unawaited(
      _player.play().catchError((Object e) {
        debugPrint('Error en play(): $e');
      }),
    );
    _syncNotificationState();
    unawaited(saveStateNow());
    notifyListeners();
  }

  Future<void> pause() async {
    _cancelActiveFade(restoreVolume: true);
    if (_player.position.inMilliseconds > 0) {
      _lastKnownPositionMs = _player.position.inMilliseconds;
    }
    await _player.pause();
    _syncNotificationState();
    unawaited(saveStateNow());
    notifyListeners();
  }

  Future<void> togglePlayPause() async {
    if (_currentTrackFailed && _currentSong != null) {
      await _loadAndPlayInternal(_currentSong!);
      return;
    }
    if (_player.playing) {
      await pause();
    } else {
      await play();
    }
  }

  Future<void> skipToNext({bool fromAutoComplete = false, bool fadeIn = false}) async {
    _cancelActiveFade(restoreVolume: !fadeIn);
    if (_currentSong != null) {
      _pushHistory(_currentSong!);
    }

    if (_priorityQueue.isNotEmpty) {
      final nextSong = _priorityQueue.removeAt(0);
      await _loadAndPlayInternal(nextSong, fadeIn: fadeIn);
      return;
    }

    if (_upNextContext.isNotEmpty) {
      final nextSong = _upNextContext.removeAt(0);
      await _loadAndPlayInternal(nextSong, fadeIn: fadeIn);
      return;
    }

    final bool autoRepeat = _loopMode == LoopMode.all ||
        (_settings?.queueEndBehavior == QueueEndBehavior.repeatAll);
    if (_originalContext.isNotEmpty && (autoRepeat || !fromAutoComplete)) {
      final pool = List<Song>.from(_originalContext);
      if (_isShuffle) {
        pool.shuffle(Random());
      }
      final nextSong = pool.removeAt(0);
      _upNextContext = pool;
      await _loadAndPlayInternal(nextSong, fadeIn: fadeIn);
      return;
    }

    _lastKnownPositionMs = 0;
    await _player.pause();
    await _player.seek(Duration.zero);
    await _player.setVolume(_effectiveTargetVolume);
    _syncNotificationState();
    unawaited(saveStateNow());
    notifyListeners();
  }

  Future<void> skipToPrevious() async {
    _cancelActiveFade(restoreVolume: true);
    if (!_currentTrackFailed && currentPosition.inSeconds > 3) {
      await seek(Duration.zero);
      return;
    }

    if (_history.isNotEmpty) {
      if (_currentSong != null) {
        _upNextContext.insert(0, _currentSong!);
      }
      final prev = _history.removeLast();
      await _loadAndPlayInternal(prev);
      return;
    }

    if (_originalContext.isNotEmpty && _currentSong != null) {
      final idx = _originalContext.indexWhere((s) => s.id == _currentSong!.id);
      if (idx > 0) {
        final prev = _originalContext[idx - 1];
        _rebuildUpNextFrom(prev);
        await _loadAndPlayInternal(prev);
        return;
      }
    }

    await seek(Duration.zero);
  }

  void toggleShuffle() {
    _isShuffle = !_isShuffle;
    if (_currentSong != null && _originalContext.isNotEmpty) {
      _rebuildUpNextFrom(_currentSong!);
    }
    unawaited(saveStateNow());
    notifyListeners();
  }

  void cycleLoopMode() {
    switch (_loopMode) {
      case LoopMode.off:
        _loopMode = LoopMode.all;
        break;
      case LoopMode.all:
        _loopMode = LoopMode.one;
        break;
      case LoopMode.one:
        _loopMode = LoopMode.off;
        break;
    }
    unawaited(saveStateNow());
    notifyListeners();
  }

  Future<void> seek(Duration position) async {
    if (_currentTrackFailed) return;
    _cancelActiveFade(restoreVolume: true);
    _lastKnownPositionMs = max(0, position.inMilliseconds);
    await _player.seek(position);
    if (Platform.isAndroid && _showNotificationLyrics) {
      _updateNotificationLyricForPosition(position, force: true);
    }
    _syncNotificationState();
    unawaited(saveStateNow());
    notifyListeners();
  }

  Future<void> setVolume(double volume) async {
    _cancelActiveFade();
    _currentVolume = volume.clamp(0.0, 1.0);
    await _player.setVolume(_effectiveTargetVolume);
    _scheduleSaveState(delay: const Duration(milliseconds: 200));
    notifyListeners();
  }

  @override
  void dispose() {
    _settings?.removeListener(_onSettingsChanged);
    _cancelActiveFade();
    if (Platform.isAndroid) {
      _lyricsNotifChannel.setMethodCallHandler(null);
      unawaited(_hideNativeLyricsNotification());
    }
    _saveDebounceTimer?.cancel();
    _saveStateAtomicSync();
    _playerStateSub.cancel();
    _playbackEventSub.cancel();
    _durationSub.cancel();
    _positionSub.cancel();
    _errorController.close();
    _player.dispose();
    super.dispose();
  }
}

class _MusicAudioHandler extends BaseAudioHandler with SeekHandler {
  static const String _actionToggleLyrics = 'toggle_lyrics';
  AudioPlayerService _service;

  _MusicAudioHandler(this._service);

  void attachService(AudioPlayerService service) {
    _service = service;
  }

  void updateSong(Song song, {Duration? durationOverride}) {
    final duration = durationOverride ??
        (song.durationSeconds > 0 ? Duration(seconds: song.durationSeconds) : null);

    mediaItem.add(
      MediaItem(
        id: song.id,
        title: song.title,
        artist: song.artist,
        album: song.album,
        duration: duration,
        artUri: (song.coverUrl != null && song.coverUrl!.isNotEmpty)
            ? Uri.tryParse(song.coverUrl!)
            : null,
      ),
    );
  }

  void markStopped() {
    playbackState.add(
      playbackState.value.copyWith(
        controls: const [],
        processingState: AudioProcessingState.idle,
        playing: false,
      ),
    );
  }

  void syncPlaybackState() {
    final player = _service.player;
    final playing = player.playing;

    final processingState = const {
      ProcessingState.idle: AudioProcessingState.idle,
      ProcessingState.loading: AudioProcessingState.loading,
      ProcessingState.buffering: AudioProcessingState.buffering,
      ProcessingState.ready: AudioProcessingState.ready,
      ProcessingState.completed: AudioProcessingState.completed,
    }[player.processingState] ?? AudioProcessingState.idle;

    playbackState.add(
      playbackState.value.copyWith(
        controls: [
          MediaControl.skipToPrevious,
          if (playing) MediaControl.pause else MediaControl.play,
          MediaControl.skipToNext,
          MediaControl.custom(
            androidIcon: _service.showNotificationLyrics
                ? 'drawable/ic_lyrics_on'
                : 'drawable/ic_lyrics_off',
            label: 'Letra',
            name: _actionToggleLyrics,
          ),
        ],
        systemActions: const {
          MediaAction.seek,
          MediaAction.seekForward,
          MediaAction.seekBackward,
        },
        androidCompactActionIndices: const [0, 1, 2],
        processingState: processingState,
        playing: playing,
        updatePosition: _service.currentPosition,
        bufferedPosition: player.bufferedPosition,
        speed: player.speed,
      ),
    );
  }

  @override
  Future<dynamic> customAction(String name, [Map<String, dynamic>? extras]) async {
    if (name == _actionToggleLyrics) {
      await _service.toggleNotificationLyrics();
      return null;
    }
    return super.customAction(name, extras);
  }

  @override
  Future<void> onTaskRemoved() async {
    await _service.stopForAppExit();
    await super.stop();
  }

  @override
  Future<void> play() => _service.play();

  @override
  Future<void> pause() => _service.pause();

  @override
  Future<void> skipToNext() => _service.skipToNext();

  @override
  Future<void> skipToPrevious() => _service.skipToPrevious();

  @override
  Future<void> seek(Duration position) => _service.seek(position);

  @override
  Future<void> stop() async {
    await _service.stopForAppExit();
    await super.stop();
  }
}