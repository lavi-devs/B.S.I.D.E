import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';
import 'audio_player_service.dart';

class SleepTimerService extends ChangeNotifier {
  final AudioPlayerService _audioService;

  Timer? _countdownTimer;
  StreamSubscription<PlayerState>? _playerStateSub;
  DateTime? _endTime;
  Duration? _remaining;
  bool _stopAtEndOfTrack = false;
  String? _targetTrackId;

  SleepTimerService(this._audioService) {
    _audioService.addListener(_onAudioServiceChanged);
    _playerStateSub = _audioService.player.playerStateStream.listen(_onPlayerStateChanged);
  }

  bool get isActive => _endTime != null || _stopAtEndOfTrack;
  bool get stopAtEndOfTrack => _stopAtEndOfTrack;
  Duration? get remaining => _remaining;

  String get shortLabel {
    if (_stopAtEndOfTrack) return 'Fin';
    final rem = _remaining;
    if (rem == null) return '';
    final totalSec = rem.inSeconds;
    if (totalSec >= 3600) {
      final h = totalSec ~/ 3600;
      final m = (totalSec % 3600) ~/ 60;
      return '${h}h ${m.toString().padLeft(2, '0')}m';
    }
    final m = totalSec ~/ 60;
    final s = (totalSec % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  void startTimer(Duration duration) {
    if (duration <= Duration.zero) {
      cancelTimer();
      return;
    }
    _clearInternal();
    _endTime = DateTime.now().add(duration);
    _remaining = duration;

    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      final end = _endTime;
      if (end == null) return;
      final diff = end.difference(DateTime.now());
      if (diff <= Duration.zero) {
        _triggerSleep();
      } else {
        _remaining = diff;
        notifyListeners();
      }
    });

    notifyListeners();
  }

  void startEndOfTrack() {
    final currentId = _audioService.currentSong?.id;
    if (currentId == null) return;
    _clearInternal();
    _stopAtEndOfTrack = true;
    _targetTrackId = currentId;
    notifyListeners();
  }

  void cancelTimer() {
    if (!isActive) return;
    _clearInternal();
    notifyListeners();
  }

  void _onAudioServiceChanged() {
    if (!_stopAtEndOfTrack) return;
    final currentId = _audioService.currentSong?.id;
    if (_targetTrackId != null && currentId != _targetTrackId) {
      _triggerSleep();
    }
  }

  void _onPlayerStateChanged(PlayerState state) {
    if (!_stopAtEndOfTrack) return;
    if (state.processingState == ProcessingState.completed) {
      _triggerSleep();
    }
  }

  Future<void> _triggerSleep() async {
    _clearInternal();
    notifyListeners();
    if (_audioService.isPlaying) {
      await _audioService.togglePlayPause();
    }
  }

  void _clearInternal() {
    _countdownTimer?.cancel();
    _countdownTimer = null;
    _endTime = null;
    _remaining = null;
    _stopAtEndOfTrack = false;
    _targetTrackId = null;
  }

  @override
  void dispose() {
    _clearInternal();
    _audioService.removeListener(_onAudioServiceChanged);
    _playerStateSub?.cancel();
    super.dispose();
  }
}