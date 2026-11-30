import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart';
import '../state/providers.dart';
import 'cover_widgets.dart';
import 'queue_sheet.dart';

class PlayerBar extends ConsumerWidget {
  final bool isLyricsOpen;
  final VoidCallback? onToggleLyrics;

  const PlayerBar({
    super.key,
    this.isLyricsOpen = false,
    this.onToggleLyrics,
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

    return ListenableBuilder(
      listenable: audioService,
      builder: (context, _) {
        final song = audioService.currentSong;

        return LayoutBuilder(
          builder: (context, constraints) {
            final isMobile = constraints.maxWidth < 850;

            if (isMobile) {
              // Modo estrecho / Android
              return Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: const BoxDecoration(
                  color: Color(0xFF181818),
                  border: Border(top: BorderSide(color: Color(0xFF282828), width: 1)),
                ),
                child: SafeArea(
                  top: false,
                  child: StreamBuilder<Duration>(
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

                      return Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SliderTheme(
                            data: SliderTheme.of(context).copyWith(
                              trackHeight: 2.5,
                              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 5),
                              overlayShape: const RoundSliderOverlayShape(overlayRadius: 10),
                            ),
                            child: Slider(
                              activeColor: const Color(0xFF1DB954),
                              inactiveColor: Colors.grey[800],
                              value: currentSeconds,
                              max: maxSeconds,
                              onChanged: song == null
                                  ? null
                                  : (val) => audioService.seek(Duration(seconds: val.toInt())),
                            ),
                          ),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              Expanded(
                                child: song == null
                                    ? const Text(
                                        'Sin canción',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(color: Colors.grey, fontSize: 12),
                                      )
                                    : Row(
                                        children: [
                                          if (constraints.maxWidth >= 420) ...[
                                            SongCoverWidget(
                                              song: song,
                                              size: 36,
                                              borderRadius: 6,
                                            ),
                                            const SizedBox(width: 8),
                                          ],
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment: CrossAxisAlignment.start,
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Text(
                                                  song.title,
                                                  maxLines: 1,
                                                  overflow: TextOverflow.ellipsis,
                                                  style: const TextStyle(
                                                    fontWeight: FontWeight.bold,
                                                    fontSize: 12,
                                                  ),
                                                ),
                                                Text(
                                                  song.artist,
                                                  maxLines: 1,
                                                  overflow: TextOverflow.ellipsis,
                                                  style: const TextStyle(
                                                    color: Colors.grey,
                                                    fontSize: 11,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ],
                                      ),
                              ),
                              FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    IconButton(
                                      visualDensity: VisualDensity.compact,
                                      tooltip: 'Aleatorio',
                                      icon: Icon(
                                        Icons.shuffle,
                                        size: 20,
                                        color: audioService.isShuffle
                                            ? const Color(0xFF1DB954)
                                            : Colors.grey,
                                      ),
                                      onPressed: () => audioService.toggleShuffle(),
                                    ),
                                    IconButton(
                                      visualDensity: VisualDensity.compact,
                                      icon: const Icon(Icons.skip_previous, size: 24),
                                      onPressed:
                                          song == null ? null : () => audioService.skipToPrevious(),
                                    ),
                                    IconButton(
                                      visualDensity: VisualDensity.compact,
                                      icon: Icon(
                                        audioService.isPlaying
                                            ? Icons.pause_circle_filled
                                            : Icons.play_circle_filled,
                                        size: 36,
                                        color: const Color(0xFF1DB954),
                                      ),
                                      onPressed:
                                          song == null ? null : () => audioService.togglePlayPause(),
                                    ),
                                    IconButton(
                                      visualDensity: VisualDensity.compact,
                                      icon: const Icon(Icons.skip_next, size: 24),
                                      onPressed:
                                          song == null ? null : () => audioService.skipToNext(),
                                    ),
                                    IconButton(
                                      visualDensity: VisualDensity.compact,
                                      tooltip: audioService.loopMode == LoopMode.one
                                          ? 'Repetir: Una'
                                          : audioService.loopMode == LoopMode.all
                                              ? 'Repetir: Todas'
                                              : 'Repetir: Desactivado',
                                      icon: Icon(
                                        audioService.loopMode == LoopMode.one
                                            ? Icons.repeat_one
                                            : Icons.repeat,
                                        size: 20,
                                        color: audioService.loopMode != LoopMode.off
                                            ? const Color(0xFF1DB954)
                                            : Colors.grey,
                                      ),
                                      onPressed: () => audioService.cycleLoopMode(),
                                    ),
                                  ],
                                ),
                              ),
                              Expanded(
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  crossAxisAlignment: CrossAxisAlignment.end,
                                  children: [
                                    if (onToggleLyrics != null)
                                      IconButton(
                                        tooltip: 'Letra',
                                        visualDensity: VisualDensity.compact,
                                        padding: EdgeInsets.zero,
                                        constraints: const BoxConstraints(
                                          minWidth: 28,
                                          minHeight: 24,
                                        ),
                                        icon: Icon(
                                          isLyricsOpen ? Icons.lyrics : Icons.lyrics_outlined,
                                          size: 18,
                                          color: isLyricsOpen
                                              ? const Color(0xFF1DB954)
                                              : (song == null ? Colors.grey[700] : Colors.grey),
                                        ),
                                        onPressed: song == null ? null : onToggleLyrics,
                                      ),
                                    Text(
                                      '${_formatDuration(position)} / ${_formatDuration(duration)}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(fontSize: 10, color: Colors.grey),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ],
                      );
                    },
                  ),
                ),
              );
            }

            // Diseño de tamaño normal (Escritorio)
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
                        ? const Text('Selecciona una canción', style: TextStyle(color: Colors.grey))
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
                              tooltip: 'Aleatorio',
                              icon: Icon(
                                Icons.shuffle,
                                size: 22,
                                color:
                                    audioService.isShuffle ? const Color(0xFF1DB954) : Colors.grey,
                              ),
                              onPressed: () => audioService.toggleShuffle(),
                            ),
                            const SizedBox(width: 8),
                            IconButton(
                              icon: const Icon(Icons.skip_previous, size: 28),
                              onPressed: song == null ? null : () => audioService.skipToPrevious(),
                            ),
                            const SizedBox(width: 8),
                            IconButton(
                              icon: Icon(
                                audioService.isPlaying
                                    ? Icons.pause_circle_filled
                                    : Icons.play_circle_filled,
                                size: 42,
                                color: const Color(0xFF1DB954),
                              ),
                              onPressed: song == null ? null : () => audioService.togglePlayPause(),
                            ),
                            const SizedBox(width: 8),
                            IconButton(
                              icon: const Icon(Icons.skip_next, size: 28),
                              onPressed: song == null ? null : () => audioService.skipToNext(),
                            ),
                            const SizedBox(width: 8),
                            IconButton(
                              tooltip: audioService.loopMode == LoopMode.one
                                  ? 'Repetir: Una'
                                  : audioService.loopMode == LoopMode.all
                                      ? 'Repetir: Todas'
                                      : 'Repetir: Desactivado',
                              icon: Icon(
                                audioService.loopMode == LoopMode.one
                                    ? Icons.repeat_one
                                    : Icons.repeat,
                                size: 22,
                                color: audioService.loopMode != LoopMode.off
                                    ? const Color(0xFF1DB954)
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
                                      activeColor: const Color(0xFF1DB954),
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
                            tooltip: 'Letra',
                            onPressed: song == null ? null : onToggleLyrics,
                            icon: Icon(
                              isLyricsOpen ? Icons.lyrics : Icons.lyrics_outlined,
                              size: 21,
                              color: isLyricsOpen
                                  ? const Color(0xFF1DB954)
                                  : (song == null ? Colors.grey[700] : Colors.grey),
                            ),
                          ),
                        if (Platform.isWindows || Platform.isLinux || Platform.isMacOS)
                          Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: IconButton(
                              tooltip: 'Cola de reproducción',
                              onPressed: () => showQueueView(context),
                              icon: Badge(
                                isLabelVisible: audioService.priorityQueue.isNotEmpty,
                                backgroundColor: const Color(0xFF1DB954),
                                textColor: Colors.black,
                                label: Text('${audioService.priorityQueue.length}'),
                                child: Icon(
                                  Icons.queue_music,
                                  size: 22,
                                  color: audioService.priorityQueue.isNotEmpty
                                      ? const Color(0xFF1DB954)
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