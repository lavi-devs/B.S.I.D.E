import 'dart:ui' show lerpDouble;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart';
import '../data/database.dart';
import '../services/sleep_timer_service.dart';
import '../state/providers.dart';
import 'cover_widgets.dart';
import 'marquee_text.dart';
import 'queue_sheet.dart';

class MobileNowPlayingScreen extends ConsumerWidget {
  final bool isLyricsOpen;
  final VoidCallback? onOpenLyrics;

  const MobileNowPlayingScreen({
    super.key,
    required this.isLyricsOpen,
    this.onOpenLyrics,
  });

  /// Abre la pantalla expandiendo visualmente el rectángulo del mini-reproductor
  static Future<void> open(
    BuildContext context, {
    required Rect? originRect,
    required bool isLyricsOpen,
    VoidCallback? onOpenLyrics,
  }) {
    return Navigator.of(context).push(
      PageRouteBuilder<void>(
        opaque: false,
        barrierColor: Colors.transparent,
        transitionDuration: const Duration(milliseconds: 360),
        reverseTransitionDuration: const Duration(milliseconds: 300),
        pageBuilder: (context, animation, secondaryAnimation) {
          return MobileNowPlayingScreen(
            isLyricsOpen: isLyricsOpen,
            onOpenLyrics: onOpenLyrics,
          );
        },
        transitionsBuilder: (context, animation, secondaryAnimation, child) {
          final curved = CurvedAnimation(
            parent: animation,
            curve: Curves.easeOutCubic,
            reverseCurve: Curves.easeInCubic,
          );

          return LayoutBuilder(
            builder: (context, constraints) {
              final screenSize = Size(constraints.maxWidth, constraints.maxHeight);
              final startRect = originRect ??
                  Rect.fromLTWH(10, screenSize.height - 84, screenSize.width - 20, 68);
              final endRect = Offset.zero & screenSize;

              return AnimatedBuilder(
                animation: curved,
                builder: (context, _) {
                  final t = curved.value;
                  final currentRect = Rect.lerp(startRect, endRect, t)!;
                  final radius = lerpDouble(14.0, 0.0, t)!;
                  final contentOpacity = ((t - 0.12) / 0.55).clamp(0.0, 1.0);

                  return Stack(
                    children: [
                      Positioned.fill(
                        child: IgnorePointer(
                          child: ColoredBox(
                            color: Colors.black.withValues(alpha: 0.6 * t),
                          ),
                        ),
                      ),
                      Positioned.fromRect(
                        rect: currentRect,
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(radius),
                          child: ColoredBox(
                            color: Color.lerp(
                              const Color(0xFF222222),
                              const Color(0xFF121212),
                              t,
                            )!,
                            child: OverflowBox(
                              minWidth: screenSize.width,
                              maxWidth: screenSize.width,
                              minHeight: screenSize.height,
                              maxHeight: screenSize.height,
                              alignment: Alignment.topCenter,
                              child: Opacity(
                                opacity: contentOpacity,
                                child: child,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  );
                },
              );
            },
          );
        },
      ),
    );
  }

  String _formatDuration(Duration? d) {
    if (d == null) return '0:00';
    final safe = d.isNegative ? Duration.zero : d;
    final minutes = safe.inMinutes;
    final seconds = (safe.inSeconds % 60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }

  Future<void> _showSleepTimerSheet(
    BuildContext context,
    SleepTimerService sleepTimer,
    bool hasSong,
  ) async {
    final presets = <({String label, Duration duration})>[
      (label: '5 minutos', duration: const Duration(minutes: 5)),
      (label: '10 minutos', duration: const Duration(minutes: 10)),
      (label: '15 minutos', duration: const Duration(minutes: 15)),
      (label: '30 minutos', duration: const Duration(minutes: 30)),
      (label: '45 minutos', duration: const Duration(minutes: 45)),
      (label: '1 hora', duration: const Duration(hours: 1)),
    ];

    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF1E1E1E),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (sheetCtx) {
        return SafeArea(
          child: ListenableBuilder(
            listenable: sleepTimer,
            builder: (context, _) {
              return SingleChildScrollView(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 38,
                      height: 4,
                      margin: const EdgeInsets.only(bottom: 12),
                      decoration: BoxDecoration(
                        color: Colors.white24,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
                      child: Row(
                        children: [
                          const Icon(Icons.timer_outlined, color: Color(0xFF1DB954)),
                          const SizedBox(width: 10),
                          const Expanded(
                            child: Text(
                              'Temporizador de apagado',
                              style: TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.bold,
                                color: Colors.white,
                              ),
                            ),
                          ),
                          if (sleepTimer.isActive)
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                              decoration: BoxDecoration(
                                color: const Color(0xFF1DB954).withValues(alpha: 0.18),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Text(
                                sleepTimer.stopAtEndOfTrack
                                    ? 'Fin de pista'
                                    : sleepTimer.shortLabel,
                                style: const TextStyle(
                                  color: Color(0xFF1DB954),
                                  fontWeight: FontWeight.bold,
                                  fontSize: 12,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    const Divider(color: Color(0xFF2E2E2E)),
                    if (sleepTimer.isActive)
                      ListTile(
                        leading: const Icon(Icons.timer_off_outlined, color: Colors.redAccent),
                        title: const Text(
                          'Desactivar temporizador',
                          style: TextStyle(
                            color: Colors.redAccent,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        onTap: () {
                          sleepTimer.cancelTimer();
                          Navigator.pop(sheetCtx);
                        },
                      ),
                    ...presets.map(
                      (preset) => ListTile(
                        leading: const Icon(Icons.schedule, color: Colors.white70, size: 20),
                        title: Text(preset.label),
                        onTap: () {
                          sleepTimer.startTimer(preset.duration);
                          Navigator.pop(sheetCtx);
                          ScaffoldMessenger.of(context)
                            ..hideCurrentSnackBar()
                            ..showSnackBar(
                              SnackBar(
                                content: Text('La música se pausará en ${preset.label}'),
                                duration: const Duration(seconds: 2),
                              ),
                            );
                        },
                      ),
                    ),
                    if (hasSong)
                      ListTile(
                        leading: const Icon(Icons.music_note, color: Colors.white70, size: 20),
                        title: const Text('Al terminar esta canción'),
                        onTap: () {
                          sleepTimer.startEndOfTrack();
                          Navigator.pop(sheetCtx);
                          ScaffoldMessenger.of(context)
                            ..hideCurrentSnackBar()
                            ..showSnackBar(
                              const SnackBar(
                                content: Text('La música se pausará al terminar esta canción'),
                                duration: Duration(seconds: 2),
                              ),
                            );
                        },
                      ),
                    ListTile(
                      leading: const Icon(Icons.edit_outlined, color: Color(0xFF1DB954), size: 20),
                      title: const Text(
                        'Tiempo personalizado...',
                        style: TextStyle(color: Color(0xFF1DB954), fontWeight: FontWeight.w600),
                      ),
                      onTap: () async {
                        Navigator.pop(sheetCtx);
                        await _showCustomMinutesDialog(context, sleepTimer);
                      },
                    ),
                  ],
                ),
              );
            },
          ),
        );
      },
    );
  }

  Future<void> _showCustomMinutesDialog(
    BuildContext context,
    SleepTimerService sleepTimer,
  ) async {
    final controller = TextEditingController();
    final minutes = await showDialog<int>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        backgroundColor: const Color(0xFF282828),
        title: const Text('Temporizador personalizado'),
        content: TextField(
          controller: controller,
          autofocus: true,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(
            hintText: 'Minutos (ej. 20)',
            suffixText: 'min',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogCtx),
            child: const Text('Cancelar', style: TextStyle(color: Colors.grey)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF1DB954),
              foregroundColor: Colors.black,
            ),
            onPressed: () {
              final parsed = int.tryParse(controller.text.trim());
              if (parsed != null && parsed > 0) {
                Navigator.pop(dialogCtx, parsed);
              }
            },
            child: const Text('Activar'),
          ),
        ],
      ),
    );

    if (minutes != null && minutes > 0 && context.mounted) {
      sleepTimer.startTimer(Duration(minutes: minutes));
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text('La música se pausará en $minutes minutos'),
            duration: const Duration(seconds: 2),
          ),
        );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(playerStateStreamProvider);
    final audioService = ref.watch(audioPlayerProvider);
    final sleepTimer = ref.watch(sleepTimerProvider);
    final allSongs = ref.watch(songsStreamProvider).value ?? const <Song>[];

    Song? resolveLiveSong(Song? raw) {
      if (raw == null) return null;
      for (final s in allSongs) {
        if (s.id == raw.id) return s;
      }
      return raw;
    }

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onVerticalDragEnd: (details) {
          if ((details.primaryVelocity ?? 0) > 480) {
            Navigator.of(context).maybePop();
          }
        },
        child: Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Color(0xFF1F3B2C),
                Color(0xFF141E18),
                Color(0xFF121212),
              ],
              stops: [0.0, 0.42, 1.0],
            ),
          ),
          child: SafeArea(
            child: ListenableBuilder(
              listenable: Listenable.merge([audioService, sleepTimer]),
              builder: (context, _) {
                final song = resolveLiveSong(audioService.currentSong);

                return LayoutBuilder(
                  builder: (context, constraints) {
                    final double maxCoverByWidth =
                        (constraints.maxWidth - 48).clamp(180.0, 360.0);
                    final double maxCoverByHeight =
                        (constraints.maxHeight * 0.41).clamp(170.0, 360.0);
                    final double coverSize = maxCoverByWidth < maxCoverByHeight
                        ? maxCoverByWidth
                        : maxCoverByHeight;

                    return Padding(
                      padding: const EdgeInsets.fromLTRB(24, 6, 24, 18),
                      child: Column(
                        children: [
                          // Barra superior: bajar + contexto de reproducción
                          Row(
                            children: [
                              IconButton(
                                tooltip: 'Minimizar',
                                icon: const Icon(
                                  Icons.keyboard_arrow_down_rounded,
                                  size: 32,
                                  color: Colors.white,
                                ),
                                onPressed: () => Navigator.of(context).maybePop(),
                              ),
                              Expanded(
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Text(
                                      'REPRODUCIENDO DESDE',
                                      style: TextStyle(
                                        color: Colors.white60,
                                        fontSize: 10,
                                        fontWeight: FontWeight.bold,
                                        letterSpacing: 1.0,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      audioService.currentContextName,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 13,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 48),
                            ],
                          ),

                          const Spacer(flex: 2),

                          // 1. Portada del álbum en grande
                          Container(
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(14),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withValues(alpha: 0.45),
                                  blurRadius: 28,
                                  offset: const Offset(0, 14),
                                ),
                              ],
                            ),
                            child: SongCoverWidget(
                              song: song,
                              size: coverSize,
                              borderRadius: 14,
                            ),
                          ),

                          const Spacer(flex: 2),

                          // 2. Título de la canción (con marquee progresivo) y artista debajo
                          Align(
                            alignment: Alignment.centerLeft,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                MarqueeText(
                                  text: song?.title ?? 'Sin canción',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 22,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  song?.artist ?? '',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Colors.white70,
                                    fontSize: 15,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ],
                            ),
                          ),

                          const SizedBox(height: 16),

                          // 3. Barra de progreso interactiva + tiempos
                          StreamBuilder<Duration>(
                            stream: audioService.player.positionStream,
                            builder: (context, snapshot) {
                              final streamPos = snapshot.data;
                              final position = (streamPos != null &&
                                      (streamPos > Duration.zero || audioService.isPlaying))
                                  ? streamPos
                                  : audioService.currentPosition;
                              final duration = audioService.currentDuration;
                              final maxSeconds = duration.inSeconds > 0
                                  ? duration.inSeconds.toDouble()
                                  : 1.0;
                              final currentSeconds = position.inSeconds
                                  .toDouble()
                                  .clamp(0.0, maxSeconds)
                                  .toDouble();

                              return Column(
                                children: [
                                  SliderTheme(
                                    data: SliderTheme.of(context).copyWith(
                                      trackHeight: 3.5,
                                      thumbShape: const RoundSliderThumbShape(
                                        enabledThumbRadius: 6,
                                      ),
                                      overlayShape: const RoundSliderOverlayShape(
                                        overlayRadius: 14,
                                      ),
                                      activeTrackColor: Colors.white,
                                      inactiveTrackColor: Colors.white24,
                                      thumbColor: Colors.white,
                                    ),
                                    child: Slider(
                                      value: currentSeconds,
                                      max: maxSeconds,
                                      onChanged: song == null
                                          ? null
                                          : (val) => audioService.seek(
                                                Duration(seconds: val.toInt()),
                                              ),
                                    ),
                                  ),
                                  Padding(
                                    padding: const EdgeInsets.symmetric(horizontal: 4),
                                    child: Row(
                                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                      children: [
                                        Text(
                                          _formatDuration(position),
                                          style: const TextStyle(
                                            color: Colors.white70,
                                            fontSize: 11.5,
                                          ),
                                        ),
                                        Text(
                                          _formatDuration(duration),
                                          style: const TextStyle(
                                            color: Colors.white70,
                                            fontSize: 11.5,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(height: 12),

                                  // 4. Botones principales:
                                  // Aleatorio, Anterior, Play/Pause, Siguiente, Bucle
                                  Row(
                                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                    children: [
                                      IconButton(
                                        tooltip: 'Aleatorio',
                                        icon: Icon(
                                          Icons.shuffle,
                                          size: 25,
                                          color: audioService.isShuffle
                                              ? const Color(0xFF1DB954)
                                              : Colors.white70,
                                        ),
                                        onPressed: () => audioService.toggleShuffle(),
                                      ),
                                      IconButton(
                                        tooltip: 'Anterior',
                                        icon: const Icon(
                                          Icons.skip_previous_rounded,
                                          size: 38,
                                          color: Colors.white,
                                        ),
                                        onPressed: song == null
                                            ? null
                                            : () => audioService.skipToPrevious(),
                                      ),
                                      Container(
                                        width: 66,
                                        height: 66,
                                        decoration: const BoxDecoration(
                                          color: Colors.white,
                                          shape: BoxShape.circle,
                                        ),
                                        child: IconButton(
                                          tooltip: audioService.isPlaying
                                              ? 'Pausar'
                                              : 'Reproducir',
                                          icon: Icon(
                                            audioService.isPlaying
                                                ? Icons.pause_rounded
                                                : Icons.play_arrow_rounded,
                                            size: 38,
                                            color: Colors.black,
                                          ),
                                          onPressed: song == null
                                              ? null
                                              : () => audioService.togglePlayPause(),
                                        ),
                                      ),
                                      IconButton(
                                        tooltip: 'Siguiente',
                                        icon: const Icon(
                                          Icons.skip_next_rounded,
                                          size: 38,
                                          color: Colors.white,
                                        ),
                                        onPressed: song == null
                                            ? null
                                            : () => audioService.skipToNext(),
                                      ),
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
                                          size: 25,
                                          color: audioService.loopMode != LoopMode.off
                                              ? const Color(0xFF1DB954)
                                              : Colors.white70,
                                        ),
                                        onPressed: () => audioService.cycleLoopMode(),
                                      ),
                                    ],
                                  ),

                                  const SizedBox(height: 14),

                                  // 5. Botones inferiores (más pequeños):
                                  // Letra, -30s, Cola, +30s, Temporizador
                                  Row(
                                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                    children: [
                                      _SecondaryActionButton(
                                        tooltip: 'Letra de la canción',
                                        icon: isLyricsOpen
                                            ? Icons.lyrics
                                            : Icons.lyrics_outlined,
                                        color: isLyricsOpen
                                            ? const Color(0xFF1DB954)
                                            : Colors.white70,
                                        onPressed: song == null
                                            ? null
                                            : () {
                                                Navigator.of(context).pop();
                                                if (!isLyricsOpen) {
                                                  onOpenLyrics?.call();
                                                }
                                              },
                                      ),
                                      _SecondaryActionButton(
                                        tooltip: 'Retroceder 30 segundos',
                                        icon: Icons.replay_30_rounded,
                                        color: Colors.white70,
                                        onPressed: song == null
                                            ? null
                                            : () {
                                                final target =
                                                    position - const Duration(seconds: 30);
                                                audioService.seek(
                                                  target.isNegative ? Duration.zero : target,
                                                );
                                              },
                                      ),
                                      _SecondaryActionButton(
                                        tooltip: 'Cola de reproducción',
                                        icon: Icons.queue_music,
                                        color: audioService.priorityQueue.isNotEmpty
                                            ? const Color(0xFF1DB954)
                                            : Colors.white70,
                                        badgeCount: audioService.priorityQueue.length,
                                        onPressed: () => showQueueView(context),
                                      ),
                                      _SecondaryActionButton(
                                        tooltip: 'Avanzar 30 segundos',
                                        icon: Icons.forward_30_rounded,
                                        color: Colors.white70,
                                        onPressed: song == null
                                            ? null
                                            : () {
                                                final rawTarget =
                                                    position + const Duration(seconds: 30);
                                                final target = (duration > Duration.zero &&
                                                        rawTarget > duration)
                                                    ? duration
                                                    : rawTarget;
                                                audioService.seek(target);
                                              },
                                      ),
                                      _SecondaryActionButton(
                                        tooltip: 'Temporizador',
                                        icon: sleepTimer.isActive
                                            ? Icons.timer
                                            : Icons.timer_outlined,
                                        color: sleepTimer.isActive
                                            ? const Color(0xFF1DB954)
                                            : Colors.white70,
                                        subLabel:
                                            sleepTimer.isActive ? sleepTimer.shortLabel : null,
                                        onPressed: () => _showSleepTimerSheet(
                                          context,
                                          sleepTimer,
                                          song != null,
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              );
                            },
                          ),
                        ],
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _SecondaryActionButton extends StatelessWidget {
  final String tooltip;
  final IconData icon;
  final Color color;
  final VoidCallback? onPressed;
  final int badgeCount;
  final String? subLabel;

  const _SecondaryActionButton({
    required this.tooltip,
    required this.icon,
    required this.color,
    required this.onPressed,
    this.badgeCount = 0,
    this.subLabel,
  });

  @override
  Widget build(BuildContext context) {
    Widget iconWidget = Icon(
      icon,
      size: 21,
      color: onPressed == null ? Colors.white24 : color,
    );

    if (badgeCount > 0) {
      iconWidget = Badge(
        backgroundColor: const Color(0xFF1DB954),
        textColor: Colors.black,
        label: Text('$badgeCount'),
        child: iconWidget,
      );
    }

    return SizedBox(
      width: 52,
      height: 46,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          IconButton(
            tooltip: tooltip,
            visualDensity: VisualDensity.compact,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 34, minHeight: 30),
            icon: iconWidget,
            onPressed: onPressed,
          ),
          if (subLabel != null && subLabel!.isNotEmpty)
            Text(
              subLabel!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Color(0xFF1DB954),
                fontSize: 9.5,
                fontWeight: FontWeight.bold,
              ),
            ),
        ],
      ),
    );
  }
}