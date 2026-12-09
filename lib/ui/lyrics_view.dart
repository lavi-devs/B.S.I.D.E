import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../data/database.dart';
import '../services/app_localizations.dart';
import '../services/app_settings_service.dart';
import '../services/lyrics_service.dart';
import '../state/providers.dart';
import 'cover_widgets.dart';

class LyricsView extends ConsumerStatefulWidget {
  final bool isMobile;
  final VoidCallback onClose;

  const LyricsView({
    super.key,
    required this.isMobile,
    required this.onClose,
  });

  @override
  ConsumerState<LyricsView> createState() => _LyricsViewState();
}

class _LyricsViewState extends ConsumerState<LyricsView> {
  final ScrollController _scrollController = ScrollController();

  String? _loadedSongId;
  int _loadToken = 0;
  bool _isLoading = false;
  LyricsData? _lyricsData;
  List<GlobalKey> _lineKeys = const [];

  int _lastActiveIndex = -1;
  bool _userScrolledAway = false;
  Timer? _resumeAutoScrollTimer;

  @override
  void dispose() {
    _resumeAutoScrollTimer?.cancel();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _loadLyricsFor(Song song, {bool forceRefresh = false}) async {
    final token = ++_loadToken;
    _loadedSongId = song.id;
    _lastActiveIndex = -1;
    _userScrolledAway = false;
    _resumeAutoScrollTimer?.cancel();

    setState(() {
      _isLoading = true;
      if (forceRefresh) {
        _lyricsData = null;
        _lineKeys = const [];
      }
    });

    try {
      final data = await ref
          .read(lyricsServiceProvider)
          .getLyrics(song, forceRefresh: forceRefresh);
      if (!mounted || token != _loadToken) return;
      setState(() {
        _lyricsData = data;
        _lineKeys = List.generate(data?.syncedLines.length ?? 0, (_) => GlobalKey());
        _isLoading = false;
      });
    } catch (_) {
      if (!mounted || token != _loadToken) return;
      setState(() {
        _lyricsData = null;
        _lineKeys = const [];
        _isLoading = false;
      });
    }
  }

  Future<void> _adjustOffset(int deltaMs) async {
    final current = _lyricsData;
    if (current == null) return;
    final nextOffset = (current.offsetMs + deltaMs).clamp(-15000, 15000);
    setState(() {
      _lyricsData = current.copyWith(offsetMs: nextOffset);
    });
    await ref.read(lyricsServiceProvider).saveOffset(current.songId, nextOffset);
  }

  int _findActiveIndex(List<LyricLine> lines, Duration effectivePosition) {
    if (lines.isEmpty) return -1;
    int low = 0;
    int high = lines.length - 1;
    int result = -1;

    while (low <= high) {
      final mid = (low + high) >> 1;
      if (lines[mid].timestamp <= effectivePosition) {
        result = mid;
        low = mid + 1;
      } else {
        high = mid - 1;
      }
    }
    return result;
  }

  void _scrollToLine(int index, {bool force = false}) {
    if (index < 0 || index >= _lineKeys.length) return;
    if (_userScrolledAway && !force) return;

    final ctx = _lineKeys[index].currentContext;
    if (ctx == null) return;

    Scrollable.ensureVisible(
      ctx,
      alignment: 0.36,
      duration: const Duration(milliseconds: 360),
      curve: Curves.easeOutCubic,
    );
  }

  void _onUserScroll() {
    if (!_userScrolledAway) {
      setState(() => _userScrolledAway = true);
    }
    _resumeAutoScrollTimer?.cancel();
    _resumeAutoScrollTimer = Timer(const Duration(seconds: 4), () {
      if (!mounted) return;
      setState(() => _userScrolledAway = false);
      if (_lastActiveIndex >= 0) {
        _scrollToLine(_lastActiveIndex, force: true);
      }
    });
  }

  String _formatOffset(int offsetMs) {
    final sec = offsetMs / 1000.0;
    final prefix = sec > 0 ? '+' : '';
    return '$prefix${sec.toStringAsFixed(1)}s';
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(playerStateStreamProvider);
    final audioService = ref.watch(audioPlayerProvider);
    final settings = ref.watch(appSettingsProvider);
    final allSongs = ref.watch(songsStreamProvider).value ?? const <Song>[];
    final accent = Theme.of(context).colorScheme.primary;

    Song? currentSong = audioService.currentSong;
    if (currentSong != null) {
      for (final s in allSongs) {
        if (s.id == currentSong!.id) {
          currentSong = s;
          break;
        }
      }
    }

    if (currentSong != null && _loadedSongId != currentSong.id) {
      final songToLoad = currentSong;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _loadedSongId != songToLoad.id) {
          _loadLyricsFor(songToLoad);
        }
      });
    } else if (currentSong == null && _loadedSongId != null) {
      _loadedSongId = null;
      _lyricsData = null;
      _lineKeys = const [];
    }

    final topGradient = Color.lerp(const Color(0xFF121212), accent, 0.24)!;
    final midGradient = Color.lerp(const Color(0xFF121212), accent, 0.09)!;

    return ListenableBuilder(
      listenable: settings,
      builder: (context, _) {
        final lang = settings.language;

        return Container(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                topGradient,
                midGradient,
                const Color(0xFF121212),
              ],
              stops: const [0.0, 0.35, 1.0],
            ),
          ),
          child: currentSong == null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.lyrics_outlined, size: 56, color: Colors.white38),
                        const SizedBox(height: 14),
                        Text(
                          AppStrings.t(lang, 'play_song_for_lyrics'),
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 17,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 14),
                        OutlinedButton(
                          onPressed: widget.onClose,
                          child: Text(AppStrings.t(lang, 'back')),
                        ),
                      ],
                    ),
                  ),
                )
              : Column(
                  children: [
                    // Cabecera con portada, título y controles de sincronización
                    Padding(
                      padding: EdgeInsets.fromLTRB(
                        widget.isMobile ? 12 : 24,
                        widget.isMobile ? 10 : 18,
                        widget.isMobile ? 12 : 24,
                        10,
                      ),
                      child: Row(
                        children: [
                          SongCoverWidget(
                            song: currentSong,
                            size: widget.isMobile ? 44 : 52,
                            borderRadius: 6,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  currentSong.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: widget.isMobile ? 15 : 18,
                                    fontWeight: FontWeight.bold,
                                    color: Colors.white,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  currentSong.artist,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(color: Colors.white70, fontSize: 12),
                                ),
                              ],
                            ),
                          ),
                          if (_lyricsData != null && _lyricsData!.hasSynced)
                            Container(
                              margin: const EdgeInsets.only(right: 6),
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.35),
                                borderRadius: BorderRadius.circular(18),
                                border: Border.all(color: Colors.white12),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  IconButton(
                                    tooltip: AppStrings.t(lang, 'delay_lyrics'),
                                    visualDensity: VisualDensity.compact,
                                    padding: EdgeInsets.zero,
                                    constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                                    icon: const Icon(Icons.remove, size: 15, color: Colors.white70),
                                    onPressed: () => _adjustOffset(-500),
                                  ),
                                  Padding(
                                    padding: const EdgeInsets.symmetric(horizontal: 4),
                                    child: Text(
                                      _formatOffset(_lyricsData!.offsetMs),
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.bold,
                                        color: _lyricsData!.offsetMs == 0 ? Colors.white70 : accent,
                                      ),
                                    ),
                                  ),
                                  IconButton(
                                    tooltip: AppStrings.t(lang, 'advance_lyrics'),
                                    visualDensity: VisualDensity.compact,
                                    padding: EdgeInsets.zero,
                                    constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                                    icon: const Icon(Icons.add, size: 15, color: Colors.white70),
                                    onPressed: () => _adjustOffset(500),
                                  ),
                                ],
                              ),
                            ),
                          IconButton(
                            tooltip: AppStrings.t(lang, 'search_lyrics_again'),
                            icon: const Icon(Icons.refresh, color: Colors.white70, size: 20),
                            onPressed: _isLoading
                                ? null
                                : () => _loadLyricsFor(currentSong!, forceRefresh: true),
                          ),
                          if (!widget.isMobile)
                            IconButton(
                              tooltip: AppStrings.t(lang, 'close_lyrics'),
                              icon: const Icon(Icons.close, color: Colors.white70, size: 22),
                              onPressed: widget.onClose,
                            ),
                        ],
                      ),
                    ),

                    const Divider(height: 1, color: Colors.white12),

                    // Cuerpo principal de la letra
                    Expanded(
                      child: _buildBody(
                        currentSong,
                        accent: accent,
                        baseFontSize: settings.lyricsFontSize,
                        lang: lang,
                      ),
                    ),
                  ],
                ),
        );
      },
    );
  }

  Widget _buildBody(
    Song currentSong, {
    required Color accent,
    required double baseFontSize,
    required AppLanguage lang,
  }) {
    if (_isLoading) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(color: accent),
            const SizedBox(height: 14),
            Text(
              AppStrings.t(lang, 'searching_lyrics'),
              style: const TextStyle(color: Colors.white70, fontSize: 14),
            ),
          ],
        ),
      );
    }

    final data = _lyricsData;
    if (data == null || data.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.music_off_outlined, size: 52, color: Colors.white38),
              const SizedBox(height: 12),
              Text(
                AppStrings.t(lang, 'lyrics_not_found'),
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                AppStrings.t(lang, 'lyrics_not_found_hint'),
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white60, fontSize: 13),
              ),
              const SizedBox(height: 16),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: accent,
                  foregroundColor: Colors.black,
                ),
                onPressed: () => _loadLyricsFor(currentSong, forceRefresh: true),
                icon: const Icon(Icons.refresh, size: 18),
                label: Text(AppStrings.t(lang, 'retry_search')),
              ),
            ],
          ),
        ),
      );
    }

    if (data.isInstrumental && !data.hasSynced && !data.hasPlain) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.piano, size: 56, color: accent),
            const SizedBox(height: 12),
            Text(
              AppStrings.t(lang, 'instrumental_title'),
              style: const TextStyle(
                color: Colors.white,
                fontSize: 18,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              AppStrings.t(lang, 'enjoy_music'),
              style: const TextStyle(color: Colors.white60, fontSize: 13),
            ),
          ],
        ),
      );
    }

    // Modo 1: Letra sincronizada estilo Spotify
    if (data.hasSynced) {
      final audioService = ref.watch(audioPlayerProvider);
      final lines = data.syncedLines;

      return StreamBuilder<Duration>(
        stream: audioService.player.positionStream,
        builder: (context, snapshot) {
          final rawPos = snapshot.data ?? audioService.currentPosition;
          final effectivePos = rawPos + Duration(milliseconds: data.offsetMs);
          final activeIndex = _findActiveIndex(lines, effectivePos);

          if (activeIndex != _lastActiveIndex) {
            _lastActiveIndex = activeIndex;
            if (activeIndex >= 0 && !_userScrolledAway) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted) _scrollToLine(activeIndex);
              });
            }
          }

          return Stack(
            children: [
              NotificationListener<UserScrollNotification>(
                onNotification: (notification) {
                  if (notification.direction != ScrollDirection.idle) {
                    _onUserScroll();
                  }
                  return false;
                },
                child: SingleChildScrollView(
                  controller: _scrollController,
                  physics: const BouncingScrollPhysics(
                    parent: AlwaysScrollableScrollPhysics(),
                  ),
                  padding: EdgeInsets.fromLTRB(
                    widget.isMobile ? 20 : 48,
                    36,
                    widget.isMobile ? 20 : 48,
                    160,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: List.generate(lines.length, (index) {
                      final line = lines[index];
                      final isActive = index == activeIndex;
                      final isPast = activeIndex >= 0 && index < activeIndex;

                      final Color textColor = isActive
                          ? Colors.white
                          : (isPast
                              ? Colors.white.withValues(alpha: 0.42)
                              : Colors.white.withValues(alpha: 0.68));

                      final double lineFontSize = isActive
                          ? baseFontSize + (widget.isMobile ? 4.0 : 6.0)
                          : baseFontSize;

                      return Container(
                        key: index < _lineKeys.length ? _lineKeys[index] : null,
                        width: double.infinity,
                        margin: const EdgeInsets.symmetric(vertical: 8),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(10),
                          onTap: () {
                            final targetMs =
                                (line.timestamp.inMilliseconds - data.offsetMs).clamp(0, 86400000);
                            setState(() => _userScrolledAway = false);
                            audioService.seek(Duration(milliseconds: targetMs));
                            _scrollToLine(index, force: true);
                          },
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                            child: AnimatedDefaultTextStyle(
                              duration: const Duration(milliseconds: 220),
                              curve: Curves.easeOut,
                              style: TextStyle(
                                color: textColor,
                                fontSize: lineFontSize,
                                fontWeight: isActive ? FontWeight.w800 : FontWeight.w600,
                                height: 1.35,
                              ),
                              child: Text(line.text),
                            ),
                          ),
                        ),
                      );
                    }),
                  ),
                ),
              ),

              if (_userScrolledAway && activeIndex >= 0)
                Positioned(
                  right: 20,
                  bottom: 20,
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: accent,
                      foregroundColor: Colors.black,
                      elevation: 6,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(24),
                      ),
                    ),
                    onPressed: () {
                      _resumeAutoScrollTimer?.cancel();
                      setState(() => _userScrolledAway = false);
                      _scrollToLine(activeIndex, force: true);
                    },
                    icon: const Icon(Icons.my_location, size: 16),
                    label: Text(
                      AppStrings.t(lang, 'sync_lyrics_btn'),
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
                    ),
                  ),
                ),
            ],
          );
        },
      );
    }

    // Modo 2: Letra simple sin sincronización
    return SingleChildScrollView(
      physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
      padding: EdgeInsets.fromLTRB(
        widget.isMobile ? 20 : 48,
        24,
        widget.isMobile ? 20 : 48,
        64,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            margin: const EdgeInsets.only(bottom: 18),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Text(
              AppStrings.t(lang, 'plain_lyrics_badge'),
              style: const TextStyle(color: Colors.white70, fontSize: 12),
            ),
          ),
          SelectableText(
            data.plainLyrics!,
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.9),
              fontSize: baseFontSize,
              fontWeight: FontWeight.w500,
              height: 1.6,
            ),
          ),
        ],
      ),
    );
  }
}