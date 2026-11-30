import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../data/database.dart';
import '../services/lyrics_service.dart';
import '../state/providers.dart';
import 'cover_widgets.dart';
import 'queue_sheet.dart';

class NowPlayingPanel extends ConsumerStatefulWidget {
  final double width;
  final bool isLyricsOpen;
  final ValueChanged<String> onOpenArtist;
  final VoidCallback onOpenLyrics;

  const NowPlayingPanel({
    super.key,
    required this.width,
    required this.isLyricsOpen,
    required this.onOpenArtist,
    required this.onOpenLyrics,
  });

  @override
  ConsumerState<NowPlayingPanel> createState() => _NowPlayingPanelState();
}

class _NowPlayingPanelState extends ConsumerState<NowPlayingPanel> {
  String? _loadedSongId;
  int _loadToken = 0;
  bool _isLoadingLyrics = false;
  LyricsData? _lyricsData;

  @override
  void didUpdateWidget(covariant NowPlayingPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Si se cierra la vista grande de letras, recarga desde caché local por si cambió el desfase
    if (oldWidget.isLyricsOpen && !widget.isLyricsOpen) {
      final current = ref.read(audioPlayerProvider).currentSong;
      if (current != null) {
        _loadLyricsFor(current);
      }
    }
  }

  Future<void> _loadLyricsFor(Song song) async {
    final token = ++_loadToken;
    _loadedSongId = song.id;

    if (mounted) {
      setState(() => _isLoadingLyrics = true);
    }

    try {
      final data = await ref.read(lyricsServiceProvider).getLyrics(song);
      if (!mounted || token != _loadToken) return;
      setState(() {
        _lyricsData = data;
        _isLoadingLyrics = false;
      });
    } catch (_) {
      if (!mounted || token != _loadToken) return;
      setState(() {
        _lyricsData = null;
        _isLoadingLyrics = false;
      });
    }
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

  Widget _buildMiniLyricsCard(Song song) {
    final audioService = ref.watch(audioPlayerProvider);

    Widget buildLyricsBody() {
      if (_isLoadingLyrics) {
        return const SizedBox(
          height: 112,
          child: Center(
            child: SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: Color(0xFF1DB954),
              ),
            ),
          ),
        );
      }

      final data = _lyricsData;
      if (data == null || data.isEmpty) {
        return const Padding(
          padding: EdgeInsets.symmetric(vertical: 14),
          child: Text(
            'No hay letra disponible para esta canción.',
            style: TextStyle(color: Colors.white60, fontSize: 12),
          ),
        );
      }

      if (data.isInstrumental && !data.hasSynced && !data.hasPlain) {
        return const Padding(
          padding: EdgeInsets.symmetric(vertical: 14),
          child: Row(
            children: [
              Icon(Icons.piano, size: 18, color: Color(0xFF1DB954)),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Canción instrumental',
                  style: TextStyle(color: Colors.white70, fontSize: 12),
                ),
              ),
            ],
          ),
        );
      }

      if (data.hasSynced) {
        final lines = data.syncedLines;
        return StreamBuilder<Duration>(
          stream: audioService.player.positionStream,
          builder: (context, snapshot) {
            final rawPos = snapshot.data ?? audioService.currentPosition;
            final effectivePos = rawPos + Duration(milliseconds: data.offsetMs);
            final activeIndex = _findActiveIndex(lines, effectivePos);

            final int start = activeIndex <= 0
                ? 0
                : (activeIndex - 1).clamp(0, (lines.length - 1).clamp(0, lines.length));
            final int end = (start + 5).clamp(0, lines.length);

            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (int i = start; i < end; i++)
                  InkWell(
                    borderRadius: BorderRadius.circular(6),
                    onTap: () {
                      final targetMs =
                          (lines[i].timestamp.inMilliseconds - data.offsetMs).clamp(0, 86400000);
                      audioService.seek(Duration(milliseconds: targetMs));
                    },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 3.5, horizontal: 2),
                      child: AnimatedDefaultTextStyle(
                        duration: const Duration(milliseconds: 180),
                        style: TextStyle(
                          color: i == activeIndex
                              ? Colors.white
                              : (activeIndex >= 0 && i < activeIndex
                                  ? Colors.white.withValues(alpha: 0.4)
                                  : Colors.white.withValues(alpha: 0.68)),
                          fontSize: i == activeIndex ? 13.5 : 12.5,
                          fontWeight: i == activeIndex ? FontWeight.bold : FontWeight.w500,
                          height: 1.3,
                        ),
                        child: Text(
                          lines[i].text,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                  ),
              ],
            );
          },
        );
      }

      return Text(
        data.plainLyrics!,
        maxLines: 6,
        overflow: TextOverflow.fade,
        style: TextStyle(
          color: Colors.white.withValues(alpha: 0.85),
          fontSize: 12.5,
          height: 1.45,
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF1A3A2A), Color(0xFF131D17)],
        ),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: widget.isLyricsOpen
              ? const Color(0xFF1DB954)
              : Colors.white.withValues(alpha: 0.08),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.lyrics_outlined, size: 16, color: Color(0xFF1DB954)),
              const SizedBox(width: 6),
              const Expanded(
                child: Text(
                  'Letra',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 13,
                    color: Colors.white,
                  ),
                ),
              ),
              Tooltip(
                message: widget.isLyricsOpen ? 'Cerrar vista ampliada' : 'Ampliar letra',
                child: InkWell(
                  borderRadius: BorderRadius.circular(16),
                  onTap: widget.onOpenLyrics,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.35),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          widget.isLyricsOpen ? Icons.close_fullscreen : Icons.open_in_full,
                          size: 13,
                          color: Colors.white,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          widget.isLyricsOpen ? 'Reducir' : 'Ampliar',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          buildLyricsBody(),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(playerStateStreamProvider);
    final audioService = ref.watch(audioPlayerProvider);
    final allSongs = ref.watch(songsStreamProvider).value ?? const <Song>[];

    Song? resolveLiveSong(Song? raw) {
      if (raw == null) return null;
      for (final s in allSongs) {
        if (s.id == raw.id) return s;
      }
      return raw;
    }

    final coverSize = (widget.width - 32.0).clamp(150.0, 380.0);

    return ListenableBuilder(
      listenable: audioService,
      builder: (context, _) {
        final song = resolveLiveSong(audioService.currentSong);
        final nextSong = resolveLiveSong(audioService.nextSong);
        final contextName = audioService.currentContextName;

        if (song != null && _loadedSongId != song.id) {
          final toLoad = song;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && _loadedSongId != toLoad.id) {
              _loadLyricsFor(toLoad);
            }
          });
        } else if (song == null && _loadedSongId != null) {
          _loadedSongId = null;
          _lyricsData = null;
        }

        return Container(
          width: widget.width,
          color: Colors.black,
          child: song == null
              ? const Center(
                  child: Padding(
                    padding: EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.music_note, color: Color(0xFF2E2E2E), size: 54),
                        SizedBox(height: 12),
                        Text(
                          'Nada reproduciéndose',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: Colors.white70,
                            fontWeight: FontWeight.bold,
                            fontSize: 15,
                          ),
                        ),
                        SizedBox(height: 6),
                        Text(
                          'Elige una canción para ver aquí su portada, letra, artista y la siguiente pista.',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: Colors.grey, fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                )
              : ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    // 1. Playlist / origen de reproducción
                    Row(
                      children: [
                        const Icon(Icons.queue_music, size: 16, color: Color(0xFF1DB954)),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            contextName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 14,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),

                    // 2. Portada del álbum adaptable al ancho del panel
                    Center(
                      child: SongCoverWidget(
                        song: song,
                        size: coverSize,
                        borderRadius: 10,
                      ),
                    ),
                    const SizedBox(height: 16),

                    // 3. Nombre de la canción y álbum
                    Text(
                      song.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      song.album != 'Desconocido' && song.album != 'Spotify Import'
                          ? song.album
                          : song.artist,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Colors.grey, fontSize: 13),
                    ),
                    const SizedBox(height: 16),

                    // 4. Tarjeta del Artista con su foto
                    InkWell(
                      borderRadius: BorderRadius.circular(10),
                      onTap: () => widget.onOpenArtist(song.artist),
                      child: Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: const Color(0xFF181818),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: const Color(0xFF262626)),
                        ),
                        child: Row(
                          children: [
                            ArtistAvatarWidget(
                              imageUrl: song.artistImageUrl,
                              fallbackCoverUrl: song.coverUrl,
                              size: 46,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text(
                                    'ARTISTA',
                                    style: TextStyle(
                                      color: Colors.grey,
                                      fontSize: 10,
                                      fontWeight: FontWeight.bold,
                                      letterSpacing: 0.6,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    song.artist,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 14,
                                      color: Colors.white,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const Icon(Icons.chevron_right, size: 18, color: Colors.grey),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),

                    // 5. Recuadro compacto de Letra sincronizada con botón para ampliar
                    _buildMiniLyricsCard(song),
                    const SizedBox(height: 14),

                    // 6. Próxima canción en la cola
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFF181818),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: const Color(0xFF262626)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const Expanded(
                                child: Text(
                                  'Siguiente en la cola',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 13,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              InkWell(
                                onTap: () => showQueueView(context),
                                child: const Text(
                                  'Abrir cola',
                                  style: TextStyle(
                                    color: Color(0xFF1DB954),
                                    fontSize: 11,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          if (nextSong == null)
                            const Text(
                              'No hay más canciones en la cola.',
                              style: TextStyle(color: Colors.grey, fontSize: 12),
                            )
                          else
                            InkWell(
                              borderRadius: BorderRadius.circular(8),
                              onTap: () => audioService.skipToNext(),
                              child: Row(
                                children: [
                                  SongCoverWidget(
                                    song: nextSong,
                                    size: 42,
                                    borderRadius: 6,
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          nextSong.title,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontWeight: FontWeight.w600,
                                            fontSize: 13,
                                            color: Colors.white,
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          nextSong.artist,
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
                        ],
                      ),
                    ),
                  ],
                ),
        );
      },
    );
  }
}