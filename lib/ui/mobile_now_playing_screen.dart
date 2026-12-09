import 'dart:ui' show lerpDouble;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart';
import '../data/database.dart';
import '../services/app_localizations.dart';
import '../services/app_settings_service.dart';
import '../services/sleep_timer_service.dart';
import '../state/providers.dart';
import 'cover_widgets.dart';
import 'marquee_text.dart';
import 'queue_sheet.dart';

class MobileNowPlayingScreen extends ConsumerWidget {
  final bool isLyricsOpen;
  final VoidCallback? onOpenLyrics;
  final VoidCallback? onOpenContext;

  const MobileNowPlayingScreen({
    super.key,
    required this.isLyricsOpen,
    this.onOpenLyrics,
    this.onOpenContext,
  });

  /// Abre la pantalla expandiendo visualmente el rectángulo del mini-reproductor
  static Future<void> open(
    BuildContext context, {
    required Rect? originRect,
    required bool isLyricsOpen,
    VoidCallback? onOpenLyrics,
    VoidCallback? onOpenContext,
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
            onOpenContext: onOpenContext,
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
    AppLanguage lang,
  ) async {
    final accent = Theme.of(context).colorScheme.primary;
    final presets = <({String label, Duration duration})>[
      (label: AppStrings.minutesLabel(lang, 5), duration: const Duration(minutes: 5)),
      (label: AppStrings.minutesLabel(lang, 10), duration: const Duration(minutes: 10)),
      (label: AppStrings.minutesLabel(lang, 15), duration: const Duration(minutes: 15)),
      (label: AppStrings.minutesLabel(lang, 30), duration: const Duration(minutes: 30)),
      (label: AppStrings.minutesLabel(lang, 45), duration: const Duration(minutes: 45)),
      (label: AppStrings.hourLabel(lang, 1), duration: const Duration(hours: 1)),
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
                          Icon(Icons.timer_outlined, color: accent),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              AppStrings.t(lang, 'sleep_timer'),
                              style: const TextStyle(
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
                                color: accent.withValues(alpha: 0.18),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Text(
                                sleepTimer.stopAtEndOfTrack
                                    ? AppStrings.t(lang, 'end_of_track')
                                    : sleepTimer.shortLabel,
                                style: TextStyle(
                                  color: accent,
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
                        title: Text(
                          AppStrings.t(lang, 'disable_timer'),
                          style: const TextStyle(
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
                                content: Text(
                                  '${AppStrings.t(lang, 'sleep_will_pause_in')} ${preset.label}',
                                ),
                                duration: const Duration(seconds: 2),
                              ),
                            );
                        },
                      ),
                    ),
                    if (hasSong)
                      ListTile(
                        leading: const Icon(Icons.music_note, color: Colors.white70, size: 20),
                        title: Text(AppStrings.t(lang, 'end_of_track_full')),
                        onTap: () {
                          sleepTimer.startEndOfTrack();
                          Navigator.pop(sheetCtx);
                          ScaffoldMessenger.of(context)
                            ..hideCurrentSnackBar()
                            ..showSnackBar(
                              SnackBar(
                                content: Text(AppStrings.t(lang, 'sleep_will_pause_end')),
                                duration: const Duration(seconds: 2),
                              ),
                            );
                        },
                      ),
                    ListTile(
                      leading: Icon(Icons.edit_outlined, color: accent, size: 20),
                      title: Text(
                        AppStrings.t(lang, 'custom_time'),
                        style: TextStyle(color: accent, fontWeight: FontWeight.w600),
                      ),
                      onTap: () async {
                        Navigator.pop(sheetCtx);
                        await _showCustomMinutesDialog(context, sleepTimer, lang);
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
    AppLanguage lang,
  ) async {
    final controller = TextEditingController();
    final accent = Theme.of(context).colorScheme.primary;

    void submit(BuildContext dialogCtx) {
      final parsed = int.tryParse(controller.text.trim());
      if (parsed != null && parsed > 0) {
        Navigator.pop(dialogCtx, parsed);
      }
    }

    final minutes = await showDialog<int>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        backgroundColor: const Color(0xFF282828),
        title: Text(AppStrings.t(lang, 'custom_timer_title')),
        content: SingleChildScrollView(
          child: TextField(
            controller: controller,
            autofocus: true,
            keyboardType: TextInputType.number,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => submit(dialogCtx),
            decoration: InputDecoration(
              hintText: AppStrings.t(lang, 'minutes_hint'),
              suffixText: AppStrings.t(lang, 'min_unit'),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogCtx),
            child: Text(
              AppStrings.t(lang, 'cancel'),
              style: const TextStyle(color: Colors.grey),
            ),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: accent,
              foregroundColor: Colors.black,
            ),
            onPressed: () => submit(dialogCtx),
            child: Text(AppStrings.t(lang, 'activate')),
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
            content: Text(
              '${AppStrings.t(lang, 'sleep_will_pause_in')} ${AppStrings.minutesLabel(lang, minutes)}',
            ),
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

    final topGradient = Color.lerp(const Color(0xFF121212), accent, 0.24)!;
    final midGradient = Color.lerp(const Color(0xFF121212), accent, 0.08)!;

    return Scaffold(
      resizeToAvoidBottomInset: false,
      backgroundColor: Colors.transparent,
      body: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onVerticalDragEnd: (details) {
          if ((details.primaryVelocity ?? 0) > 480) {
            Navigator.of(context).maybePop();
          }
        },
        child: Container(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                topGradient,
                midGradient,
                const Color(0xFF121212),
              ],
              stops: const [0.0, 0.42, 1.0],
            ),
          ),
          child: SafeArea(
            child: ListenableBuilder(
              listenable: Listenable.merge([audioService, sleepTimer, settings]),
              builder: (context, _) {
                final song = resolveLiveSong(audioService.currentSong);
                final lang = settings.language;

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
                          // Barra superior: bajar + contexto de reproducción clicable
                          Row(
                            children: [
                              IconButton(
                                tooltip: AppStrings.t(lang, 'minimize'),
                                icon: const Icon(
                                  Icons.keyboard_arrow_down_rounded,
                                  size: 32,
                                  color: Colors.white,
                                ),
                                onPressed: () => Navigator.of(context).maybePop(),
                              ),
                              Expanded(
                                child: InkWell(
                                  borderRadius: BorderRadius.circular(10),
                                  onTap: onOpenContext == null
                                      ? null
                                      : () {
                                          Navigator.of(context).pop();
                                          onOpenContext!();
                                        },
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 4,
                                      horizontal: 8,
                                    ),
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text(
                                          AppStrings.t(lang, 'playing_from'),
                                          style: const TextStyle(
                                            color: Colors.white60,
                                            fontSize: 10,
                                            fontWeight: FontWeight.bold,
                                            letterSpacing: 1.0,
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Row(
                                          mainAxisAlignment: MainAxisAlignment.center,
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Flexible(
                                              child: Text(
                                                audioService.currentContextName,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: const TextStyle(
                                                  color: Colors.white,
                                                  fontSize: 13,
                                                  fontWeight: FontWeight.bold,
                                                ),
                                              ),
                                            ),
                                            if (onOpenContext != null)
                                              const Icon(
                                                Icons.chevron_right,
                                                size: 16,
                                                color: Colors.white70,
                                              ),
                                          ],
                                        ),
                                      ],
                                    ),
                                  ),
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

                          // 2. Título de la canción (marquee) y artista debajo
                          Align(
                            alignment: Alignment.centerLeft,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                MarqueeText(
                                  text: song?.title ?? AppStrings.t(lang, 'no_song'),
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

                          // 3. Barra de progreso interactiva + controles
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
                                        tooltip: AppStrings.t(lang, 'shuffle'),
                                        icon: Icon(
                                          Icons.shuffle,
                                          size: 25,
                                          color: audioService.isShuffle
                                              ? accent
                                              : Colors.white70,
                                        ),
                                        onPressed: () => audioService.toggleShuffle(),
                                      ),
                                      IconButton(
                                        tooltip: AppStrings.t(lang, 'previous'),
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
                                              ? AppStrings.t(lang, 'pause')
                                              : AppStrings.t(lang, 'play'),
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
                                        tooltip: AppStrings.t(lang, 'next'),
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
                                            ? AppStrings.t(lang, 'repeat_one')
                                            : audioService.loopMode == LoopMode.all
                                                ? AppStrings.t(lang, 'repeat_all')
                                                : AppStrings.t(lang, 'repeat_off'),
                                        icon: Icon(
                                          audioService.loopMode == LoopMode.one
                                              ? Icons.repeat_one
                                              : Icons.repeat,
                                          size: 25,
                                          color: audioService.loopMode != LoopMode.off
                                              ? accent
                                              : Colors.white70,
                                        ),
                                        onPressed: () => audioService.cycleLoopMode(),
                                      ),
                                    ],
                                  ),

                                  const SizedBox(height: 14),

                                  // 5. Botones inferiores:
                                  // Letra, -30s, Cola, +30s, Temporizador
                                  Row(
                                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                    children: [
                                      _SecondaryActionButton(
                                        tooltip: AppStrings.t(lang, 'song_lyrics_tooltip'),
                                        icon: isLyricsOpen
                                            ? Icons.lyrics
                                            : Icons.lyrics_outlined,
                                        color: isLyricsOpen ? accent : Colors.white70,
                                        accent: accent,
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
                                        tooltip: AppStrings.t(lang, 'rewind_30s'),
                                        icon: Icons.replay_30_rounded,
                                        color: Colors.white70,
                                        accent: accent,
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
                                        tooltip: AppStrings.t(lang, 'play_queue'),
                                        icon: Icons.queue_music,
                                        color: audioService.priorityQueue.isNotEmpty
                                            ? accent
                                            : Colors.white70,
                                        accent: accent,
                                        badgeCount: audioService.priorityQueue.length,
                                        onPressed: () => showQueueView(context),
                                      ),
                                      _SecondaryActionButton(
                                        tooltip: AppStrings.t(lang, 'forward_30s'),
                                        icon: Icons.forward_30_rounded,
                                        color: Colors.white70,
                                        accent: accent,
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
                                        tooltip: AppStrings.t(lang, 'sleep_timer_short'),
                                        icon: sleepTimer.isActive
                                            ? Icons.timer
                                            : Icons.timer_outlined,
                                        color: sleepTimer.isActive ? accent : Colors.white70,
                                        accent: accent,
                                        subLabel:
                                            sleepTimer.isActive ? sleepTimer.shortLabel : null,
                                        onPressed: () => _showSleepTimerSheet(
                                          context,
                                          sleepTimer,
                                          song != null,
                                          lang,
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
  final Color accent;
  final VoidCallback? onPressed;
  final int badgeCount;
  final String? subLabel;

  const _SecondaryActionButton({
    required this.tooltip,
    required this.icon,
    required this.color,
    required this.accent,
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
        backgroundColor: accent,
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
              style: TextStyle(
                color: accent,
                fontSize: 9.5,
                fontWeight: FontWeight.bold,
              ),
            ),
        ],
      ),
    );
  }
}