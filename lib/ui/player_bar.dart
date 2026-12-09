import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart';
import '../data/database.dart';
import '../services/app_localizations.dart';
import '../state/providers.dart';
import 'cover_widgets.dart';
import 'marquee_text.dart';
import 'mobile_now_playing_screen.dart';
import 'queue_sheet.dart';

class PlayerBar extends ConsumerWidget {
  final bool isLyricsOpen;
  final VoidCallback? onToggleLyrics;
  final VoidCallback? onOpenContext;

  const PlayerBar({
    super.key,
    this.isLyricsOpen = false,
    this.onToggleLyrics,
    this.onOpenContext,
  });

  String _formatDuration(Duration? d) {
    if (d == null) return '0:00';
    final minutes = d.inMinutes;
    final seconds = (d.inSeconds % 60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(playerStateStreamProvider);
    final audioService = ref.watch(audioPlayerProvider);
    final settings = ref.watch(appSettingsProvider);
    final allSongs = ref.watch(songsStreamProvider).value ?? const <Song>[];
    final accent = Theme.of(context).colorScheme.primary;

    Song? resolveLiveSong(Song? raw) {
      if (raw == null) return null;
      for (final s in allSongs) {
        if (s.id == raw.id) return s;
      }
      return raw;
    }

    return ListenableBuilder(
      listenable: Listenable.merge([audioService, settings]),
      builder: (context, _) {
        final song = resolveLiveSong(audioService.currentSong);
        final lang = settings.language;

        return LayoutBuilder(
          builder: (context, constraints) {
            final isMobile = Platform.isAndroid || constraints.maxWidth < 850;

            if (isMobile) {
              return _MobileFloatingMiniPlayer(
                song: song,
                isLyricsOpen: isLyricsOpen,
                onToggleLyrics: onToggleLyrics,
                onOpenContext: onOpenContext,
              );
            }

            // Diseño de escritorio
            return Container(
              height: 90,
              padding: const EdgeInsets.symmetric(horizontal: 20),
              decoration: const BoxDecoration(
                color: Color(0xFF181818),
                border: Border(top: BorderSide(color: Color(0xFF282828), width: 1)),
              ),
              child: Row(
                children: [
                  Expanded(
                    flex: 3,
                    child: song == null
                        ? Text(
                            AppStrings.t(lang, 'select_song'),
                            style: const TextStyle(color: Colors.grey),
                          )
                        : Row(
                            children: [
                              SongCoverWidget(
                                song: song,
                                size: 56,
                                borderRadius: 6,
                              ),
                              const SizedBox(width: 14),
                              Expanded(
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      song.title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 14,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      song.artist,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(color: Colors.grey, fontSize: 12),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                  ),
                  Expanded(
                    flex: 5,
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            IconButton(
                              tooltip: AppStrings.t(lang, 'shuffle'),
                              icon: Icon(
                                Icons.shuffle,
                                size: 22,
                                color: audioService.isShuffle ? accent : Colors.grey,
                              ),
                              onPressed: () => audioService.toggleShuffle(),
                            ),
                            const SizedBox(width: 8),
                            IconButton(
                              tooltip: AppStrings.t(lang, 'previous'),
                              icon: const Icon(Icons.skip_previous, size: 28),
                              onPressed: song == null ? null : () => audioService.skipToPrevious(),
                            ),
                            const SizedBox(width: 8),
                            IconButton(
                              tooltip: audioService.isPlaying
                                  ? AppStrings.t(lang, 'pause')
                                  : AppStrings.t(lang, 'play'),
                              icon: Icon(
                                audioService.isPlaying
                                    ? Icons.pause_circle_filled
                                    : Icons.play_circle_filled,
                                size: 42,
                                color: accent,
                              ),
                              onPressed: song == null ? null : () => audioService.togglePlayPause(),
                            ),
                            const SizedBox(width: 8),
                            IconButton(
                              tooltip: AppStrings.t(lang, 'next'),
                              icon: const Icon(Icons.skip_next, size: 28),
                              onPressed: song == null ? null : () => audioService.skipToNext(),
                            ),
                            const SizedBox(width: 8),
                            IconButton(
                              tooltip: audioService.loopMode == LoopMode.one
                                  ? AppStrings.t(lang, 'repeat_one')
                                  : audioService.loopMode == LoopMode.all
                                      ? AppStrings.t(lang, 'repeat_all')
                                      : AppStrings.t(lang, 'repeat_off'),
                              icon: Icon(
                                audioService.loopMode == LoopMode.one
                                    ? Icons.repeat_one
                                    : Icons.repeat,
                                size: 22,
                                color: audioService.loopMode != LoopMode.off
                                    ? accent
                                    : Colors.grey,
                              ),
                              onPressed: () => audioService.cycleLoopMode(),
                            ),
                          ],
                        ),
                        StreamBuilder<Duration>(
                          stream: audioService.player.positionStream,
                          builder: (context, snapshot) {
                            final streamPos = snapshot.data;
                            final position = (streamPos != null &&
                                    (streamPos > Duration.zero || audioService.isPlaying))
                                ? streamPos
                                : audioService.currentPosition;
                            final duration = audioService.currentDuration;
                            final maxSeconds =
                                duration.inSeconds > 0 ? duration.inSeconds.toDouble() : 1.0;
                            final currentSeconds =
                                position.inSeconds.toDouble().clamp(0.0, maxSeconds).toDouble();

                            return Row(
                              children: [
                                Text(
                                  _formatDuration(position),
                                  style: const TextStyle(fontSize: 11, color: Colors.grey),
                                ),
                                Expanded(
                                  child: SliderTheme(
                                    data: SliderTheme.of(context).copyWith(
                                      trackHeight: 3,
                                      thumbShape:
                                          const RoundSliderThumbShape(enabledThumbRadius: 6),
                                      overlayShape:
                                          const RoundSliderOverlayShape(overlayRadius: 12),
                                    ),
                                    child: Slider(
                                      activeColor: accent,
                                      inactiveColor: Colors.grey[800],
                                      value: currentSeconds,
                                      max: maxSeconds,
                                      onChanged: song == null
                                          ? null
                                          : (val) =>
                                              audioService.seek(Duration(seconds: val.toInt())),
                                    ),
                                  ),
                                ),
                                Text(
                                  _formatDuration(duration),
                                  style: const TextStyle(fontSize: 11, color: Colors.grey),
                                ),
                              ],
                            );
                          },
                        ),
                      ],
                    ),
                  ),

                  // 3. Botón de Letra + Botón de Cola + Control de volumen
                  Expanded(
                    flex: 3,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        if (onToggleLyrics != null)
                          IconButton(
                            tooltip: AppStrings.t(lang, 'lyrics'),
                            onPressed: song == null ? null : onToggleLyrics,
                            icon: Icon(
                              isLyricsOpen ? Icons.lyrics : Icons.lyrics_outlined,
                              size: 21,
                              color: isLyricsOpen
                                  ? accent
                                  : (song == null ? Colors.grey[700] : Colors.grey),
                            ),
                          ),
                        if (Platform.isWindows || Platform.isLinux || Platform.isMacOS)
                          Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: IconButton(
                              tooltip: AppStrings.t(lang, 'play_queue'),
                              onPressed: () => showQueueView(context),
                              icon: Badge(
                                isLabelVisible: audioService.priorityQueue.isNotEmpty,
                                backgroundColor: accent,
                                textColor: Colors.black,
                                label: Text('${audioService.priorityQueue.length}'),
                                child: Icon(
                                  Icons.queue_music,
                                  size: 22,
                                  color: audioService.priorityQueue.isNotEmpty
                                      ? accent
                                      : Colors.grey,
                                ),
                              ),
                            ),
                          ),
                        const Icon(Icons.volume_up, size: 20, color: Colors.grey),
                        Flexible(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 110),
                            child: StreamBuilder<double>(
                              stream: audioService.player.volumeStream,
                              builder: (context, snapshot) {
                                final volume = snapshot.data ?? 1.0;
                                return Slider(
                                  activeColor: Colors.white,
                                  inactiveColor: Colors.grey[800],
                                  value: volume,
                                  min: 0.0,
                                  max: 1.0,
                                  onChanged: (val) => audioService.setVolume(val),
                                );
                              },
                            ),
                          ),
                        ),
                      ],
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

class _MobileFloatingMiniPlayer extends ConsumerStatefulWidget {
  final Song? song;
  final bool isLyricsOpen;
  final VoidCallback? onToggleLyrics;
  final VoidCallback? onOpenContext;

  const _MobileFloatingMiniPlayer({
    required this.song,
    required this.isLyricsOpen,
    this.onToggleLyrics,
    this.onOpenContext,
  });

  @override
  ConsumerState<_MobileFloatingMiniPlayer> createState() => _MobileFloatingMiniPlayerState();
}

class _MobileFloatingMiniPlayerState extends ConsumerState<_MobileFloatingMiniPlayer> {
  final GlobalKey _barKey = GlobalKey();

  void _openExpandedPlayer() {
    if (widget.song == null) return;

    Rect? originRect;
    final box = _barKey.currentContext?.findRenderObject() as RenderBox?;
    if (box != null && box.hasSize) {
      originRect = box.localToGlobal(Offset.zero) & box.size;
    }

    MobileNowPlayingScreen.open(
      context,
      originRect: originRect,
      isLyricsOpen: widget.isLyricsOpen,
      onOpenLyrics: widget.onToggleLyrics,
      onOpenContext: widget.onOpenContext,
    );
  }

  @override
  Widget build(BuildContext context) {
    final audioService = ref.watch(audioPlayerProvider);
    final settings = ref.watch(appSettingsProvider);
    final accent = Theme.of(context).colorScheme.primary;
    final lang = settings.language;
    final song = widget.song;

    return Container(
      color: const Color(0xFF121212),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 6, 10, 10),
          child: GestureDetector(
            key: _barKey,
            onTap: _openExpandedPlayer,
            child: Container(
              decoration: BoxDecoration(
                color: const Color(0xFF232323),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.45),
                    blurRadius: 12,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(10, 8, 6, 8),
                      child: Row(
                        children: [
                          SongCoverWidget(
                            song: song,
                            size: 44,
                            borderRadius: 8,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: song == null
                                ? Text(
                                    AppStrings.t(lang, 'select_song'),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(color: Colors.grey, fontSize: 13),
                                  )
                                : Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      MarqueeText(
                                        text: song.title,
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontWeight: FontWeight.bold,
                                          fontSize: 13.5,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        song.artist,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          color: Colors.white70,
                                          fontSize: 11.5,
                                        ),
                                      ),
                                    ],
                                  ),
                          ),
                          const SizedBox(width: 4),
                          IconButton(
                            tooltip: AppStrings.t(lang, 'play_queue'),
                            visualDensity: VisualDensity.compact,
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
                            onPressed: () => showQueueView(context),
                            icon: Badge(
                              isLabelVisible: audioService.priorityQueue.isNotEmpty,
                              backgroundColor: accent,
                              textColor: Colors.black,
                              label: Text('${audioService.priorityQueue.length}'),
                              child: Icon(
                                Icons.queue_music,
                                size: 22,
                                color: audioService.priorityQueue.isNotEmpty
                                    ? accent
                                    : Colors.white70,
                              ),
                            ),
                          ),
                          IconButton(
                            tooltip: AppStrings.t(lang, 'next_song'),
                            visualDensity: VisualDensity.compact,
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
                            icon: Icon(
                              Icons.skip_next_rounded,
                              size: 27,
                              color: song == null ? Colors.white24 : Colors.white,
                            ),
                            onPressed: song == null ? null : () => audioService.skipToNext(),
                          ),
                          IconButton(
                            tooltip: audioService.isPlaying
                                ? AppStrings.t(lang, 'pause')
                                : AppStrings.t(lang, 'play'),
                            visualDensity: VisualDensity.compact,
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
                            icon: Icon(
                              audioService.isPlaying
                                  ? Icons.pause_rounded
                                  : Icons.play_arrow_rounded,
                              size: 30,
                              color: song == null ? Colors.white24 : Colors.white,
                            ),
                            onPressed: song == null ? null : () => audioService.togglePlayPause(),
                          ),
                        ],
                      ),
                    ),
                    IgnorePointer(
                      child: StreamBuilder<Duration>(
                        stream: audioService.player.positionStream,
                        builder: (context, snapshot) {
                          final streamPos = snapshot.data;
                          final position = (streamPos != null &&
                                  (streamPos > Duration.zero || audioService.isPlaying))
                              ? streamPos
                              : audioService.currentPosition;
                          final duration = audioService.currentDuration;
                          final progress = (song != null && duration.inMilliseconds > 0)
                              ? (position.inMilliseconds / duration.inMilliseconds).clamp(0.0, 1.0)
                              : 0.0;

                          return LinearProgressIndicator(
                            value: progress,
                            minHeight: 2.5,
                            backgroundColor: Colors.white.withValues(alpha: 0.14),
                            valueColor: const AlwaysStoppedAnimation<Color>(Colors.white),
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}