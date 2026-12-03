import 'dart:async';
import 'dart:io';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../data/database.dart';
import '../services/downloader_service.dart';
import '../services/online_search_service.dart';
import '../state/providers.dart';
import 'cover_widgets.dart';
import 'queue_sheet.dart';

enum SearchSourceFilter { all, local, online }
enum SearchCategoryFilter { all, songs, artists, albums, playlists }
enum SongVersionFilter {
  all,
  original,
  remix,
  extended,
  live,
  speedSlow8d,
  instrumental,
}
enum OnlineCollectionType { album, artist, playlist }

class OnlineCollectionTarget {
  final OnlineCollectionType type;
  final int id;
  final String title;
  final String subtitle;
  final String? imageUrl;

  const OnlineCollectionTarget({
    required this.type,
    required this.id,
    required this.title,
    required this.subtitle,
    this.imageUrl,
  });
}

class _LocalAlbumMatch {
  final String name;
  final String artist;
  final String? coverUrl;
  final String? localCoverPath;

  const _LocalAlbumMatch({
    required this.name,
    required this.artist,
    this.coverUrl,
    this.localCoverPath,
  });
}

class _LocalArtistMatch {
  final String name;
  final String? imageUrl;
  final String? fallbackCoverUrl;

  const _LocalArtistMatch({
    required this.name,
    this.imageUrl,
    this.fallbackCoverUrl,
  });
}

/// Empareja cada canción local con como máximo UNA pista online (la más exacta por álbum, título y duración)
Map<int, Song> _buildOnlineToLocalMatchMap({
  required List<OnlineTrack> onlineTracks,
  required List<Song> localSongs,
}) {
  final result = <int, Song>{};
  if (onlineTracks.isEmpty || localSongs.isEmpty) return result;

  final sortedLocals = List<Song>.from(localSongs)
    ..sort((a, b) {
      final aLocal = (a.localFilePath != null && a.status == 'LOCAL') ? 0 : 1;
      final bLocal = (b.localFilePath != null && b.status == 'LOCAL') ? 0 : 1;
      return aLocal.compareTo(bLocal);
    });

  for (final local in sortedLocals) {
    OnlineTrack? bestTrack;
    int bestScore = -999999;

    for (final track in onlineTracks) {
      if (result.containsKey(track.id)) continue;

      final matches = AppDatabase.tracksMatch(
        titleA: track.title,
        artistA: track.artist,
        albumA: track.album,
        durationA: track.durationSeconds,
        titleB: local.title,
        artistB: local.artist,
        albumB: local.album,
        durationB: local.durationSeconds,
        requireAlbumMatchIfKnown: true,
      );
      if (!matches) continue;

      int score = 0;
      if (track.title.trim().toLowerCase() == local.title.trim().toLowerCase()) {
        score += 30;
      }
      if (AppDatabase.isKnownAlbum(track.album) && AppDatabase.isKnownAlbum(local.album)) {
        final tAlb = track.album.trim().toLowerCase();
        final lAlb = local.album.trim().toLowerCase();
        if (tAlb == lAlb) {
          score += 40;
        } else if (tAlb.contains(lAlb) || lAlb.contains(tAlb)) {
          score += 20;
        }
      }
      if (track.durationSeconds > 0 && local.durationSeconds > 0) {
        score -= (track.durationSeconds - local.durationSeconds).abs() * 3;
      }

      if (score > bestScore) {
        bestScore = score;
        bestTrack = track;
      }
    }

    if (bestTrack != null) {
      result[bestTrack.id] = local;
    }
  }

  return result;
}

class SearchView extends ConsumerStatefulWidget {
  final String query;
  final List<Song> allLocalSongs;
  final List<Playlist> allLocalPlaylists;
  final PlaylistSongsMap playlistSongsMap;
  final bool isMobile;
  final void Function(Song song, List<Song> queue) onPlayLocalSong;
  final ValueChanged<Playlist> onOpenLocalPlaylist;
  final ValueChanged<String> onOpenLocalAlbum;
  final ValueChanged<String> onOpenLocalArtist;
  final ValueChanged<OnlineCollectionTarget> onOpenOnlineCollection;
  final Future<void> Function(OnlineTrack track) onDownloadOnlineTrack;
  final Future<void> Function(OnlineTrack track) onAddOnlineTrackToPlaylist;
  final void Function(Song song, {required bool isLocal}) onAddSongToQueue;
  final Future<void> Function({required Offset globalPosition, required Song song})
      onShowSongContextMenu;
  final Future<void> Function({required Offset globalPosition, required Playlist playlist})
      onShowPlaylistContextMenu;
  final Future<void> Function(OnlineCollectionTarget target)? onImportOnlineCollectionByTarget;

  const SearchView({
    super.key,
    required this.query,
    required this.allLocalSongs,
    required this.allLocalPlaylists,
    required this.playlistSongsMap,
    required this.isMobile,
    required this.onPlayLocalSong,
    required this.onOpenLocalPlaylist,
    required this.onOpenLocalAlbum,
    required this.onOpenLocalArtist,
    required this.onOpenOnlineCollection,
    required this.onDownloadOnlineTrack,
    required this.onAddOnlineTrackToPlaylist,
    required this.onAddSongToQueue,
    required this.onShowSongContextMenu,
    required this.onShowPlaylistContextMenu,
    this.onImportOnlineCollectionByTarget,
  });

  @override
  ConsumerState<SearchView> createState() => _SearchViewState();
}

class _SearchViewState extends ConsumerState<SearchView> {
  static final RegExp _speedSlow8dRegex = RegExp(
    r'\b(sped\s*up|speed\s*up|nightcore|slowed|reverb|8d|8d\s*audio|bass\s*boost(ed)?|anti[\s-]*nightcore)\b',
  );
  static final RegExp _instrumentalRegex = RegExp(
    r'\b(instrumental|karaoke|acapella|a\s*cappella|backing\s*track|off\s*vocal|minus\s*one|sin\s*voz|pista\s*instrumental)\b',
  );
  static final RegExp _extendedRegex = RegExp(
    r"""\b(extended|extended\s*mix|extended\s*version|full\s*length|long\s*version|club\s*version|version\s*extendida|maxi\s*single)\b|12["”']?\s*mix\b""",
  );
  static final RegExp _remixRegex = RegExp(
    r'\b(remix|rmx|club\s*mix|dance\s*mix|dub\s*mix|rework|mashup|bootleg|flip|vip\s*mix)\b|[\(\[\-–—]\s*mix\b',
  );
  static final RegExp _liveStrongRegex = RegExp(
    r'\b(en\s*vivo|en\s*directo|unplugged|acoustic|acustico|live\s+at|live\s+from|live\s+in|live\s+on|live\s+session|live\s+version|live\s+recording|tiny\s*desk)\b',
  );
  static final RegExp _liveTagRegex = RegExp(
    r'(?:[\(\[]\s*(?:live|directo|concert|concierto)\b|\s+[-–—/]\s*(?:live|directo|concert|concierto)\b)',
  );

  SearchSourceFilter _sourceFilter = SearchSourceFilter.all;
  SearchCategoryFilter _categoryFilter = SearchCategoryFilter.all;
  SongVersionFilter _versionFilter = SongVersionFilter.all;

  Timer? _debounceTimer;
  int _searchToken = 0;
  int _variantToken = 0;
  bool _isLoadingOnline = false;
  bool _isLoadingVariant = false;
  String? _onlineError;
  String _lastFetchedQuery = '';
  OnlineSearchResults _onlineResults = const OnlineSearchResults();

  String _lastVariantKey = '';
  List<OnlineTrack> _variantOnlineTracks = const [];

  @override
  void initState() {
    super.initState();
    if (widget.query.trim().length >= 2) {
      _scheduleOnlineSearch(widget.query, immediate: true);
    }
  }

  @override
  void didUpdateWidget(covariant SearchView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.query != widget.query) {
      _lastVariantKey = '';
      _variantOnlineTracks = const [];
      _scheduleOnlineSearch(widget.query);
    }
  }

  @override
  void dispose() {
    _debounceTimer?.cancel();
    super.dispose();
  }

  String _normalizeText(String input) {
    var text = input.toLowerCase().trim();
    const withDia = 'áàäâãéèëêíìïîóòöôõúùüûñç';
    const withoutDia = 'aaaaaeeeeiiiiooooouuuunc';
    for (int i = 0; i < withDia.length; i++) {
      text = text.replaceAll(withDia[i], withoutDia[i]);
    }
    return text;
  }

  SongVersionFilter _classifyTrackVersion(String title, String album) {
    final normTitle = _normalizeText(title);
    final normAlbum = _normalizeText(album);
    final combined = '$normTitle $normAlbum';

    if (_speedSlow8dRegex.hasMatch(combined)) {
      return SongVersionFilter.speedSlow8d;
    }
    if (_instrumentalRegex.hasMatch(combined)) {
      return SongVersionFilter.instrumental;
    }
    if (_extendedRegex.hasMatch(combined)) {
      return SongVersionFilter.extended;
    }
    if (_remixRegex.hasMatch(combined)) {
      return SongVersionFilter.remix;
    }
    if (_liveStrongRegex.hasMatch(combined) ||
        _liveTagRegex.hasMatch(normTitle) ||
        _liveTagRegex.hasMatch(normAlbum)) {
      return SongVersionFilter.live;
    }
    return SongVersionFilter.original;
  }

  bool _matchesVersionFilter(String title, String album) {
    if (_versionFilter == SongVersionFilter.all) return true;
    return _classifyTrackVersion(title, album) == _versionFilter;
  }

  String? _versionBadgeLabel(SongVersionFilter version) {
    switch (version) {
      case SongVersionFilter.all:
      case SongVersionFilter.original:
        return null;
      case SongVersionFilter.remix:
        return 'REMIX';
      case SongVersionFilter.extended:
        return 'EXTENDIDO';
      case SongVersionFilter.live:
        return 'LIVE';
      case SongVersionFilter.speedSlow8d:
        return 'SPED / SLOWED / 8D';
      case SongVersionFilter.instrumental:
        return 'INSTRUMENTAL';
    }
  }

  String? _variantSearchKeyword(SongVersionFilter filter) {
    switch (filter) {
      case SongVersionFilter.all:
      case SongVersionFilter.original:
        return null;
      case SongVersionFilter.remix:
        return 'remix';
      case SongVersionFilter.extended:
        return 'extended';
      case SongVersionFilter.live:
        return 'live';
      case SongVersionFilter.speedSlow8d:
        return 'slowed sped up';
      case SongVersionFilter.instrumental:
        return 'instrumental karaoke';
    }
  }

  void _scheduleOnlineSearch(String rawQuery, {bool immediate = false}) {
    _debounceTimer?.cancel();
    final trimmed = rawQuery.trim();

    if (trimmed.length < 2) {
      _searchToken++;
      _variantToken++;
      setState(() {
        _isLoadingOnline = false;
        _isLoadingVariant = false;
        _onlineError = null;
        _lastFetchedQuery = '';
        _onlineResults = const OnlineSearchResults();
        _lastVariantKey = '';
        _variantOnlineTracks = const [];
      });
      return;
    }

    if (_sourceFilter == SearchSourceFilter.local) return;

    if (trimmed == _lastFetchedQuery && _onlineError == null) {
      _fetchVariantTracksIfNeeded(trimmed);
      return;
    }

    if (immediate) {
      _runOnlineSearch(trimmed);
      _fetchVariantTracksIfNeeded(trimmed);
    } else {
      setState(() {
        _isLoadingOnline = true;
        _onlineError = null;
      });
      _debounceTimer = Timer(const Duration(milliseconds: 380), () {
        _runOnlineSearch(trimmed);
        _fetchVariantTracksIfNeeded(trimmed);
      });
    }
  }

  Future<void> _runOnlineSearch(String query) async {
    final token = ++_searchToken;
    setState(() {
      _isLoadingOnline = true;
      _onlineError = null;
    });

    try {
      final results = await ref.read(onlineSearchServiceProvider).searchAll(query);
      if (!mounted || token != _searchToken) return;
      setState(() {
        _onlineResults = results;
        _lastFetchedQuery = query;
        _isLoadingOnline = false;
      });
    } catch (_) {
      if (!mounted || token != _searchToken) return;
      setState(() {
        _onlineError = 'No se pudo conectar para buscar online. Comprueba tu conexión.';
        _isLoadingOnline = false;
      });
    }
  }

  Future<void> _fetchVariantTracksIfNeeded(String query) async {
    if (_sourceFilter == SearchSourceFilter.local) return;
    final keyword = _variantSearchKeyword(_versionFilter);
    if (keyword == null || query.trim().length < 2) {
      if (_variantOnlineTracks.isNotEmpty || _isLoadingVariant) {
        setState(() {
          _variantOnlineTracks = const [];
          _isLoadingVariant = false;
          _lastVariantKey = '';
        });
      }
      return;
    }

    final key = '${query.trim().toLowerCase()}|${_versionFilter.name}';
    if (key == _lastVariantKey) return;

    final token = ++_variantToken;
    setState(() => _isLoadingVariant = true);

    try {
      final fetched = await ref
          .read(onlineSearchServiceProvider)
          .searchTracksByVariant(query, keyword);
      if (!mounted || token != _variantToken) return;
      setState(() {
        _variantOnlineTracks = fetched;
        _lastVariantKey = key;
        _isLoadingVariant = false;
      });
    } catch (_) {
      if (!mounted || token != _variantToken) return;
      setState(() => _isLoadingVariant = false);
    }
  }

  bool _isSongLocal(Song s) => s.localFilePath != null && s.status == 'LOCAL';

  String _formatSeconds(int totalSeconds) {
    if (totalSeconds <= 0) return '--:--';
    final min = totalSeconds ~/ 60;
    final sec = (totalSeconds % 60).toString().padLeft(2, '0');
    return '$min:$sec';
  }

  void _notifyOnlineNotDownloaded(String title) {
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        content: Text('Descarga "$title" primero para añadirla a la cola'),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  Future<void> _showOnlineTrackContextMenu({
    required Offset globalPosition,
    required OnlineTrack track,
  }) async {
    final overlay = Overlay.of(context).context.findRenderObject() as RenderBox;

    final action = await showMenu<String>(
      context: context,
      color: const Color(0xFF282828),
      position: RelativeRect.fromRect(
        globalPosition & const Size(40, 40),
        Offset.zero & overlay.size,
      ),
      items: const [
        PopupMenuItem(
          value: 'add_to_queue',
          child: Row(
            children: [
              Icon(Icons.add_to_queue, size: 18, color: Colors.grey),
              SizedBox(width: 10),
              Text('Añadir a la cola', style: TextStyle(color: Colors.grey)),
            ],
          ),
        ),
        PopupMenuItem(
          value: 'go_to_queue',
          child: Row(
            children: [
              Icon(Icons.queue_music, size: 18, color: Colors.white),
              SizedBox(width: 10),
              Text('Ir a la cola'),
            ],
          ),
        ),
        PopupMenuDivider(height: 8),
        PopupMenuItem(
          value: 'add_to_playlist',
          child: Row(
            children: [
              Icon(Icons.playlist_add, size: 18, color: Colors.white),
              SizedBox(width: 10),
              Text('Añadir a una playlist...'),
            ],
          ),
        ),
        PopupMenuItem(
          value: 'download',
          child: Row(
            children: [
              Icon(Icons.download, size: 18, color: Color(0xFF1DB954)),
              SizedBox(width: 10),
              Text('Descargar ahora'),
            ],
          ),
        ),
      ],
    );

    if (!mounted || action == null) return;

    if (action == 'add_to_queue') {
      _notifyOnlineNotDownloaded(track.title);
    } else if (action == 'go_to_queue') {
      await showQueueView(context);
    } else if (action == 'add_to_playlist') {
      await widget.onAddOnlineTrackToPlaylist(track);
    } else if (action == 'download') {
      await widget.onDownloadOnlineTrack(track);
    }
  }

  Future<void> _showOnlinePlaylistContextMenu({
    required Offset globalPosition,
    required OnlinePlaylist playlist,
  }) async {
    final overlay = Overlay.of(context).context.findRenderObject() as RenderBox;
    final target = OnlineCollectionTarget(
      type: OnlineCollectionType.playlist,
      id: playlist.id,
      title: playlist.title,
      subtitle: '${playlist.creator} • ${playlist.trackCount} canciones',
      imageUrl: playlist.coverUrl,
    );

    final action = await showMenu<String>(
      context: context,
      color: const Color(0xFF282828),
      position: RelativeRect.fromRect(
        globalPosition & const Size(40, 40),
        Offset.zero & overlay.size,
      ),
      items: [
        const PopupMenuItem(
          value: 'open',
          child: Row(
            children: [
              Icon(Icons.open_in_new, size: 18, color: Colors.white),
              SizedBox(width: 10),
              Text('Ver canciones'),
            ],
          ),
        ),
        if (widget.onImportOnlineCollectionByTarget != null)
          const PopupMenuItem(
            value: 'save_playlist',
            child: Row(
              children: [
                Icon(Icons.playlist_add_check, size: 18, color: Color(0xFF1DB954)),
                SizedBox(width: 10),
                Text('Guardar como Playlist'),
              ],
            ),
          ),
      ],
    );

    if (!mounted || action == null) return;

    if (action == 'open') {
      widget.onOpenOnlineCollection(target);
    } else if (action == 'save_playlist' && widget.onImportOnlineCollectionByTarget != null) {
      await widget.onImportOnlineCollectionByTarget!(target);
    }
  }

  Widget _wrapSwipeToQueue({
    required Widget child,
    required String swipeKey,
    required bool isLocal,
    required VoidCallback onSwipeQueue,
  }) {
    if (!Platform.isAndroid) return child;

    return Dismissible(
      key: ValueKey(swipeKey),
      direction: DismissDirection.startToEnd,
      dismissThresholds: const {
        DismissDirection.startToEnd: 0.22,
      },
      movementDuration: const Duration(milliseconds: 200),
      background: Container(
        decoration: BoxDecoration(
          color: isLocal ? const Color(0xFF1DB954) : const Color(0xFF3A3A3A),
          borderRadius: BorderRadius.circular(8),
        ),
        alignment: Alignment.centerLeft,
        padding: const EdgeInsets.symmetric(horizontal: 20),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.queue_music,
              color: isLocal ? Colors.black : Colors.white70,
              size: 24,
            ),
            const SizedBox(width: 10),
            Text(
              isLocal ? 'Añadir a la cola' : 'No descargada',
              style: TextStyle(
                color: isLocal ? Colors.black : Colors.white70,
                fontWeight: FontWeight.bold,
                fontSize: 13,
              ),
            ),
          ],
        ),
      ),
      confirmDismiss: (_) async {
        onSwipeQueue();
        return false;
      },
      child: child,
    );
  }

  Widget _buildFilterChip({
    required String label,
    required bool selected,
    required VoidCallback onTap,
    IconData? icon,
    Color activeBg = const Color(0xFF1DB954),
    double fontSize = 12,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(18),
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: selected ? activeBg : const Color(0xFF242424),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: selected ? activeBg : const Color(0xFF333333),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(icon, size: 14, color: selected ? Colors.black : Colors.grey[300]),
              const SizedBox(width: 5),
            ],
            Text(
              label,
              style: TextStyle(
                color: selected ? Colors.black : Colors.white,
                fontWeight: selected ? FontWeight.bold : FontWeight.w500,
                fontSize: fontSize,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFilterBars() {
    final bool showVersionRow = _categoryFilter == SearchCategoryFilter.all ||
        _categoryFilter == SearchCategoryFilter.songs;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              _buildFilterChip(
                label: 'Todo',
                icon: Icons.public,
                selected: _sourceFilter == SearchSourceFilter.all,
                onTap: () {
                  setState(() => _sourceFilter = SearchSourceFilter.all);
                  _scheduleOnlineSearch(widget.query, immediate: true);
                },
              ),
              const SizedBox(width: 8),
              _buildFilterChip(
                label: 'En tu biblioteca',
                icon: Icons.library_music,
                selected: _sourceFilter == SearchSourceFilter.local,
                onTap: () => setState(() => _sourceFilter = SearchSourceFilter.local),
              ),
              const SizedBox(width: 8),
              _buildFilterChip(
                label: 'Online',
                icon: Icons.cloud_outlined,
                selected: _sourceFilter == SearchSourceFilter.online,
                onTap: () {
                  setState(() => _sourceFilter = SearchSourceFilter.online);
                  _scheduleOnlineSearch(widget.query, immediate: true);
                },
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              _buildFilterChip(
                label: 'Todo',
                activeBg: Colors.white,
                selected: _categoryFilter == SearchCategoryFilter.all,
                onTap: () => setState(() => _categoryFilter = SearchCategoryFilter.all),
              ),
              const SizedBox(width: 8),
              _buildFilterChip(
                label: 'Canciones',
                activeBg: Colors.white,
                selected: _categoryFilter == SearchCategoryFilter.songs,
                onTap: () => setState(() => _categoryFilter = SearchCategoryFilter.songs),
              ),
              const SizedBox(width: 8),
              _buildFilterChip(
                label: 'Artistas',
                activeBg: Colors.white,
                selected: _categoryFilter == SearchCategoryFilter.artists,
                onTap: () => setState(() => _categoryFilter = SearchCategoryFilter.artists),
              ),
              const SizedBox(width: 8),
              _buildFilterChip(
                label: 'Álbumes',
                activeBg: Colors.white,
                selected: _categoryFilter == SearchCategoryFilter.albums,
                onTap: () => setState(() => _categoryFilter = SearchCategoryFilter.albums),
              ),
              const SizedBox(width: 8),
              _buildFilterChip(
                label: 'Playlists',
                activeBg: Colors.white,
                selected: _categoryFilter == SearchCategoryFilter.playlists,
                onTap: () => setState(() => _categoryFilter = SearchCategoryFilter.playlists),
              ),
            ],
          ),
        ),
        if (showVersionRow) ...[
          const SizedBox(height: 8),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _buildFilterChip(
                  label: 'Todas las versiones',
                  icon: Icons.tune,
                  fontSize: 11.5,
                  activeBg: const Color(0xFF38BDF8),
                  selected: _versionFilter == SongVersionFilter.all,
                  onTap: () {
                    setState(() => _versionFilter = SongVersionFilter.all);
                    _fetchVariantTracksIfNeeded(widget.query);
                  },
                ),
                const SizedBox(width: 8),
                _buildFilterChip(
                  label: 'Original / Remaster',
                  icon: Icons.album_outlined,
                  fontSize: 11.5,
                  activeBg: const Color(0xFF38BDF8),
                  selected: _versionFilter == SongVersionFilter.original,
                  onTap: () {
                    setState(() => _versionFilter = SongVersionFilter.original);
                    _fetchVariantTracksIfNeeded(widget.query);
                  },
                ),
                const SizedBox(width: 8),
                _buildFilterChip(
                  label: 'Remix',
                  icon: Icons.autorenew,
                  fontSize: 11.5,
                  activeBg: const Color(0xFF38BDF8),
                  selected: _versionFilter == SongVersionFilter.remix,
                  onTap: () {
                    setState(() => _versionFilter = SongVersionFilter.remix);
                    _fetchVariantTracksIfNeeded(widget.query);
                  },
                ),
                const SizedBox(width: 8),
                _buildFilterChip(
                  label: 'Extendido',
                  icon: Icons.unfold_more,
                  fontSize: 11.5,
                  activeBg: const Color(0xFF38BDF8),
                  selected: _versionFilter == SongVersionFilter.extended,
                  onTap: () {
                    setState(() => _versionFilter = SongVersionFilter.extended);
                    _fetchVariantTracksIfNeeded(widget.query);
                  },
                ),
                const SizedBox(width: 8),
                _buildFilterChip(
                  label: 'Live / Directo',
                  icon: Icons.mic_external_on_outlined,
                  fontSize: 11.5,
                  activeBg: const Color(0xFF38BDF8),
                  selected: _versionFilter == SongVersionFilter.live,
                  onTap: () {
                    setState(() => _versionFilter = SongVersionFilter.live);
                    _fetchVariantTracksIfNeeded(widget.query);
                  },
                ),
                const SizedBox(width: 8),
                _buildFilterChip(
                  label: 'Speed Up / Slowed / 8D',
                  icon: Icons.speed,
                  fontSize: 11.5,
                  activeBg: const Color(0xFF38BDF8),
                  selected: _versionFilter == SongVersionFilter.speedSlow8d,
                  onTap: () {
                    setState(() => _versionFilter = SongVersionFilter.speedSlow8d);
                    _fetchVariantTracksIfNeeded(widget.query);
                  },
                ),
                const SizedBox(width: 8),
                _buildFilterChip(
                  label: 'Instrumental / Karaoke',
                  icon: Icons.piano,
                  fontSize: 11.5,
                  activeBg: const Color(0xFF38BDF8),
                  selected: _versionFilter == SongVersionFilter.instrumental,
                  onTap: () {
                    setState(() => _versionFilter = SongVersionFilter.instrumental);
                    _fetchVariantTracksIfNeeded(widget.query);
                  },
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildSectionTitle(String title, {VoidCallback? onShowAll}) {
    return Padding(
      padding: const EdgeInsets.only(top: 18, bottom: 10),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
          ),
          if (onShowAll != null)
            TextButton(
              style: TextButton.styleFrom(
                foregroundColor: Colors.grey[300],
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              onPressed: onShowAll,
              child: const Text(
                'Ver todo',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildHorizontalRow({
    required int itemCount,
    required double height,
    required IndexedWidgetBuilder itemBuilder,
  }) {
    return SizedBox(
      height: height,
      child: ScrollConfiguration(
        behavior: ScrollConfiguration.of(context).copyWith(
          scrollbars: false,
          dragDevices: {
            PointerDeviceKind.touch,
            PointerDeviceKind.mouse,
            PointerDeviceKind.trackpad,
          },
        ),
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
          itemCount: itemCount,
          separatorBuilder: (_, _) => const SizedBox(width: 12),
          itemBuilder: itemBuilder,
        ),
      ),
    );
  }

  Widget _buildVersionTag(String title, String album) {
    final badge = _versionBadgeLabel(_classifyTrackVersion(title, album));
    if (badge == null) return const SizedBox.shrink();

    return Container(
      margin: const EdgeInsets.only(right: 6),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
      decoration: BoxDecoration(
        color: const Color(0xFF38BDF8).withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(4),
        border: Border.all(
          color: const Color(0xFF38BDF8).withValues(alpha: 0.45),
          width: 0.8,
        ),
      ),
      child: Text(
        badge,
        style: const TextStyle(
          color: Color(0xFF7DD3FC),
          fontSize: 9.5,
          fontWeight: FontWeight.bold,
          letterSpacing: 0.4,
        ),
      ),
    );
  }

  Widget _buildLocalSongTile({
    required Song song,
    required int index,
    required List<Song> queue,
    required DownloaderService downloader,
    required bool isCurrent,
    required bool isPlaying,
  }) {
    final isLocal = _isSongLocal(song);
    final isDownloading = song.status == 'DOWNLOADING';

    final tile = GestureDetector(
      behavior: HitTestBehavior.opaque,
      onSecondaryTapDown: (details) {
        widget.onShowSongContextMenu(
          globalPosition: details.globalPosition,
          song: song,
        );
      },
      onLongPressStart: (details) {
        widget.onShowSongContextMenu(
          globalPosition: details.globalPosition,
          song: song,
        );
      },
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: () {
          if (isLocal) {
            widget.onPlayLocalSong(song, queue);
          } else if (!isDownloading) {
            downloader.downloadSingleSong(song);
          }
        },
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: isCurrent
                ? const Color(0xFF1DB954).withValues(alpha: 0.1)
                : const Color(0xFF181818),
            borderRadius: BorderRadius.circular(8),
            border: isCurrent ? Border.all(color: const Color(0xFF1DB954), width: 1.2) : null,
          ),
          child: Row(
            children: [
              SongCoverWidget(song: song, size: 42, borderRadius: 5),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      song.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: isCurrent ? const Color(0xFF1DB954) : Colors.white,
                        fontWeight: FontWeight.w600,
                        fontSize: 14,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Row(
                      children: [
                        _buildVersionTag(song.title, song.album),
                        Expanded(
                          child: Text(
                            '${song.artist}${song.album != 'Desconocido' && song.album != 'Spotify Import' ? ' • ${song.album}' : ''}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: Colors.grey, fontSize: 12),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              ListenableBuilder(
                listenable: downloader,
                builder: (context, _) {
                  final progress = downloader.getProgress(song.id);
                  if (isDownloading || progress > 0) {
                    return Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            value: progress > 0.05 ? progress : null,
                            strokeWidth: 2,
                            color: const Color(0xFF1DB954),
                          ),
                        ),
                        const SizedBox(width: 6),
                        InkWell(
                          onTap: () => downloader.cancelSongDownload(song.id),
                          child: const Icon(Icons.close, size: 16, color: Colors.redAccent),
                        ),
                      ],
                    );
                  }
                  return Icon(
                    isCurrent
                        ? (isPlaying ? Icons.equalizer : Icons.pause)
                        : (isLocal ? Icons.check_circle : Icons.cloud_download_outlined),
                    size: 18,
                    color: isLocal ? const Color(0xFF1DB954) : Colors.amber,
                  );
                },
              ),
              const SizedBox(width: 10),
              Text(
                _formatSeconds(song.durationSeconds),
                style: const TextStyle(color: Colors.grey, fontSize: 12),
              ),
              GestureDetector(
                onTapDown: (details) {
                  widget.onShowSongContextMenu(
                    globalPosition: details.globalPosition,
                    song: song,
                  );
                },
                child: const Padding(
                  padding: EdgeInsets.only(left: 6, top: 4, bottom: 4, right: 2),
                  child: Icon(Icons.more_vert, size: 18, color: Colors.grey),
                ),
              ),
            ],
          ),
        ),
      ),
    );

    return _wrapSwipeToQueue(
      swipeKey: 'search_local_song_${song.id}_$index',
      isLocal: isLocal,
      onSwipeQueue: () => widget.onAddSongToQueue(song, isLocal: isLocal),
      child: tile,
    );
  }

  Widget _buildOnlineTrackTile({
    required OnlineTrack track,
    required int index,
    required Song? matched,
    required DownloaderService downloader,
    required String? currentSongId,
  }) {
    final isLocal = matched != null && _isSongLocal(matched);
    final isDownloading = matched != null && matched.status == 'DOWNLOADING';
    final isCurrent = matched != null && matched.id == currentSongId;

    void openMenu(Offset globalPos) {
      if (matched != null) {
        widget.onShowSongContextMenu(globalPosition: globalPos, song: matched);
      } else {
        _showOnlineTrackContextMenu(globalPosition: globalPos, track: track);
      }
    }

    final tile = GestureDetector(
      behavior: HitTestBehavior.opaque,
      onSecondaryTapDown: (details) => openMenu(details.globalPosition),
      onLongPressStart: (details) => openMenu(details.globalPosition),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: () {
          if (isLocal) {
            widget.onPlayLocalSong(matched, [matched]);
          } else if (!isDownloading) {
            widget.onDownloadOnlineTrack(track);
          }
        },
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: isCurrent
                ? const Color(0xFF1DB954).withValues(alpha: 0.1)
                : const Color(0xFF181818),
            borderRadius: BorderRadius.circular(8),
            border: isCurrent ? Border.all(color: const Color(0xFF1DB954), width: 1.2) : null,
          ),
          child: Row(
            children: [
              SongCoverWidget(coverUrl: track.coverUrl, size: 42, borderRadius: 5),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      track.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: isCurrent ? const Color(0xFF1DB954) : Colors.white,
                        fontWeight: FontWeight.w600,
                        fontSize: 14,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Row(
                      children: [
                        _buildVersionTag(track.title, track.album),
                        Expanded(
                          child: Text(
                            '${track.artist} • ${track.album}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: Colors.grey, fontSize: 12),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              Text(
                _formatSeconds(track.durationSeconds),
                style: const TextStyle(color: Colors.grey, fontSize: 12),
              ),
              const SizedBox(width: 4),
              IconButton(
                tooltip: 'Añadir a una playlist',
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.playlist_add, size: 20, color: Colors.white70),
                onPressed: () => widget.onAddOnlineTrackToPlaylist(track),
              ),
              ListenableBuilder(
                listenable: downloader,
                builder: (context, _) {
                  final progress = matched != null ? downloader.getProgress(matched.id) : 0.0;
                  if (isDownloading || progress > 0) {
                    return Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            value: progress > 0.05 ? progress : null,
                            strokeWidth: 2,
                            color: const Color(0xFF1DB954),
                          ),
                        ),
                        if (matched != null)
                          IconButton(
                            tooltip: 'Cancelar descarga',
                            visualDensity: VisualDensity.compact,
                            icon: const Icon(Icons.close, size: 16, color: Colors.redAccent),
                            onPressed: () => downloader.cancelSongDownload(matched.id),
                          ),
                      ],
                    );
                  }

                  if (isLocal) {
                    return IconButton(
                      tooltip: 'Reproducir (en dispositivo)',
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.play_circle_fill, color: Color(0xFF1DB954), size: 22),
                      onPressed: () => widget.onPlayLocalSong(matched, [matched]),
                    );
                  }

                  return IconButton(
                    tooltip: 'Descargar canción',
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.download, color: Color(0xFF1DB954), size: 20),
                    onPressed: () => widget.onDownloadOnlineTrack(track),
                  );
                },
              ),
              GestureDetector(
                onTapDown: (details) => openMenu(details.globalPosition),
                child: const Padding(
                  padding: EdgeInsets.only(left: 2, top: 4, bottom: 4, right: 2),
                  child: Icon(Icons.more_vert, size: 18, color: Colors.grey),
                ),
              ),
            ],
          ),
        ),
      ),
    );

    return _wrapSwipeToQueue(
      swipeKey: 'search_online_song_${track.id}_$index',
      isLocal: isLocal,
      onSwipeQueue: () {
        if (matched != null) {
          widget.onAddSongToQueue(matched, isLocal: isLocal);
        } else {
          _notifyOnlineNotDownloaded(track.title);
        }
      },
      child: tile,
    );
  }

  List<OnlineTrack> _buildFilteredOnlineTracks() {
    final seenIds = <int>{};
    final merged = <OnlineTrack>[];

    for (final t in _onlineResults.tracks) {
      if (_matchesVersionFilter(t.title, t.album) && seenIds.add(t.id)) {
        merged.add(t);
      }
    }

    if (_versionFilter != SongVersionFilter.all &&
        _versionFilter != SongVersionFilter.original) {
      for (final t in _variantOnlineTracks) {
        if (_matchesVersionFilter(t.title, t.album) && seenIds.add(t.id)) {
          merged.add(t);
        }
      }
    }

    return merged;
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(playerStateStreamProvider);
    final audioService = ref.watch(audioPlayerProvider);
    final downloader = ref.watch(downloaderProvider);

    final trimmedQuery = widget.query.trim();
    final normQuery = AppDatabase.normalizeMusicText(trimmedQuery, isTitle: false);
    final cardWidth = widget.isMobile ? 130.0 : 150.0;

    final localSongs = normQuery.isEmpty
        ? const <Song>[]
        : widget.allLocalSongs.where((s) {
            final matchesQuery =
                AppDatabase.normalizeMusicText(s.title, isTitle: false).contains(normQuery) ||
                    AppDatabase.normalizeMusicText(s.artist, isTitle: false).contains(normQuery) ||
                    AppDatabase.normalizeMusicText(s.album, isTitle: false).contains(normQuery);
            if (!matchesQuery) return false;
            return _matchesVersionFilter(s.title, s.album);
          }).toList();

    final localPlaylists = normQuery.isEmpty
        ? const <Playlist>[]
        : widget.allLocalPlaylists
            .where((p) =>
                AppDatabase.normalizeMusicText(p.name, isTitle: false).contains(normQuery))
            .toList();

    final localAlbumsMap = <String, _LocalAlbumMatch>{};
    final localArtistsMap = <String, _LocalArtistMatch>{};
    if (normQuery.isNotEmpty) {
      for (final s in widget.allLocalSongs) {
        final album = s.album.trim();
        if (album.isNotEmpty &&
            album != 'Desconocido' &&
            album != 'Spotify Import' &&
            (AppDatabase.normalizeMusicText(album, isTitle: false).contains(normQuery) ||
                AppDatabase.normalizeMusicText(s.artist, isTitle: false).contains(normQuery))) {
          localAlbumsMap.putIfAbsent(
            album,
            () => _LocalAlbumMatch(
              name: album,
              artist: s.artist,
              coverUrl: s.coverUrl,
              localCoverPath: s.localCoverPath,
            ),
          );
        }

        final artist = s.artist.trim();
        if (artist.isNotEmpty &&
            artist.toLowerCase() != 'desconocido' &&
            artist.toLowerCase() != 'artista desconocido' &&
            AppDatabase.normalizeMusicText(artist, isTitle: false).contains(normQuery)) {
          final existing = localArtistsMap[artist];
          if (existing == null ||
              (existing.imageUrl == null && s.artistImageUrl != null)) {
            localArtistsMap[artist] = _LocalArtistMatch(
              name: artist,
              imageUrl: s.artistImageUrl ?? existing?.imageUrl,
              fallbackCoverUrl: s.coverUrl ?? existing?.fallbackCoverUrl,
            );
          }
        }
      }
    }

    final localAlbums = localAlbumsMap.values.toList();
    final localArtists = localArtistsMap.values.toList();
    final onlineTracks = _buildFilteredOnlineTracks();
    final onlineMatchMap = _buildOnlineToLocalMatchMap(
      onlineTracks: onlineTracks,
      localSongs: widget.allLocalSongs,
    );

    final showLocal = _sourceFilter != SearchSourceFilter.online;
    final showOnline = _sourceFilter != SearchSourceFilter.local;

    final showSongs = _categoryFilter == SearchCategoryFilter.all ||
        _categoryFilter == SearchCategoryFilter.songs;
    final showArtists = _categoryFilter == SearchCategoryFilter.all ||
        _categoryFilter == SearchCategoryFilter.artists;
    final showAlbums = _categoryFilter == SearchCategoryFilter.all ||
        _categoryFilter == SearchCategoryFilter.albums;
    final showPlaylists = _categoryFilter == SearchCategoryFilter.all ||
        _categoryFilter == SearchCategoryFilter.playlists;

    final hasLocalResults = (showSongs && localSongs.isNotEmpty) ||
        (showPlaylists && localPlaylists.isNotEmpty) ||
        (showAlbums && localAlbums.isNotEmpty) ||
        (showArtists && localArtists.isNotEmpty);

    final hasOnlineResults = (showSongs && onlineTracks.isNotEmpty) ||
        (showPlaylists && _onlineResults.playlists.isNotEmpty) ||
        (showAlbums && _onlineResults.albums.isNotEmpty) ||
        (showArtists && _onlineResults.artists.isNotEmpty);

    final int songPreviewCap = _categoryFilter == SearchCategoryFilter.songs ? 50 : 6;
    final bool anyOnlineLoading = _isLoadingOnline || _isLoadingVariant;
    final previewLocalSongs = localSongs.take(songPreviewCap).toList();
    final previewOnlineTracks = onlineTracks.take(songPreviewCap).toList();

    return Container(
      color: const Color(0xFF121212),
      padding: EdgeInsets.fromLTRB(
        widget.isMobile ? 12 : 24,
        widget.isMobile ? 10 : 18,
        widget.isMobile ? 12 : 24,
        12,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildFilterBars(),
          const SizedBox(height: 10),
          if (anyOnlineLoading && showOnline && trimmedQuery.length >= 2)
            const LinearProgressIndicator(
              minHeight: 2,
              color: Color(0xFF1DB954),
              backgroundColor: Color(0xFF282828),
            ),
          Expanded(
            child: trimmedQuery.isEmpty
                ? const Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.search, size: 54, color: Color(0xFF3E3E3E)),
                        SizedBox(height: 12),
                        Text(
                          'Busca canciones, artistas, álbumes o playlists',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: Colors.white70,
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        SizedBox(height: 6),
                        Text(
                          'Filtra por origen, categoría o tipo de versión (Remix, Live, Slowed, Instrumental...).',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: Colors.grey, fontSize: 13),
                        ),
                      ],
                    ),
                  )
                : ListView(
                    padding: const EdgeInsets.only(bottom: 24),
                    physics: const BouncingScrollPhysics(
                      parent: AlwaysScrollableScrollPhysics(),
                    ),
                    children: [
                      if (showLocal) ...[
                        if (_sourceFilter == SearchSourceFilter.all)
                          const Padding(
                            padding: EdgeInsets.only(top: 12, bottom: 2),
                            child: Row(
                              children: [
                                Icon(Icons.library_music, size: 16, color: Color(0xFF1DB954)),
                                SizedBox(width: 8),
                                Text(
                                  'EN TU BIBLIOTECA',
                                  style: TextStyle(
                                    color: Color(0xFF1DB954),
                                    fontSize: 12,
                                    fontWeight: FontWeight.bold,
                                    letterSpacing: 0.8,
                                  ),
                                ),
                              ],
                            ),
                          ),

                        if (!hasLocalResults && _sourceFilter == SearchSourceFilter.local)
                          const Padding(
                            padding: EdgeInsets.symmetric(vertical: 40),
                            child: Center(
                              child: Text(
                                'No se encontraron resultados en tu biblioteca con estos filtros.',
                                textAlign: TextAlign.center,
                                style: TextStyle(color: Colors.grey, fontSize: 14),
                              ),
                            ),
                          ),

                        if (showSongs && previewLocalSongs.isNotEmpty) ...[
                          _buildSectionTitle(
                            'Canciones',
                            onShowAll: (_categoryFilter == SearchCategoryFilter.all &&
                                    localSongs.length > songPreviewCap)
                                ? () => setState(
                                      () => _categoryFilter = SearchCategoryFilter.songs,
                                    )
                                : null,
                          ),
                          for (int i = 0; i < previewLocalSongs.length; i++)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 6),
                              child: _buildLocalSongTile(
                                song: previewLocalSongs[i],
                                index: i,
                                queue: localSongs,
                                downloader: downloader,
                                isCurrent: audioService.currentSong?.id == previewLocalSongs[i].id,
                                isPlaying: audioService.isPlaying,
                              ),
                            ),
                        ],

                        if (showPlaylists && localPlaylists.isNotEmpty) ...[
                          _buildSectionTitle('Playlists'),
                          _buildHorizontalRow(
                            itemCount: localPlaylists.length,
                            height: cardWidth + 56,
                            itemBuilder: (context, idx) {
                              final pl = localPlaylists[idx];
                              final plSongs = widget.playlistSongsMap[pl.id] ?? const [];
                              return _SearchMediaCard(
                                width: cardWidth,
                                onTap: () => widget.onOpenLocalPlaylist(pl),
                                onContextMenu: (pos) => widget.onShowPlaylistContextMenu(
                                  globalPosition: pos,
                                  playlist: pl,
                                ),
                                cover: PlaylistCoverWidget(
                                  customCoverPath: pl.customCoverPath,
                                  songs: plSongs,
                                  size: cardWidth - 20,
                                  borderRadius: 8,
                                ),
                                title: pl.name,
                                subtitle:
                                    '${plSongs.length} ${plSongs.length == 1 ? 'canción' : 'canciones'}',
                              );
                            },
                          ),
                        ],

                        if (showAlbums && localAlbums.isNotEmpty) ...[
                          _buildSectionTitle('Álbumes'),
                          _buildHorizontalRow(
                            itemCount: localAlbums.length,
                            height: cardWidth + 56,
                            itemBuilder: (context, idx) {
                              final album = localAlbums[idx];
                              return _SearchMediaCard(
                                width: cardWidth,
                                onTap: () => widget.onOpenLocalAlbum(album.name),
                                cover: SongCoverWidget(
                                  coverUrl: album.coverUrl,
                                  localCoverPath: album.localCoverPath,
                                  size: cardWidth - 20,
                                  borderRadius: 8,
                                  fallbackIcon: Icons.album,
                                ),
                                title: album.name,
                                subtitle: album.artist,
                              );
                            },
                          ),
                        ],

                        if (showArtists && localArtists.isNotEmpty) ...[
                          _buildSectionTitle('Artistas'),
                          _buildHorizontalRow(
                            itemCount: localArtists.length,
                            height: cardWidth + 56,
                            itemBuilder: (context, idx) {
                              final artist = localArtists[idx];
                              return _SearchMediaCard(
                                width: cardWidth,
                                centeredText: true,
                                onTap: () => widget.onOpenLocalArtist(artist.name),
                                cover: ArtistAvatarWidget(
                                  imageUrl: artist.imageUrl,
                                  fallbackCoverUrl: artist.fallbackCoverUrl,
                                  size: cardWidth - 20,
                                ),
                                title: artist.name,
                                subtitle: 'En tu biblioteca',
                              );
                            },
                          ),
                        ],
                      ],

                      if (showOnline) ...[
                        if (_sourceFilter == SearchSourceFilter.all && hasLocalResults)
                          const Padding(
                            padding: EdgeInsets.only(top: 20),
                            child: Divider(color: Color(0xFF282828)),
                          ),
                        const Padding(
                          padding: EdgeInsets.only(top: 12, bottom: 2),
                          child: Row(
                            children: [
                              Icon(Icons.cloud_outlined, size: 16, color: Colors.lightBlueAccent),
                              SizedBox(width: 8),
                              Text(
                                'EXPLORAR ONLINE',
                                style: TextStyle(
                                  color: Colors.lightBlueAccent,
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                  letterSpacing: 0.8,
                                ),
                              ),
                            ],
                          ),
                        ),

                        if (trimmedQuery.length < 2)
                          const Padding(
                            padding: EdgeInsets.symmetric(vertical: 20),
                            child: Text(
                              'Escribe al menos 2 caracteres para buscar en el catálogo online.',
                              style: TextStyle(color: Colors.grey, fontSize: 13),
                            ),
                          )
                        else if (_onlineError != null)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 20),
                            child: Row(
                              children: [
                                const Icon(Icons.wifi_off, color: Colors.amber, size: 20),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    _onlineError!,
                                    style: const TextStyle(color: Colors.grey, fontSize: 13),
                                  ),
                                ),
                                TextButton(
                                  onPressed: () => _runOnlineSearch(trimmedQuery),
                                  child: const Text('Reintentar'),
                                ),
                              ],
                            ),
                          )
                        else if (!anyOnlineLoading && !hasOnlineResults)
                          const Padding(
                            padding: EdgeInsets.symmetric(vertical: 24),
                            child: Text(
                              'No se encontraron resultados online con estos filtros.',
                              style: TextStyle(color: Colors.grey, fontSize: 13),
                            ),
                          ),

                        if (showSongs && previewOnlineTracks.isNotEmpty) ...[
                          _buildSectionTitle(
                            'Canciones online',
                            onShowAll: (_categoryFilter == SearchCategoryFilter.all &&
                                    onlineTracks.length > songPreviewCap)
                                ? () => setState(
                                      () => _categoryFilter = SearchCategoryFilter.songs,
                                    )
                                : null,
                          ),
                          for (int i = 0; i < previewOnlineTracks.length; i++)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 6),
                              child: _buildOnlineTrackTile(
                                track: previewOnlineTracks[i],
                                index: i,
                                matched: onlineMatchMap[previewOnlineTracks[i].id],
                                downloader: downloader,
                                currentSongId: audioService.currentSong?.id,
                              ),
                            ),
                        ],

                        if (showArtists && _onlineResults.artists.isNotEmpty) ...[
                          _buildSectionTitle('Artistas online'),
                          _buildHorizontalRow(
                            itemCount: _onlineResults.artists.length,
                            height: cardWidth + 56,
                            itemBuilder: (context, idx) {
                              final artist = _onlineResults.artists[idx];
                              return _SearchMediaCard(
                                width: cardWidth,
                                centeredText: true,
                                onTap: () => widget.onOpenOnlineCollection(
                                  OnlineCollectionTarget(
                                    type: OnlineCollectionType.artist,
                                    id: artist.id,
                                    title: artist.name,
                                    subtitle: 'Artista online',
                                    imageUrl: artist.imageUrl,
                                  ),
                                ),
                                cover: ArtistAvatarWidget(
                                  imageUrl: artist.imageUrl,
                                  size: cardWidth - 20,
                                ),
                                title: artist.name,
                                subtitle: 'Artista',
                              );
                            },
                          ),
                        ],

                        if (showAlbums && _onlineResults.albums.isNotEmpty) ...[
                          _buildSectionTitle('Álbumes online'),
                          _buildHorizontalRow(
                            itemCount: _onlineResults.albums.length,
                            height: cardWidth + 56,
                            itemBuilder: (context, idx) {
                              final album = _onlineResults.albums[idx];
                              return _SearchMediaCard(
                                width: cardWidth,
                                onTap: () => widget.onOpenOnlineCollection(
                                  OnlineCollectionTarget(
                                    type: OnlineCollectionType.album,
                                    id: album.id,
                                    title: album.title,
                                    subtitle: album.artist,
                                    imageUrl: album.coverUrl,
                                  ),
                                ),
                                cover: SongCoverWidget(
                                  coverUrl: album.coverUrl,
                                  size: cardWidth - 20,
                                  borderRadius: 8,
                                  fallbackIcon: Icons.album,
                                ),
                                title: album.title,
                                subtitle: album.artist,
                              );
                            },
                          ),
                        ],

                        if (showPlaylists && _onlineResults.playlists.isNotEmpty) ...[
                          _buildSectionTitle('Playlists online'),
                          _buildHorizontalRow(
                            itemCount: _onlineResults.playlists.length,
                            height: cardWidth + 56,
                            itemBuilder: (context, idx) {
                              final pl = _onlineResults.playlists[idx];
                              return _SearchMediaCard(
                                width: cardWidth,
                                onTap: () => widget.onOpenOnlineCollection(
                                  OnlineCollectionTarget(
                                    type: OnlineCollectionType.playlist,
                                    id: pl.id,
                                    title: pl.title,
                                    subtitle:
                                        '${pl.creator} • ${pl.trackCount} canciones',
                                    imageUrl: pl.coverUrl,
                                  ),
                                ),
                                onContextMenu: (pos) => _showOnlinePlaylistContextMenu(
                                  globalPosition: pos,
                                  playlist: pl,
                                ),
                                cover: SongCoverWidget(
                                  coverUrl: pl.coverUrl,
                                  size: cardWidth - 20,
                                  borderRadius: 8,
                                  fallbackIcon: Icons.queue_music,
                                ),
                                title: pl.title,
                                subtitle: pl.creator,
                              );
                            },
                          ),
                        ],
                      ],
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}

/// Vista de detalle para un Álbum, Artista o Playlist encontrado online
class OnlineCollectionDetailView extends ConsumerStatefulWidget {
  final OnlineCollectionTarget target;
  final List<Song> allLocalSongs;
  final bool isMobile;
  final VoidCallback onBack;
  final void Function(Song song, List<Song> queue) onPlayLocalSong;
  final Future<void> Function(OnlineTrack track) onDownloadOnlineTrack;
  final Future<void> Function(OnlineTrack track) onAddOnlineTrackToPlaylist;
  final Future<void> Function(OnlineCollectionTarget target, List<OnlineTrack> tracks)
      onImportCollectionAsPlaylist;
  final Future<void> Function(List<OnlineTrack> tracks) onDownloadAllTracks;
  final void Function(Song song, {required bool isLocal}) onAddSongToQueue;
  final Future<void> Function({required Offset globalPosition, required Song song})
      onShowSongContextMenu;

  const OnlineCollectionDetailView({
    super.key,
    required this.target,
    required this.allLocalSongs,
    required this.isMobile,
    required this.onBack,
    required this.onPlayLocalSong,
    required this.onDownloadOnlineTrack,
    required this.onAddOnlineTrackToPlaylist,
    required this.onImportCollectionAsPlaylist,
    required this.onDownloadAllTracks,
    required this.onAddSongToQueue,
    required this.onShowSongContextMenu,
  });

  @override
  ConsumerState<OnlineCollectionDetailView> createState() =>
      _OnlineCollectionDetailViewState();
}

class _OnlineCollectionDetailViewState
    extends ConsumerState<OnlineCollectionDetailView> {
  bool _isLoading = true;
  bool _isImportingAll = false;
  String? _error;
  List<OnlineTrack> _tracks = const [];

  @override
  void initState() {
    super.initState();
    _loadTracks();
  }

  @override
  void didUpdateWidget(covariant OnlineCollectionDetailView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.target.id != widget.target.id ||
        oldWidget.target.type != widget.target.type) {
      _loadTracks();
    }
  }

  Future<void> _loadTracks() async {
    setState(() {
      _isLoading = true;
      _error = null;
      _tracks = const [];
    });

    try {
      final service = ref.read(onlineSearchServiceProvider);
      final List<OnlineTrack> fetched;
      switch (widget.target.type) {
        case OnlineCollectionType.album:
          fetched = await service.fetchAlbumTracks(
            widget.target.id,
            albumTitle: widget.target.title,
            albumCoverUrl: widget.target.imageUrl,
          );
          break;
        case OnlineCollectionType.artist:
          fetched = await service.fetchArtistTopTracks(
            widget.target.id,
            artistImageUrl: widget.target.imageUrl,
          );
          break;
        case OnlineCollectionType.playlist:
          fetched = await service.fetchPlaylistTracks(widget.target.id);
          break;
      }

      if (!mounted) return;
      setState(() {
        _tracks = fetched;
        _isLoading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = 'No se pudieron cargar las canciones online.';
        _isLoading = false;
      });
    }
  }

  bool _isSongLocal(Song s) => s.localFilePath != null && s.status == 'LOCAL';

  String _formatSeconds(int totalSeconds) {
    if (totalSeconds <= 0) return '--:--';
    final min = totalSeconds ~/ 60;
    final sec = (totalSeconds % 60).toString().padLeft(2, '0');
    return '$min:$sec';
  }

  String _formatTotalDuration(List<OnlineTrack> list) {
    final totalSec = list.fold<int>(0, (sum, t) => sum + t.durationSeconds);
    final totalMin = totalSec ~/ 60;
    final hours = totalMin ~/ 60;
    final mins = totalMin % 60;
    return hours > 0 ? '$hours h $mins min' : '$mins min';
  }

  void _notifyOnlineNotDownloaded(String title) {
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        content: Text('Descarga "$title" primero para añadirla a la cola'),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  Future<void> _showOnlineTrackContextMenu({
    required Offset globalPosition,
    required OnlineTrack track,
  }) async {
    final overlay = Overlay.of(context).context.findRenderObject() as RenderBox;

    final action = await showMenu<String>(
      context: context,
      color: const Color(0xFF282828),
      position: RelativeRect.fromRect(
        globalPosition & const Size(40, 40),
        Offset.zero & overlay.size,
      ),
      items: const [
        PopupMenuItem(
          value: 'add_to_queue',
          child: Row(
            children: [
              Icon(Icons.add_to_queue, size: 18, color: Colors.grey),
              SizedBox(width: 10),
              Text('Añadir a la cola', style: TextStyle(color: Colors.grey)),
            ],
          ),
        ),
        PopupMenuItem(
          value: 'go_to_queue',
          child: Row(
            children: [
              Icon(Icons.queue_music, size: 18, color: Colors.white),
              SizedBox(width: 10),
              Text('Ir a la cola'),
            ],
          ),
        ),
        PopupMenuDivider(height: 8),
        PopupMenuItem(
          value: 'add_to_playlist',
          child: Row(
            children: [
              Icon(Icons.playlist_add, size: 18, color: Colors.white),
              SizedBox(width: 10),
              Text('Añadir a una playlist...'),
            ],
          ),
        ),
        PopupMenuItem(
          value: 'download',
          child: Row(
            children: [
              Icon(Icons.download, size: 18, color: Color(0xFF1DB954)),
              SizedBox(width: 10),
              Text('Descargar ahora'),
            ],
          ),
        ),
      ],
    );

    if (!mounted || action == null) return;

    if (action == 'add_to_queue') {
      _notifyOnlineNotDownloaded(track.title);
    } else if (action == 'go_to_queue') {
      await showQueueView(context);
    } else if (action == 'add_to_playlist') {
      await widget.onAddOnlineTrackToPlaylist(track);
    } else if (action == 'download') {
      await widget.onDownloadOnlineTrack(track);
    }
  }

  String get _badgeLabel {
    switch (widget.target.type) {
      case OnlineCollectionType.album:
        return 'ÁLBUM ONLINE';
      case OnlineCollectionType.artist:
        return 'ARTISTA ONLINE • POPULARES';
      case OnlineCollectionType.playlist:
        return 'PLAYLIST ONLINE';
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(playerStateStreamProvider);
    final audioService = ref.watch(audioPlayerProvider);
    final downloader = ref.watch(downloaderProvider);
    final coverSize = widget.isMobile ? 88.0 : 124.0;
    final detailMatchMap = _buildOnlineToLocalMatchMap(
      onlineTracks: _tracks,
      localSongs: widget.allLocalSongs,
    );

    return Container(
      color: const Color(0xFF121212),
      padding: EdgeInsets.all(widget.isMobile ? 12 : 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: EdgeInsets.all(widget.isMobile ? 12 : 16),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFF232323), Color(0xFF151515)],
              ),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                IconButton(
                  tooltip: 'Volver',
                  icon: const Icon(Icons.arrow_back, color: Colors.white),
                  onPressed: widget.onBack,
                ),
                const SizedBox(width: 6),
                if (widget.target.type == OnlineCollectionType.artist)
                  ArtistAvatarWidget(imageUrl: widget.target.imageUrl, size: coverSize)
                else
                  SongCoverWidget(
                    coverUrl: widget.target.imageUrl,
                    size: coverSize,
                    borderRadius: 8,
                    fallbackIcon: widget.target.type == OnlineCollectionType.album
                        ? Icons.album
                        : Icons.queue_music,
                  ),
                SizedBox(width: widget.isMobile ? 12 : 18),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _badgeLabel,
                        style: const TextStyle(
                          color: Colors.lightBlueAccent,
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          letterSpacing: 0.8,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        widget.target.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: widget.isMobile ? 20 : 28,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        _tracks.isNotEmpty
                            ? '${widget.target.subtitle} • ${_tracks.length} canciones • ${_formatTotalDuration(_tracks)}'
                            : widget.target.subtitle,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Colors.grey, fontSize: 12),
                      ),
                      if (_tracks.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            ElevatedButton.icon(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: const Color(0xFF1DB954),
                                foregroundColor: Colors.black,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 8,
                                ),
                              ),
                              onPressed: _isImportingAll
                                  ? null
                                  : () async {
                                      setState(() => _isImportingAll = true);
                                      try {
                                        await widget.onImportCollectionAsPlaylist(
                                          widget.target,
                                          _tracks,
                                        );
                                      } finally {
                                        if (mounted) {
                                          setState(() => _isImportingAll = false);
                                        }
                                      }
                                    },
                              icon: _isImportingAll
                                  ? const SizedBox(
                                      width: 14,
                                      height: 14,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: Colors.black,
                                      ),
                                    )
                                  : const Icon(Icons.playlist_add_check, size: 18),
                              label: const Text(
                                'Guardar como Playlist',
                                style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                              ),
                            ),
                            OutlinedButton.icon(
                              style: OutlinedButton.styleFrom(
                                foregroundColor: Colors.white,
                                side: const BorderSide(color: Color(0xFF3E3E3E)),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 8,
                                ),
                              ),
                              onPressed: () => widget.onDownloadAllTracks(_tracks),
                              icon: const Icon(
                                Icons.download_for_offline,
                                size: 18,
                                color: Color(0xFF1DB954),
                              ),
                              label: const Text(
                                'Descargar todas',
                                style: TextStyle(fontSize: 12),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Expanded(
            child: _isLoading
                ? const Center(child: CircularProgressIndicator())
                : _error != null
                    ? Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(_error!, style: const TextStyle(color: Colors.grey)),
                            const SizedBox(height: 8),
                            ElevatedButton(
                              onPressed: _loadTracks,
                              child: const Text('Reintentar'),
                            ),
                          ],
                        ),
                      )
                    : _tracks.isEmpty
                        ? const Center(
                            child: Text(
                              'No hay canciones disponibles.',
                              style: TextStyle(color: Colors.grey),
                            ),
                          )
                        : ListView.separated(
                            itemCount: _tracks.length,
                            separatorBuilder: (_, _) =>
                                const Divider(height: 1, color: Color(0xFF242424)),
                            itemBuilder: (context, index) {
                              final track = _tracks[index];
                              final matched = detailMatchMap[track.id];
                              final isLocal = matched != null && _isSongLocal(matched);
                              final isDownloading =
                                  matched != null && matched.status == 'DOWNLOADING';
                              final isCurrent = matched != null &&
                                  matched.id == audioService.currentSong?.id;

                              void openMenu(Offset globalPos) {
                                if (matched != null) {
                                  widget.onShowSongContextMenu(
                                    globalPosition: globalPos,
                                    song: matched,
                                  );
                                } else {
                                  _showOnlineTrackContextMenu(
                                    globalPosition: globalPos,
                                    track: track,
                                  );
                                }
                              }

                              final row = GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onSecondaryTapDown: (details) => openMenu(details.globalPosition),
                                onLongPressStart: (details) => openMenu(details.globalPosition),
                                child: InkWell(
                                  onTap: () {
                                    if (isLocal) {
                                      widget.onPlayLocalSong(matched, [matched]);
                                    } else if (!isDownloading) {
                                      widget.onDownloadOnlineTrack(track);
                                    }
                                  },
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 8,
                                    ),
                                    child: Row(
                                      children: [
                                        SizedBox(
                                          width: 28,
                                          child: Text(
                                            '${index + 1}',
                                            style: const TextStyle(
                                              color: Colors.grey,
                                              fontSize: 13,
                                            ),
                                          ),
                                        ),
                                        SongCoverWidget(
                                          coverUrl: track.coverUrl,
                                          size: 40,
                                          borderRadius: 5,
                                        ),
                                        const SizedBox(width: 12),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                track.title,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  color: isCurrent
                                                      ? const Color(0xFF1DB954)
                                                      : Colors.white,
                                                  fontWeight: FontWeight.w500,
                                                  fontSize: 14,
                                                ),
                                              ),
                                              const SizedBox(height: 2),
                                              Text(
                                                track.artist,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: const TextStyle(
                                                  color: Colors.grey,
                                                  fontSize: 12,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        Text(
                                          _formatSeconds(track.durationSeconds),
                                          style: const TextStyle(
                                            color: Colors.grey,
                                            fontSize: 12,
                                          ),
                                        ),
                                        const SizedBox(width: 4),
                                        IconButton(
                                          tooltip: 'Añadir a una playlist',
                                          visualDensity: VisualDensity.compact,
                                          icon: const Icon(
                                            Icons.playlist_add,
                                            size: 20,
                                            color: Colors.white70,
                                          ),
                                          onPressed: () =>
                                              widget.onAddOnlineTrackToPlaylist(track),
                                        ),
                                        ListenableBuilder(
                                          listenable: downloader,
                                          builder: (context, _) {
                                            final progress = matched != null
                                                ? downloader.getProgress(matched.id)
                                                : 0.0;
                                            if (isDownloading || progress > 0) {
                                              return SizedBox(
                                                width: 24,
                                                height: 24,
                                                child: Center(
                                                  child: SizedBox(
                                                    width: 16,
                                                    height: 16,
                                                    child: CircularProgressIndicator(
                                                      value:
                                                          progress > 0.05 ? progress : null,
                                                      strokeWidth: 2,
                                                      color: const Color(0xFF1DB954),
                                                    ),
                                                  ),
                                                ),
                                              );
                                            }
                                            if (isLocal) {
                                              return IconButton(
                                                tooltip: 'Reproducir (en dispositivo)',
                                                visualDensity: VisualDensity.compact,
                                                icon: const Icon(
                                                  Icons.play_circle_fill,
                                                  color: Color(0xFF1DB954),
                                                  size: 22,
                                                ),
                                                onPressed: () => widget.onPlayLocalSong(
                                                  matched,
                                                  [matched],
                                                ),
                                              );
                                            }
                                            return IconButton(
                                              tooltip: 'Descargar canción',
                                              visualDensity: VisualDensity.compact,
                                              icon: const Icon(
                                                Icons.download,
                                                color: Color(0xFF1DB954),
                                                size: 20,
                                              ),
                                              onPressed: () =>
                                                  widget.onDownloadOnlineTrack(track),
                                            );
                                          },
                                        ),
                                        GestureDetector(
                                          onTapDown: (details) => openMenu(details.globalPosition),
                                          child: const Padding(
                                            padding: EdgeInsets.only(
                                              left: 2,
                                              top: 4,
                                              bottom: 4,
                                              right: 2,
                                            ),
                                            child: Icon(
                                              Icons.more_vert,
                                              size: 18,
                                              color: Colors.grey,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              );

                              if (!Platform.isAndroid) return row;

                              return Dismissible(
                                key: ValueKey('detail_swipe_${track.id}_$index'),
                                direction: DismissDirection.startToEnd,
                                dismissThresholds: const {
                                  DismissDirection.startToEnd: 0.22,
                                },
                                movementDuration: const Duration(milliseconds: 200),
                                background: Container(
                                  color: isLocal
                                      ? const Color(0xFF1DB954)
                                      : const Color(0xFF3A3A3A),
                                  alignment: Alignment.centerLeft,
                                  padding: const EdgeInsets.symmetric(horizontal: 20),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        Icons.queue_music,
                                        color: isLocal ? Colors.black : Colors.white70,
                                        size: 24,
                                      ),
                                      const SizedBox(width: 10),
                                      Text(
                                        isLocal ? 'Añadir a la cola' : 'No descargada',
                                        style: TextStyle(
                                          color: isLocal ? Colors.black : Colors.white70,
                                          fontWeight: FontWeight.bold,
                                          fontSize: 13,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                confirmDismiss: (_) async {
                                  if (matched != null) {
                                    widget.onAddSongToQueue(matched, isLocal: isLocal);
                                  } else {
                                    _notifyOnlineNotDownloaded(track.title);
                                  }
                                  return false;
                                },
                                child: row,
                              );
                            },
                          ),
          ),
        ],
      ),
    );
  }
}

class _SearchMediaCard extends StatefulWidget {
  final double width;
  final Widget cover;
  final String title;
  final String subtitle;
  final bool centeredText;
  final VoidCallback onTap;
  final ValueChanged<Offset>? onContextMenu;

  const _SearchMediaCard({
    required this.width,
    required this.cover,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.centeredText = false,
    this.onContextMenu,
  });

  @override
  State<_SearchMediaCard> createState() => _SearchMediaCardState();
}

class _SearchMediaCardState extends State<_SearchMediaCard> {
  bool _isHovered = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _isHovered = true),
      onExit: (_) => setState(() => _isHovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        onSecondaryTapDown: widget.onContextMenu == null
            ? null
            : (details) => widget.onContextMenu!(details.globalPosition),
        onLongPressStart: widget.onContextMenu == null
            ? null
            : (details) => widget.onContextMenu!(details.globalPosition),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          width: widget.width,
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: _isHovered ? const Color(0xFF282828) : const Color(0xFF181818),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Column(
            crossAxisAlignment:
                widget.centeredText ? CrossAxisAlignment.center : CrossAxisAlignment.start,
            children: [
              widget.cover,
              const SizedBox(height: 10),
              Text(
                widget.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: widget.centeredText ? TextAlign.center : TextAlign.start,
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 13,
                  color: Colors.white,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                widget.subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: widget.centeredText ? TextAlign.center : TextAlign.start,
                style: const TextStyle(color: Colors.grey, fontSize: 11),
              ),
            ],
          ),
        ),
      ),
    );
  }
}