import 'dart:async';
import 'dart:io';
import 'package:drift/drift.dart' show Value;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:uuid/uuid.dart';
import '../data/database.dart';
import '../services/app_localizations.dart';
import '../services/app_settings_service.dart';
import '../services/audio_player_service.dart';
import '../services/downloader_service.dart';
import '../services/online_search_service.dart';
import '../state/providers.dart';
import 'cover_widgets.dart';
import 'desktop_title_bar.dart';
import 'home_hub_view.dart';
import 'lyrics_view.dart';
import 'now_playing_panel.dart';
import 'player_bar.dart';
import 'queue_sheet.dart';
import 'search_view.dart';
import 'settings_view.dart';

enum SortField { title, artist, album, duration, addedDate }
enum SelectedView { home, library, playlist, album, artist, search, onlineDetail, lyrics, settings }
enum StatusFilter { all, local, pending }
enum PlaylistSidebarViewMode { list, grid }

class _NavEntry {
  final SelectedView view;
  final HomeSectionType? expandedHomeSection;
  final SettingsSection? settingsSection;
  final String? playlistId;
  final String? albumName;
  final String? artistName;
  final OnlineCollectionTarget? onlineTarget;
  final String? globalSearchQuery;

  const _NavEntry({
    required this.view,
    this.expandedHomeSection,
    this.settingsSection,
    this.playlistId,
    this.albumName,
    this.artistName,
    this.onlineTarget,
    this.globalSearchQuery,
  });

  bool isSameDestination(_NavEntry other) {
    return view == other.view &&
        expandedHomeSection == other.expandedHomeSection &&
        settingsSection == other.settingsSection &&
        playlistId == other.playlistId &&
        albumName == other.albumName &&
        artistName == other.artistName &&
        onlineTarget?.type == other.onlineTarget?.type &&
        onlineTarget?.id == other.onlineTarget?.id;
  }
}

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> with WidgetsBindingObserver {
  static final RegExp _leadingSymbolsRegex = RegExp(r'^[^\p{L}\p{N}]+', unicode: true);
  static final RegExp _firstAlphaNumRegex = RegExp(r'[\p{L}\p{N}]', unicode: true);
  static final RegExp _digitRegex = RegExp(r'^\p{N}$', unicode: true);
  static final RegExp _latinCombiningMarksRegex = RegExp(r'([A-Za-z])[\u0300-\u036f]+');

  static const Map<String, String> _latinAccentMap = {
    'á': 'a', 'à': 'a', 'ä': 'a', 'â': 'a', 'ã': 'a', 'å': 'a', 'ā': 'a', 'ă': 'a', 'ą': 'a',
    'Á': 'A', 'À': 'A', 'Ä': 'A', 'Â': 'A', 'Ã': 'A', 'Å': 'A', 'Ā': 'A', 'Ă': 'A', 'Ą': 'A',
    'é': 'e', 'è': 'e', 'ë': 'e', 'ê': 'e', 'ē': 'e', 'ĕ': 'e', 'ė': 'e', 'ę': 'e', 'ě': 'e',
    'É': 'E', 'È': 'E', 'Ë': 'E', 'Ê': 'E', 'Ē': 'E', 'Ĕ': 'E', 'Ė': 'E', 'Ę': 'E', 'Ě': 'E',
    'í': 'i', 'ì': 'i', 'ï': 'i', 'î': 'i', 'ĩ': 'i', 'ī': 'i', 'ĭ': 'i', 'į': 'i', 'ı': 'i',
    'Í': 'I', 'Ì': 'I', 'Ï': 'I', 'Î': 'I', 'Ĩ': 'I', 'Ī': 'I', 'Ĭ': 'I', 'Į': 'I', 'İ': 'I',
    'ó': 'o', 'ò': 'o', 'ö': 'o', 'ô': 'o', 'õ': 'o', 'ø': 'o', 'ō': 'o', 'ŏ': 'o', 'ő': 'o',
    'Ó': 'O', 'Ò': 'O', 'Ö': 'O', 'Ô': 'O', 'Õ': 'O', 'Ø': 'O', 'Ō': 'O', 'Ŏ': 'O', 'Ő': 'O',
    'ú': 'u', 'ù': 'u', 'ü': 'u', 'û': 'u', 'ũ': 'u', 'ū': 'u', 'ŭ': 'u', 'ů': 'u', 'ű': 'u', 'ų': 'u',
    'Ú': 'U', 'Ù': 'U', 'Ü': 'U', 'Û': 'U', 'Ũ': 'U', 'Ū': 'U', 'Ŭ': 'U', 'Ů': 'U', 'Ű': 'U', 'Ų': 'U',
    'ý': 'y', 'ÿ': 'y', 'ŷ': 'y',
    'Ý': 'Y', 'Ÿ': 'Y', 'Ŷ': 'Y',
    'ç': 'c', 'ć': 'c', 'ĉ': 'c', 'ċ': 'c', 'č': 'c',
    'Ç': 'C', 'Ć': 'C', 'Ĉ': 'C', 'Ċ': 'C', 'Č': 'C',
    'ś': 's', 'ŝ': 's', 'ş': 's', 'š': 's',
    'Ś': 'S', 'Ŝ': 'S', 'Ş': 'S', 'Š': 'S',
    'ź': 'z', 'ż': 'z', 'ž': 'z',
    'Ź': 'Z', 'Ż': 'Z', 'Ž': 'Z',
    'ł': 'l', 'Ł': 'L',
    'đ': 'd', 'Đ': 'D',
    'ď': 'd', 'Ď': 'D',
    'ğ': 'g', 'Ğ': 'G',
    'ř': 'r', 'Ř': 'R',
    'ť': 't', 'Ť': 'T',
    'ň': 'n', 'Ň': 'N',
    'ń': 'n', 'Ń': 'N',
  };

  static const double _minLeftWidth = 200.0;
  static const double _maxLeftWidth = 420.0;
  static const double _minRightWidth = 220.0;
  static const double _maxRightWidth = 420.0;
  static const double _minCenterWidth = 380.0;

  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  bool _isDrawerOpen = false;

  bool _isScanning = false;
  bool _isImporting = false;
  String _searchQuery = '';
  String _globalSearchQuery = '';
  SortField _sortField = SortField.title;
  bool _isAscending = true;
  SelectedView _currentView = SelectedView.home;
  StatusFilter _statusFilter = StatusFilter.all;
  HomeSectionType? _expandedHomeSection;
  SettingsSection? _activeSettingsSection;
  String? _selectedPlaylistId;
  String? _selectedAlbumName;
  String? _selectedArtistName;
  OnlineCollectionTarget? _onlineTarget;

  PlaylistSidebarViewMode _playlistViewMode = PlaylistSidebarViewMode.list;
  final Set<String> _expandedFolderIds = {};
  String? _openedGridFolderId;

  final List<_NavEntry> _backStack = [];
  final List<_NavEntry> _forwardStack = [];

  double _leftSidebarWidth = 260.0;
  double _rightPanelWidth = 280.0;
  double _dragStartLeftWidth = 260.0;
  double _dragStartRightWidth = 280.0;

  final TextEditingController _searchController = TextEditingController();
  final TextEditingController _globalSearchController = TextEditingController();
  final FocusNode _globalSearchFocusNode = FocusNode();
  final ScrollController _songListScrollController = ScrollController();
  final _uuid = const Uuid();
  StreamSubscription<String>? _playerErrorSub;

  double _targetScrollOffset = 0.0;
  bool _isSmoothScrolling = false;
  int _smoothScrollToken = 0;

  Color get _accent => Theme.of(context).colorScheme.primary;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await ref.read(databaseProvider).relinkCloudSongsWithLocal();
      final settings = ref.read(appSettingsProvider);
      if (settings.autoEnrichMetadata) {
        unawaited(ref.read(metadataServiceProvider).enrichMissingMetadata());
      }

      _playerErrorSub = ref.read(audioPlayerProvider).errorStream.listen((message) {
        if (!mounted) return;
        final messenger = ScaffoldMessenger.of(context);
        messenger.hideCurrentSnackBar();
        messenger.showSnackBar(
          SnackBar(
            content: Text(message),
            backgroundColor: Colors.redAccent.shade700,
            duration: const Duration(seconds: 4),
          ),
        );
      });

      if (Platform.isAndroid) {
        final notifStatus = await Permission.notification.status;
        if (notifStatus.isDenied) {
          await Permission.notification.request();
        }
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      ref.read(audioPlayerProvider).saveStateNow();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _playerErrorSub?.cancel();
    _searchController.dispose();
    _globalSearchController.dispose();
    _globalSearchFocusNode.dispose();
    _songListScrollController.dispose();
    super.dispose();
  }

  void _showTimedSnackBar(
    String message, {
    Duration duration = const Duration(seconds: 2),
    SnackBarAction? action,
    Color? backgroundColor,
  }) {
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    final controller = messenger.showSnackBar(
      SnackBar(
        content: Text(message),
        duration: duration,
        backgroundColor: backgroundColor,
        action: action,
      ),
    );
    if (action != null) {
      Future.delayed(duration, () {
        try {
          controller.close();
        } catch (_) {}
      });
    }
  }

  _NavEntry _currentNavEntry() {
    return _NavEntry(
      view: _currentView,
      expandedHomeSection: _expandedHomeSection,
      settingsSection: _currentView == SelectedView.settings ? _activeSettingsSection : null,
      playlistId: _selectedPlaylistId,
      albumName: _selectedAlbumName,
      artistName: _selectedArtistName,
      onlineTarget: _onlineTarget,
      globalSearchQuery: _currentView == SelectedView.search ? _globalSearchQuery : null,
    );
  }

  void _applyNavEntry(_NavEntry entry) {
    setState(() {
      _currentView = entry.view;
      _expandedHomeSection = entry.expandedHomeSection;
      _activeSettingsSection = entry.settingsSection;
      _selectedPlaylistId = entry.playlistId;
      _selectedAlbumName = entry.albumName;
      _selectedArtistName = entry.artistName;
      _onlineTarget = entry.onlineTarget;
      if (entry.view == SelectedView.search && entry.globalSearchQuery != null) {
        _globalSearchQuery = entry.globalSearchQuery!;
        if (_globalSearchController.text != _globalSearchQuery) {
          _globalSearchController.text = _globalSearchQuery;
          _globalSearchController.selection = TextSelection.collapsed(
            offset: _globalSearchQuery.length,
          );
        }
      }
    });
    _resetScrollPosition();
  }

  void _navigateTo(_NavEntry next) {
    final current = _currentNavEntry();
    if (current.isSameDestination(next)) return;

    _backStack.add(current);
    if (_backStack.length > 50) {
      _backStack.removeAt(0);
    }
    _forwardStack.clear();
    _applyNavEntry(next);
  }

  void _goBack() {
    if (_backStack.isEmpty) return;
    _forwardStack.add(_currentNavEntry());
    final previous = _backStack.removeLast();
    _applyNavEntry(previous);
  }

  void _goForward() {
    if (_forwardStack.isEmpty) return;
    _backStack.add(_currentNavEntry());
    final next = _forwardStack.removeLast();
    _applyNavEntry(next);
  }

  void _handleMouseNavigation(PointerDownEvent event) {
    if (!Platform.isWindows && !Platform.isLinux && !Platform.isMacOS) return;
    if (event.kind != PointerDeviceKind.mouse) return;

    if ((event.buttons & kBackMouseButton) != 0) {
      _goBack();
    } else if ((event.buttons & kForwardMouseButton) != 0) {
      _goForward();
    }
  }

  void _openSettingsSection(SettingsSection? section) {
    _navigateTo(
      _NavEntry(
        view: SelectedView.settings,
        settingsSection: section,
      ),
    );
  }

  void _toggleSettingsView() {
    if (_currentView == SelectedView.settings) {
      if (_activeSettingsSection != null) {
        _openSettingsSection(null);
      } else if (_backStack.isNotEmpty) {
        _goBack();
      } else {
        _navigateTo(const _NavEntry(view: SelectedView.home));
      }
    } else {
      _navigateTo(const _NavEntry(view: SelectedView.settings));
    }
  }

  void _closeSettingsView() {
    if (_activeSettingsSection != null) {
      if (_backStack.isNotEmpty &&
          _backStack.last.view == SelectedView.settings &&
          _backStack.last.settingsSection == null) {
        _goBack();
      } else {
        _navigateTo(const _NavEntry(view: SelectedView.settings));
      }
      return;
    }

    if (_backStack.isNotEmpty) {
      _goBack();
    } else {
      _navigateTo(const _NavEntry(view: SelectedView.home));
    }
  }

  void _toggleLyricsView() {
    if (_currentView == SelectedView.lyrics) {
      _closeLyricsView();
    } else {
      _navigateTo(const _NavEntry(view: SelectedView.lyrics));
    }
  }

  void _closeLyricsView() {
    if (_backStack.isNotEmpty) {
      _goBack();
    } else {
      _navigateTo(const _NavEntry(view: SelectedView.home));
    }
  }

  void _openSearch({bool requestFocus = true}) {
    if (_currentView != SelectedView.search) {
      _navigateTo(
        _NavEntry(
          view: SelectedView.search,
          globalSearchQuery: _globalSearchQuery,
        ),
      );
    }
    if (requestFocus) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _globalSearchFocusNode.requestFocus();
      });
    }
  }

  void _onGlobalSearchChanged(String value) {
    if (_currentView != SelectedView.search) {
      _navigateTo(_NavEntry(view: SelectedView.search, globalSearchQuery: value));
    }
    setState(() => _globalSearchQuery = value);
  }

  void _clearGlobalSearch() {
    _globalSearchController.clear();
    setState(() => _globalSearchQuery = '');
    _globalSearchFocusNode.requestFocus();
  }

  void _openHomeSection(HomeSectionType? section) {
    _navigateTo(
      _NavEntry(
        view: SelectedView.home,
        expandedHomeSection: section,
      ),
    );
  }

  void _openPlaylist(Playlist pl) {
    _navigateTo(
      _NavEntry(
        view: SelectedView.playlist,
        playlistId: pl.id,
      ),
    );
  }

  void _openAlbum(String albumName) {
    _navigateTo(
      _NavEntry(
        view: SelectedView.album,
        albumName: albumName,
      ),
    );
  }

  void _openArtist(String artistName) {
    _navigateTo(
      _NavEntry(
        view: SelectedView.artist,
        artistName: artistName,
      ),
    );
  }

  void _openOnlineCollection(OnlineCollectionTarget target) {
    _navigateTo(
      _NavEntry(
        view: SelectedView.onlineDetail,
        onlineTarget: target,
      ),
    );
  }

  void _openCurrentPlaybackContext(List<Playlist> allPlaylists) {
    final audio = ref.read(audioPlayerProvider);
    final id = audio.currentContextId;

    switch (audio.currentContextType) {
      case PlaybackContextType.playlist:
        if (id != null && allPlaylists.any((p) => p.id == id)) {
          _navigateTo(_NavEntry(view: SelectedView.playlist, playlistId: id));
          return;
        }
        break;
      case PlaybackContextType.album:
        if (id != null && id.isNotEmpty) {
          _openAlbum(id);
          return;
        }
        break;
      case PlaybackContextType.artist:
        if (id != null && id.isNotEmpty) {
          _openArtist(id);
          return;
        }
        break;
      case PlaybackContextType.search:
        _openSearch(requestFocus: false);
        return;
      case PlaybackContextType.recents:
        _openHomeSection(HomeSectionType.recents);
        return;
      case PlaybackContextType.onlineDetail:
        if (_onlineTarget != null) {
          _openOnlineCollection(_onlineTarget!);
          return;
        }
        break;
      case PlaybackContextType.library:
        break;
    }

    for (final pl in allPlaylists) {
      if (pl.name == audio.currentContextName) {
        _openPlaylist(pl);
        return;
      }
    }
    _navigateTo(const _NavEntry(view: SelectedView.library));
  }

  Future<Song> _ensureOnlineTrackInDb(OnlineTrack track) async {
    final db = ref.read(databaseProvider);
    final existing = await db.findMatchingSong(
      track.title,
      track.artist,
      durationSeconds: track.durationSeconds,
      album: track.album,
      requireAlbumMatchIfKnown: true,
    );

    if (existing != null) {
      final needsAlbum = existing.album == 'Spotify Import' || existing.album == 'Desconocido';
      final hasAlbum = track.album.isNotEmpty && track.album != 'Desconocido';
      if ((needsAlbum && hasAlbum) ||
          (existing.coverUrl == null && track.coverUrl != null) ||
          (existing.artistImageUrl == null && track.artistImageUrl != null)) {
        await db.updateSongMetadata(
          songId: existing.id,
          album: (needsAlbum && hasAlbum) ? track.album : null,
          coverUrl: existing.coverUrl == null ? track.coverUrl : null,
          artistImageUrl: existing.artistImageUrl == null ? track.artistImageUrl : null,
        );
      }
      return (await db.getSongById(existing.id)) ?? existing;
    }

    final newId = _uuid.v4();
    await db.upsertSong(
      SongsCompanion.insert(
        id: newId,
        title: track.title,
        artist: track.artist,
        album: Value(track.album),
        durationSeconds: Value(track.durationSeconds),
        coverUrl: Value(track.coverUrl),
        artistImageUrl: Value(track.artistImageUrl),
        status: const Value('CLOUD_ONLY'),
        updatedAt: Value(DateTime.now()),
      ),
    );

    return (await db.getSongById(newId))!;
  }

  Future<void> _downloadOnlineTrack(OnlineTrack track) async {
    final song = await _ensureOnlineTrackInDb(track);
    final lang = ref.read(appSettingsProvider).language;
    if (_isSongLocal(song)) {
      await ref.read(audioPlayerProvider).playSong(
            song,
            currentQueue: [song],
            contextName: AppStrings.t(lang, 'search'),
            contextType: PlaybackContextType.search,
          );
      return;
    }
    _showTimedSnackBar('Descargando: ${song.title}...');
    await ref.read(downloaderProvider).downloadSingleSong(song);
  }

  Future<void> _addOnlineTrackToPlaylist(
    OnlineTrack track,
    List<Playlist> allPlaylists,
  ) async {
    if (allPlaylists.isEmpty) {
      _showTimedSnackBar('Crea primero una playlist en el menú lateral');
      return;
    }
    final song = await _ensureOnlineTrackInDb(track);
    if (!mounted) return;
    await _showAddToPlaylistDialog(song, allPlaylists);
  }

  Future<void> _importOnlineCollectionAsPlaylist(
    OnlineCollectionTarget target,
    List<OnlineTrack> tracks,
  ) async {
    if (tracks.isEmpty) return;
    final db = ref.read(databaseProvider);
    final playlistId = _uuid.v4();
    await db.createOrUpdatePlaylist(
      PlaylistsCompanion.insert(
        id: playlistId,
        name: target.title,
        updatedAt: Value(DateTime.now()),
      ),
    );

    for (final track in tracks) {
      final song = await _ensureOnlineTrackInDb(track);
      await db.addSongToPlaylist(playlistId, song.id);
    }

    _showTimedSnackBar(
      'Playlist "${target.title}" guardada (${tracks.length})',
      duration: const Duration(seconds: 3),
      action: SnackBarAction(
        label: 'Abrir',
        textColor: _accent,
        onPressed: () {
          _navigateTo(_NavEntry(view: SelectedView.playlist, playlistId: playlistId));
        },
      ),
    );
  }

  Future<void> _importOnlineCollectionByTarget(OnlineCollectionTarget target) async {
    _showTimedSnackBar('Guardando playlist "${target.title}"...');
    try {
      final service = ref.read(onlineSearchServiceProvider);
      final tracks = await service.fetchPlaylistTracks(target.id);
      if (tracks.isEmpty) {
        _showTimedSnackBar('No se encontraron canciones en "${target.title}"');
        return;
      }
      await _importOnlineCollectionAsPlaylist(target, tracks);
    } catch (_) {
      _showTimedSnackBar('No se pudo guardar la playlist online');
    }
  }

  Future<void> _downloadAllOnlineTracks(List<OnlineTrack> tracks) async {
    if (tracks.isEmpty) return;
    final ensured = <Song>[];
    for (final track in tracks) {
      ensured.add(await _ensureOnlineTrackInDb(track));
    }
    final pending = ensured.where((s) => !_isSongLocal(s)).toList();
    if (pending.isEmpty) {
      _showTimedSnackBar('Todas esas canciones ya están en tu dispositivo');
      return;
    }
    _showTimedSnackBar('Descargando ${pending.length} canciones...');
    await ref.read(downloaderProvider).downloadPendingSongs(pending);
  }

  void _cancelWheelAnimation() {
    _isSmoothScrolling = false;
    _smoothScrollToken++;
  }

  void _resetScrollPosition() {
    _cancelWheelAnimation();
    _targetScrollOffset = 0.0;
    if (_songListScrollController.hasClients) {
      _songListScrollController.jumpTo(0.0);
    }
  }

  void _handleDesktopPointerSignal(PointerSignalEvent event) {
    if (!Platform.isWindows || event is! PointerScrollEvent) return;
    if (!_songListScrollController.hasClients) return;

    final position = _songListScrollController.position;
    if (position.maxScrollExtent <= 0) return;

    if (!_isSmoothScrolling) {
      _targetScrollOffset = position.pixels;
    }

    _targetScrollOffset = (_targetScrollOffset + event.scrollDelta.dy * 1.1)
        .clamp(position.minScrollExtent, position.maxScrollExtent);

    _isSmoothScrolling = true;
    final token = ++_smoothScrollToken;

    _songListScrollController
        .animateTo(
          _targetScrollOffset,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOutQuart,
        )
        .whenComplete(() {
      if (token == _smoothScrollToken) {
        _isSmoothScrolling = false;
      }
    });
  }

  void _addSongToQueue(Song song, {required bool isLocal}) {
    if (!isLocal) {
      _showTimedSnackBar('Descarga "${song.title}" primero para añadirla a la cola');
      return;
    }

    final added = ref.read(audioPlayerProvider).addToQueue(song);
    if (added) {
      if (Platform.isAndroid) {
        HapticFeedback.lightImpact();
      }
      final lang = ref.read(appSettingsProvider).language;
      _showTimedSnackBar(
        '${AppStrings.t(lang, 'add_to_queue')}: ${song.title}',
        action: SnackBarAction(
          label: AppStrings.t(lang, 'open_queue'),
          textColor: _accent,
          onPressed: () => showQueueView(context),
        ),
      );
    }
  }

  void _addPlaylistToQueue(Playlist playlist, List<Song> plSongs) {
    if (plSongs.isEmpty) {
      _showTimedSnackBar('La playlist "${playlist.name}" no tiene canciones');
      return;
    }

    final addedCount = ref.read(audioPlayerProvider).addSongsToQueue(plSongs);
    if (addedCount == 0) {
      _showTimedSnackBar(
        'Descarga primero las canciones de "${playlist.name}" para añadirlas a la cola',
      );
      return;
    }

    if (Platform.isAndroid) {
      HapticFeedback.lightImpact();
    }
    final lang = ref.read(appSettingsProvider).language;
    _showTimedSnackBar(
      '+$addedCount ("${playlist.name}")',
      duration: const Duration(seconds: 3),
      action: SnackBarAction(
        label: AppStrings.t(lang, 'open_queue'),
        textColor: _accent,
        onPressed: () => showQueueView(context),
      ),
    );
  }

  Future<void> _scanLocalMusic() async {
    setState(() => _isScanning = true);
    try {
      final count = await ref.read(localScannerProvider).pickAndScanFolder();
      final linked = await ref.read(databaseProvider).relinkCloudSongsWithLocal();
      if (ref.read(appSettingsProvider).autoEnrichMetadata) {
        unawaited(ref.read(metadataServiceProvider).enrichMissingMetadata());
      }
      _showTimedSnackBar(
        linked > 0
            ? 'Se importaron $count canciones locales y se vincularon $linked con tus playlists'
            : 'Se importaron $count canciones locales nuevas',
        duration: const Duration(seconds: 3),
      );
    } finally {
      if (mounted) setState(() => _isScanning = false);
    }
  }

  Future<void> _showCreatePlaylistDialog() async {
    final nameController = TextEditingController();
    final accent = _accent;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF282828),
        title: const Text('Crear Nueva Playlist'),
        content: TextField(
          controller: nameController,
          autofocus: true,
          decoration: const InputDecoration(
            hintText: 'Nombre de la playlist...',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancelar', style: TextStyle(color: Colors.grey)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: accent,
              foregroundColor: Colors.black,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Crear'),
          ),
        ],
      ),
    );

    if (confirmed == true && nameController.text.trim().isNotEmpty) {
      final db = ref.read(databaseProvider);
      await db.createOrUpdatePlaylist(
        PlaylistsCompanion.insert(
          id: _uuid.v4(),
          name: nameController.text.trim(),
          updatedAt: Value(DateTime.now()),
        ),
      );
    }
  }

  Future<String?> _showCreateFolderDialog() async {
    final nameController = TextEditingController();
    final accent = _accent;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF282828),
        title: const Text('Crear Nueva Carpeta'),
        content: TextField(
          controller: nameController,
          autofocus: true,
          decoration: const InputDecoration(
            hintText: 'Nombre de la carpeta...',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancelar', style: TextStyle(color: Colors.grey)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: accent,
              foregroundColor: Colors.black,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Crear'),
          ),
        ],
      ),
    );

    if (confirmed == true && nameController.text.trim().isNotEmpty) {
      final folderId = _uuid.v4();
      await ref.read(databaseProvider).createOrUpdateFolder(
            PlaylistFoldersCompanion.insert(
              id: folderId,
              name: nameController.text.trim(),
              updatedAt: Value(DateTime.now()),
            ),
          );
      setState(() => _expandedFolderIds.add(folderId));
      return folderId;
    }
    return null;
  }

  Future<void> _showRenameFolderDialog(PlaylistFolder folder) async {
    final nameController = TextEditingController(text: folder.name);
    final accent = _accent;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF282828),
        title: const Text('Renombrar carpeta'),
        content: TextField(
          controller: nameController,
          autofocus: true,
          decoration: const InputDecoration(hintText: 'Nuevo nombre...'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancelar', style: TextStyle(color: Colors.grey)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: accent,
              foregroundColor: Colors.black,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Guardar'),
          ),
        ],
      ),
    );

    if (confirmed == true && nameController.text.trim().isNotEmpty) {
      await ref.read(databaseProvider).renameFolder(folder.id, nameController.text.trim());
    }
  }

  Future<void> _confirmDeleteFolder(PlaylistFolder folder) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF282828),
        title: const Text('Eliminar Carpeta'),
        content: Text(
          '¿Seguro que quieres eliminar la carpeta "${folder.name}"?\n\n'
          'Las playlists que contiene NO se eliminarán; volverán a aparecer en la lista principal.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancelar', style: TextStyle(color: Colors.grey)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.redAccent,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Sí, eliminar'),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      await ref.read(databaseProvider).deleteFolder(folder.id);
      setState(() {
        _expandedFolderIds.remove(folder.id);
        if (_openedGridFolderId == folder.id) {
          _openedGridFolderId = null;
        }
      });
      _showTimedSnackBar('Carpeta "${folder.name}" eliminada');
    }
  }

  Future<void> _showFolderContextMenu({
    required Offset globalPosition,
    required PlaylistFolder folder,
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
          value: 'rename_folder',
          child: Row(
            children: [
              Icon(Icons.edit, size: 18, color: Colors.white),
              SizedBox(width: 10),
              Text('Renombrar carpeta'),
            ],
          ),
        ),
        PopupMenuItem(
          value: 'delete_folder',
          child: Row(
            children: [
              Icon(Icons.delete_outline, size: 18, color: Colors.redAccent),
              SizedBox(width: 10),
              Text('Eliminar carpeta', style: TextStyle(color: Colors.redAccent)),
            ],
          ),
        ),
      ],
    );

    if (!mounted || action == null) return;
    if (action == 'rename_folder') {
      await _showRenameFolderDialog(folder);
    } else if (action == 'delete_folder') {
      await _confirmDeleteFolder(folder);
    }
  }

  Future<void> _showAddPlaylistToAnotherDialog({
    required Playlist sourcePlaylist,
    required List<Song> sourceSongs,
    required List<Playlist> allPlaylists,
  }) async {
    if (sourceSongs.isEmpty) {
      _showTimedSnackBar('La playlist "${sourcePlaylist.name}" no tiene canciones para añadir');
      return;
    }

    final targets = allPlaylists.where((p) => p.id != sourcePlaylist.id).toList();
    if (targets.isEmpty) {
      _showTimedSnackBar('Necesitas tener otra playlist creada para añadir estas canciones');
      return;
    }

    final accent = _accent;
    await showDialog(
      context: context,
      builder: (ctx) => SimpleDialog(
        backgroundColor: const Color(0xFF282828),
        title: Text('Añadir "${sourcePlaylist.name}" a...'),
        children: targets.map((target) {
          return SimpleDialogOption(
            onPressed: () async {
              Navigator.pop(ctx);
              final added = await ref.read(databaseProvider).addSongsToPlaylist(
                    target.id,
                    sourceSongs.map((s) => s.id).toList(),
                  );
              _showTimedSnackBar(
                added > 0
                    ? 'Se añadieron $added ${added == 1 ? 'canción' : 'canciones'} a "${target.name}"'
                    : 'Todas las canciones ya estaban en "${target.name}"',
              );
            },
            child: Row(
              children: [
                Icon(Icons.queue_music, color: accent),
                const SizedBox(width: 12),
                Expanded(child: Text(target.name)),
              ],
            ),
          );
        }).toList(),
      ),
    );
  }

  Future<void> _showMovePlaylistToFolderDialog({
    required Playlist playlist,
    required List<PlaylistFolder> folders,
  }) async {
    final accent = _accent;
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => SimpleDialog(
        backgroundColor: const Color(0xFF282828),
        title: Text('Mover "${playlist.name}" a carpeta'),
        children: [
          if (playlist.folderId != null)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, '__ROOT__'),
              child: const Row(
                children: [
                  Icon(Icons.folder_off_outlined, color: Colors.amber),
                  SizedBox(width: 12),
                  Expanded(child: Text('Sacar de carpeta (Lista principal)')),
                ],
              ),
            ),
          ...folders.map((folder) {
            final isCurrent = playlist.folderId == folder.id;
            return SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, folder.id),
              child: Row(
                children: [
                  Icon(
                    Icons.folder,
                    color: isCurrent ? accent : Colors.white70,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      folder.name,
                      style: TextStyle(
                        color: isCurrent ? accent : Colors.white,
                        fontWeight: isCurrent ? FontWeight.bold : FontWeight.normal,
                      ),
                    ),
                  ),
                  if (isCurrent) Icon(Icons.check, size: 18, color: accent),
                ],
              ),
            );
          }),
          const Divider(color: Color(0xFF3E3E3E)),
          SimpleDialogOption(
            onPressed: () => Navigator.pop(ctx, '__NEW__'),
            child: Row(
              children: [
                Icon(Icons.create_new_folder_outlined, color: accent),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'Crear nueva carpeta...',
                    style: TextStyle(color: accent, fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );

    if (!mounted || result == null) return;

    if (result == '__ROOT__') {
      await ref.read(databaseProvider).movePlaylistToFolder(playlist.id, null);
      _showTimedSnackBar('"${playlist.name}" movida a la lista principal');
    } else if (result == '__NEW__') {
      final newFolderId = await _showCreateFolderDialog();
      if (newFolderId != null) {
        await ref.read(databaseProvider).movePlaylistToFolder(playlist.id, newFolderId);
        setState(() => _expandedFolderIds.add(newFolderId));
        _showTimedSnackBar('"${playlist.name}" movida a la nueva carpeta');
      }
    } else {
      await ref.read(databaseProvider).movePlaylistToFolder(playlist.id, result);
      setState(() => _expandedFolderIds.add(result));
      final targetFolder = folders.firstWhere((f) => f.id == result);
      _showTimedSnackBar('"${playlist.name}" movida a "${targetFolder.name}"');
    }
  }

  Future<void> _showPlaylistContextMenu({
    required Offset globalPosition,
    required Playlist playlist,
    required List<Song> plSongs,
    required List<Playlist> allPlaylists,
    required List<PlaylistFolder> allFolders,
  }) async {
    final overlay = Overlay.of(context).context.findRenderObject() as RenderBox;
    final accent = _accent;
    final lang = ref.read(appSettingsProvider).language;

    final action = await showMenu<String>(
      context: context,
      color: const Color(0xFF282828),
      position: RelativeRect.fromRect(
        globalPosition & const Size(40, 40),
        Offset.zero & overlay.size,
      ),
      items: [
        PopupMenuItem(
          value: 'add_to_queue',
          child: Row(
            children: [
              Icon(Icons.add_to_queue, size: 18, color: accent),
              const SizedBox(width: 10),
              Text(AppStrings.t(lang, 'add_to_queue')),
            ],
          ),
        ),
        const PopupMenuItem(
          value: 'add_to_playlist',
          child: Row(
            children: [
              Icon(Icons.playlist_add, size: 18, color: Colors.white),
              SizedBox(width: 10),
              Text('Añadir a otra playlist'),
            ],
          ),
        ),
        const PopupMenuItem(
          value: 'move_to_folder',
          child: Row(
            children: [
              Icon(Icons.drive_file_move_outlined, size: 18, color: Colors.white),
              SizedBox(width: 10),
              Text('Mover a carpeta'),
            ],
          ),
        ),
        const PopupMenuDivider(height: 8),
        const PopupMenuItem(
          value: 'delete_playlist',
          child: Row(
            children: [
              Icon(Icons.delete_outline, size: 18, color: Colors.redAccent),
              SizedBox(width: 10),
              Text('Eliminar playlist', style: TextStyle(color: Colors.redAccent)),
            ],
          ),
        ),
      ],
    );

    if (!mounted || action == null) return;

    if (action == 'add_to_queue') {
      _addPlaylistToQueue(playlist, plSongs);
    } else if (action == 'add_to_playlist') {
      await _showAddPlaylistToAnotherDialog(
        sourcePlaylist: playlist,
        sourceSongs: plSongs,
        allPlaylists: allPlaylists,
      );
    } else if (action == 'move_to_folder') {
      await _showMovePlaylistToFolderDialog(
        playlist: playlist,
        folders: allFolders,
      );
    } else if (action == 'delete_playlist') {
      await _confirmDeletePlaylist(playlist);
    }
  }

  Future<void> _showRenamePlaylistDialog(Playlist pl) async {
    final nameController = TextEditingController(text: pl.name);
    final accent = _accent;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF282828),
        title: const Text('Editar nombre de la playlist'),
        content: TextField(
          controller: nameController,
          autofocus: true,
          decoration: const InputDecoration(hintText: 'Nuevo nombre...'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancelar', style: TextStyle(color: Colors.grey)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: accent,
              foregroundColor: Colors.black,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Guardar'),
          ),
        ],
      ),
    );

    if (confirmed == true && nameController.text.trim().isNotEmpty) {
      await ref.read(databaseProvider).updatePlaylistDetails(
            playlistId: pl.id,
            name: nameController.text.trim(),
          );
    }
  }

  Future<void> _editPlaylistCover(Playlist pl) async {
    final accent = _accent;
    if (pl.customCoverPath != null && pl.customCoverPath!.isNotEmpty) {
      final choice = await showDialog<String>(
        context: context,
        builder: (ctx) => SimpleDialog(
          backgroundColor: const Color(0xFF282828),
          title: const Text('Portada de la playlist'),
          children: [
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, 'pick'),
              child: Row(
                children: [
                  Icon(Icons.image, color: accent),
                  const SizedBox(width: 12),
                  const Text('Elegir nueva imagen'),
                ],
              ),
            ),
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, 'reset'),
              child: const Row(
                children: [
                  Icon(Icons.grid_view, color: Colors.amber),
                  SizedBox(width: 12),
                  Text('Usar portada automática (4 canciones)'),
                ],
              ),
            ),
          ],
        ),
      );

      if (choice == 'reset') {
        await ref.read(databaseProvider).updatePlaylistDetails(
              playlistId: pl.id,
              clearCustomCover: true,
            );
        return;
      }
      if (choice != 'pick') return;
    }

    final result = await FilePicker.pickFiles(type: FileType.image);
    if (result.isEmpty) return;
    final pickedPath = result.first.path;
    if (pickedPath == null) return;

    try {
      final supportDir = await getApplicationSupportDirectory();
      final coversDir = Directory(p.join(supportDir.path, 'playlist_covers'));
      if (!await coversDir.exists()) {
        await coversDir.create(recursive: true);
      }

      final ext = p.extension(pickedPath).isNotEmpty ? p.extension(pickedPath) : '.jpg';
      final savedPath = p.join(
        coversDir.path,
        '${pl.id}_${DateTime.now().millisecondsSinceEpoch}$ext',
      );
      await File(pickedPath).copy(savedPath);

      if (pl.customCoverPath != null && pl.customCoverPath!.isNotEmpty) {
        final oldFile = File(pl.customCoverPath!);
        if (await oldFile.exists()) {
          try {
            await oldFile.delete();
          } catch (_) {}
        }
      }

      await ref.read(databaseProvider).updatePlaylistDetails(
            playlistId: pl.id,
            customCoverPath: savedPath,
          );
    } catch (e) {
      _showTimedSnackBar('No se pudo actualizar la portada: $e');
    }
  }

  Future<void> _confirmDeletePlaylist(Playlist pl) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF282828),
        title: const Text('Eliminar Playlist'),
        content: Text(
          '¿Estás seguro de que quieres eliminar la playlist "${pl.name}"?\n\nLas canciones descargadas en tu dispositivo no se borrarán.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancelar', style: TextStyle(color: Colors.grey)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.redAccent,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Sí, eliminar'),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      await ref.read(databaseProvider).deletePlaylist(pl.id);
      _backStack.removeWhere((e) => e.playlistId == pl.id);
      _forwardStack.removeWhere((e) => e.playlistId == pl.id);

      if (_currentView == SelectedView.playlist && _selectedPlaylistId == pl.id) {
        _applyNavEntry(const _NavEntry(view: SelectedView.home));
      }
      _showTimedSnackBar('Playlist "${pl.name}" eliminada');
    }
  }

  Future<void> _confirmDeleteSong(Song song) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF282828),
        title: const Text('Eliminar Canción'),
        content: Text(
          '¿Estás seguro de que quieres eliminar "${song.title}"?\n\n'
          'Se quitará de tu biblioteca y de todas tus playlists, y se borrará el archivo de audio del dispositivo.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancelar', style: TextStyle(color: Colors.grey)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.redAccent,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Sí, eliminar'),
          ),
        ],
      ),
    );

    if (confirmed != true) return;

    final audioService = ref.read(audioPlayerProvider);
    final downloader = ref.read(downloaderProvider);

    await audioService.removeSongById(song.id);
    if (song.status == 'DOWNLOADING') {
      await downloader.cancelSongDownload(song.id);
    }

    final filePath = song.localFilePath;
    if (filePath != null) {
      final allSongs = ref.read(songsStreamProvider).value ?? [];
      final sharedWithAnother = allSongs.any(
        (s) => s.id != song.id && s.localFilePath == filePath,
      );
      if (!sharedWithAnother) {
        final file = File(filePath);
        if (await file.exists()) {
          try {
            await file.delete();
          } catch (e) {
            debugPrint('No se pudo borrar el archivo físico (${song.title}): $e');
          }
        }
      }
    }

    await ref.read(databaseProvider).deleteSong(song.id);
    _showTimedSnackBar('Canción "${song.title}" eliminada del dispositivo');
  }

  Future<void> _showImportPlaylistDialog() async {
    final urlController = TextEditingController();
    final nameController = TextEditingController();
    final accent = _accent;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF282828),
        title: const Text('Importar Playlist (Spotify / Deezer)'),
        content: SizedBox(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: urlController,
                autofocus: true,
                decoration: const InputDecoration(
                  labelText: 'URL pública de la playlist',
                  hintText: 'https://open.spotify.com/playlist/...',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: nameController,
                decoration: const InputDecoration(
                  labelText: 'Nombre personalizado (opcional)',
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancelar', style: TextStyle(color: Colors.grey)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: accent,
              foregroundColor: Colors.black,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Importar'),
          ),
        ],
      ),
    );

    if (confirmed == true && urlController.text.trim().isNotEmpty) {
      setState(() => _isImporting = true);
      try {
        final importedName = await ref.read(playlistImporterProvider).importFromUrl(
              urlController.text.trim(),
              customName: nameController.text.trim(),
            );
        _showTimedSnackBar('Playlist "$importedName" importada con éxito');
      } catch (e) {
        _showTimedSnackBar(
          'Error al importar: $e',
          duration: const Duration(seconds: 4),
          backgroundColor: Colors.redAccent,
        );
      } finally {
        if (mounted) setState(() => _isImporting = false);
      }
    }
  }

  Future<void> _showAddToPlaylistDialog(Song song, List<Playlist> playlists) async {
    if (playlists.isEmpty) {
      _showTimedSnackBar('Crea primero una playlist en el menú lateral');
      return;
    }

    final accent = _accent;
    await showDialog(
      context: context,
      builder: (ctx) => SimpleDialog(
        backgroundColor: const Color(0xFF282828),
        title: Text('Añadir "${song.title}" a...'),
        children: playlists.map((pl) {
          return SimpleDialogOption(
            onPressed: () async {
              Navigator.pop(ctx);
              await ref.read(databaseProvider).addSongToPlaylist(pl.id, song.id);
              _showTimedSnackBar('Añadida a ${pl.name}');
            },
            child: Row(
              children: [
                Icon(Icons.queue_music, color: accent),
                const SizedBox(width: 12),
                Expanded(child: Text(pl.name)),
              ],
            ),
          );
        }).toList(),
      ),
    );
  }

  Future<void> _showSongContextMenu({
    required Offset globalPosition,
    required Song song,
    required List<Playlist> allPlaylists,
    required bool isLocal,
    required bool isDownloading,
  }) async {
    final downloader = ref.read(downloaderProvider);
    final audioService = ref.read(audioPlayerProvider);
    final overlay = Overlay.of(context).context.findRenderObject() as RenderBox;
    final accent = _accent;
    final lang = ref.read(appSettingsProvider).language;

    final action = await showMenu<String>(
      context: context,
      color: const Color(0xFF282828),
      position: RelativeRect.fromRect(
        globalPosition & const Size(40, 40),
        Offset.zero & overlay.size,
      ),
      items: [
        PopupMenuItem(
          value: 'add_to_queue',
          child: Row(
            children: [
              Icon(
                Icons.add_to_queue,
                size: 18,
                color: isLocal ? accent : Colors.grey,
              ),
              const SizedBox(width: 10),
              Text(
                AppStrings.t(lang, 'add_to_queue'),
                style: TextStyle(color: isLocal ? Colors.white : Colors.grey),
              ),
            ],
          ),
        ),
        PopupMenuItem(
          value: 'go_to_queue',
          child: Row(
            children: [
              const Icon(Icons.queue_music, size: 18, color: Colors.white),
              const SizedBox(width: 10),
              Text(AppStrings.t(lang, 'open_queue')),
            ],
          ),
        ),
        const PopupMenuDivider(height: 8),
        const PopupMenuItem(
          value: 'add_to_playlist',
          child: Row(
            children: [
              Icon(Icons.playlist_add, size: 18, color: Colors.white),
              SizedBox(width: 10),
              Text('Añadir a una playlist...'),
            ],
          ),
        ),
        if (!isLocal && !isDownloading)
          PopupMenuItem(
            value: 'download',
            child: Row(
              children: [
                Icon(Icons.download, size: 18, color: accent),
                const SizedBox(width: 10),
                Text(AppStrings.t(lang, 'download')),
              ],
            ),
          ),
        if (isLocal && !isDownloading)
          const PopupMenuItem(
            value: 'redownload',
            child: Row(
              children: [
                Icon(Icons.refresh, size: 18, color: Colors.amber),
                SizedBox(width: 10),
                Text('Re-descargar archivo'),
              ],
            ),
          ),
        if (isDownloading)
          PopupMenuItem(
            value: 'cancel_download',
            child: Row(
              children: [
                const Icon(Icons.cancel_outlined, size: 18, color: Colors.redAccent),
                const SizedBox(width: 10),
                Text(
                  AppStrings.t(lang, 'cancel_download'),
                  style: const TextStyle(color: Colors.redAccent),
                ),
              ],
            ),
          ),
        if (_currentView == SelectedView.playlist && _selectedPlaylistId != null)
          const PopupMenuItem(
            value: 'remove_from_playlist',
            child: Row(
              children: [
                Icon(Icons.remove_circle_outline, size: 18, color: Colors.orangeAccent),
                SizedBox(width: 10),
                Text('Quitar de esta playlist'),
              ],
            ),
          ),
        const PopupMenuDivider(height: 8),
        const PopupMenuItem(
          value: 'delete_song',
          child: Row(
            children: [
              Icon(Icons.delete_forever, size: 18, color: Colors.redAccent),
              SizedBox(width: 10),
              Text(
                'Eliminar del dispositivo',
                style: TextStyle(color: Colors.redAccent),
              ),
            ],
          ),
        ),
      ],
    );

    if (!mounted || action == null) return;

    if (action == 'add_to_queue') {
      _addSongToQueue(song, isLocal: isLocal);
    } else if (action == 'go_to_queue') {
      await showQueueView(context);
    } else if (action == 'add_to_playlist') {
      await _showAddToPlaylistDialog(song, allPlaylists);
    } else if (action == 'download') {
      await downloader.downloadSingleSong(song);
    } else if (action == 'redownload') {
      if (audioService.currentSong?.id == song.id) {
        await audioService.stopAndRelease();
      }
      await downloader.redownloadSong(song);
    } else if (action == 'cancel_download') {
      await downloader.cancelSongDownload(song.id);
    } else if (action == 'remove_from_playlist' && _selectedPlaylistId != null) {
      await ref.read(databaseProvider).removeSongFromPlaylist(_selectedPlaylistId!, song.id);
    } else if (action == 'delete_song') {
      await _confirmDeleteSong(song);
    }
  }

  String _formatSeconds(int totalSeconds) {
    if (totalSeconds <= 0) return '--:--';
    final min = totalSeconds ~/ 60;
    final sec = (totalSeconds % 60).toString().padLeft(2, '0');
    return '$min:$sec';
  }

  String _formatTotalDuration(List<Song> songs) {
    final totalSeconds =
        songs.fold<int>(0, (sum, s) => sum + (s.durationSeconds > 0 ? s.durationSeconds : 0));
    final totalMinutes = totalSeconds ~/ 60;
    final hours = totalMinutes ~/ 60;
    final mins = totalMinutes % 60;
    if (hours > 0) {
      return '$hours h $mins min';
    }
    return '$mins min';
  }

  String _formatClock(int totalSeconds) {
    final safe = totalSeconds < 0 ? 0 : totalSeconds;
    final min = safe ~/ 60;
    final sec = (safe % 60).toString().padLeft(2, '0');
    return '$min:$sec';
  }

  String _normalizeLatinDiacritics(String input) {
    final composed = input
        .replaceAll('n\u0303', 'ñ')
        .replaceAll('N\u0303', 'Ñ')
        .replaceAllMapped(_latinCombiningMarksRegex, (m) => m.group(1)!);

    final buffer = StringBuffer();
    for (final rune in composed.runes) {
      final ch = String.fromCharCode(rune);
      buffer.write(_latinAccentMap[ch] ?? ch);
    }
    return buffer.toString();
  }

  String _buildSortKey(String text) {
    final stripped = text.trim().replaceFirst(_leadingSymbolsRegex, '');
    final base = stripped.isNotEmpty ? stripped : text.trim();
    return _normalizeLatinDiacritics(base).toLowerCase().replaceAll('ñ', 'n\u007F');
  }

  String _extractInitialLetter(String text) {
    final stripped = text.trim().replaceFirst(_leadingSymbolsRegex, '');
    if (stripped.isEmpty) return '#';

    final normalized = _normalizeLatinDiacritics(stripped);
    final match = _firstAlphaNumRegex.firstMatch(normalized);
    if (match == null) return '#';

    final ch = match.group(0)!;
    if (_digitRegex.hasMatch(ch)) return '#';
    return ch.toUpperCase();
  }

  String _formatDurationRange(int totalSeconds) {
    if (totalSeconds <= 0) return '--:--';
    final startSec = (totalSeconds ~/ 15) * 15;
    final endSec = startSec + 15;
    return '${_formatClock(startSec)} - ${_formatClock(endSec)}';
  }

  String _formatMonthYear(DateTime date) {
    const months = [
      'Ene', 'Feb', 'Mar', 'Abr', 'May', 'Jun',
      'Jul', 'Ago', 'Sep', 'Oct', 'Nov', 'Dic',
    ];
    final monthName = months[(date.month - 1).clamp(0, 11)];
    final shortYear = (date.year % 100).toString().padLeft(2, '0');
    return "$monthName '$shortYear";
  }

  String _getScrollIndicatorLabel(Song song) {
    switch (_sortField) {
      case SortField.title:
        return _extractInitialLetter(song.title);
      case SortField.artist:
        return _extractInitialLetter(song.artist);
      case SortField.album:
        return _extractInitialLetter(song.album);
      case SortField.duration:
        return _formatDurationRange(song.durationSeconds);
      case SortField.addedDate:
        return _formatMonthYear(song.updatedAt);
    }
  }

  bool _isSongLocal(Song s) => s.localFilePath != null && s.status == 'LOCAL';

  List<Song> _filterAndSortSongs(List<Song> songs) {
    var workingList = List<Song>.from(songs);

    if (_statusFilter == StatusFilter.local) {
      workingList = workingList.where(_isSongLocal).toList();
    } else if (_statusFilter == StatusFilter.pending) {
      workingList = workingList.where((s) => !_isSongLocal(s)).toList();
    }

    final query = _normalizeLatinDiacritics(_searchQuery.trim()).toLowerCase();
    if (query.isNotEmpty) {
      workingList = workingList.where((s) {
        return _normalizeLatinDiacritics(s.title).toLowerCase().contains(query) ||
            _normalizeLatinDiacritics(s.artist).toLowerCase().contains(query) ||
            _normalizeLatinDiacritics(s.album).toLowerCase().contains(query);
      }).toList();
    }

    workingList.sort((a, b) {
      int comparison;
      switch (_sortField) {
        case SortField.title:
          comparison = _buildSortKey(a.title).compareTo(_buildSortKey(b.title));
          break;
        case SortField.artist:
          comparison = _buildSortKey(a.artist).compareTo(_buildSortKey(b.artist));
          break;
        case SortField.album:
          comparison = _buildSortKey(a.album).compareTo(_buildSortKey(b.album));
          break;
        case SortField.duration:
          comparison = a.durationSeconds.compareTo(b.durationSeconds);
          break;
        case SortField.addedDate:
          comparison = a.updatedAt.compareTo(b.updatedAt);
          break;
      }
      return _isAscending ? comparison : -comparison;
    });

    return workingList;
  }

  Widget _buildStatusFilterBar(List<Song> currentSongs, AppLanguage lang) {
    final localCount = currentSongs.where(_isSongLocal).length;
    final pendingCount = currentSongs.length - localCount;
    final accent = _accent;

    Widget buildChip({
      required StatusFilter filter,
      required String label,
      required int count,
      IconData? icon,
      Color? activeIconColor,
    }) {
      final selected = _statusFilter == filter;
      return InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: () {
          if (_statusFilter != filter) {
            setState(() => _statusFilter = filter);
            _resetScrollPosition();
          }
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            color: selected ? accent : const Color(0xFF242424),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: selected ? accent : const Color(0xFF333333),
              width: 1,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(
                  icon,
                  size: 14,
                  color: selected ? Colors.black : (activeIconColor ?? Colors.grey),
                ),
                const SizedBox(width: 5),
              ],
              Text(
                '$label ($count)',
                style: TextStyle(
                  color: selected ? Colors.black : Colors.white,
                  fontWeight: selected ? FontWeight.bold : FontWeight.w500,
                  fontSize: 12,
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            buildChip(
              filter: StatusFilter.all,
              label: AppStrings.t(lang, 'filter_all'),
              count: currentSongs.length,
            ),
            const SizedBox(width: 8),
            buildChip(
              filter: StatusFilter.local,
              label: AppStrings.t(lang, 'filter_on_device'),
              count: localCount,
              icon: Icons.check_circle,
              activeIconColor: accent,
            ),
            const SizedBox(width: 8),
            buildChip(
              filter: StatusFilter.pending,
              label: AppStrings.t(lang, 'filter_pending'),
              count: pendingCount,
              icon: Icons.cloud_download_outlined,
              activeIconColor: Colors.amber,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPlaylistHeader({
    required Playlist playlist,
    required List<Song> playlistSongs,
    required bool isMobile,
    required DownloaderService downloader,
    required AppLanguage lang,
  }) {
    final coverSize = isMobile ? 96.0 : 142.0;
    final countLabel = AppStrings.songCount(lang, playlistSongs.length);
    final durationLabel = _formatTotalDuration(playlistSongs);

    return Container(
      margin: EdgeInsets.only(bottom: isMobile ? 10 : 16),
      padding: EdgeInsets.all(isMobile ? 12 : 16),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF232323), Color(0xFF151515)],
        ),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          _EditablePlaylistCover(
            size: coverSize,
            customCoverPath: playlist.customCoverPath,
            songs: playlistSongs,
            isMobile: isMobile,
            editPhotoLabel: AppStrings.t(lang, 'edit_photo'),
            onEdit: () => _editPlaylistCover(playlist),
          ),
          SizedBox(width: isMobile ? 14 : 20),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                Text(
                  AppStrings.t(lang, 'playlist').toUpperCase(),
                  style: const TextStyle(
                    color: Colors.white70,
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                    letterSpacing: 1.0,
                  ),
                ),
                const SizedBox(height: 6),
                _EditablePlaylistTitle(
                  title: playlist.name,
                  isMobile: isMobile,
                  onEdit: () => _showRenamePlaylistDialog(playlist),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 10,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      '$countLabel • $durationLabel',
                      style: const TextStyle(color: Colors.grey, fontSize: 13),
                    ),
                    if (!isMobile) _buildBatchDownloadButton(downloader, playlistSongs, lang),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAlbumOrArtistHeader({
    required bool isAlbum,
    required String title,
    required List<Song> songs,
    required bool isMobile,
    required AppLanguage lang,
  }) {
    final coverSize = isMobile ? 84.0 : 116.0;
    final countLabel = AppStrings.songCount(lang, songs.length);
    final durationLabel = _formatTotalDuration(songs);

    Song? repSong;
    for (final s in songs) {
      if ((isAlbum && s.coverUrl != null && s.coverUrl!.isNotEmpty) ||
          (!isAlbum && s.artistImageUrl != null && s.artistImageUrl!.isNotEmpty)) {
        repSong = s;
        break;
      }
    }
    repSong ??= songs.isNotEmpty ? songs.first : null;

    return Container(
      margin: EdgeInsets.only(bottom: isMobile ? 10 : 14),
      padding: EdgeInsets.all(isMobile ? 10 : 14),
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
            tooltip: AppStrings.t(lang, 'back'),
            icon: const Icon(Icons.arrow_back, color: Colors.white),
            onPressed: () {
              if (_backStack.isNotEmpty) {
                _goBack();
              } else {
                _navigateTo(const _NavEntry(view: SelectedView.home));
              }
            },
          ),
          const SizedBox(width: 6),
          if (isAlbum)
            SongCoverWidget(
              song: repSong,
              size: coverSize,
              borderRadius: 8,
              fallbackIcon: Icons.album,
            )
          else
            ArtistAvatarWidget(
              imageUrl: repSong?.artistImageUrl,
              fallbackCoverUrl: repSong?.coverUrl,
              size: coverSize,
            ),
          SizedBox(width: isMobile ? 12 : 18),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  isAlbum
                      ? AppStrings.t(lang, 'col_album')
                      : AppStrings.t(lang, 'artist_upper'),
                  style: const TextStyle(
                    color: Colors.white70,
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                    letterSpacing: 1.0,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: isMobile ? 20 : 28,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  isAlbum && repSong != null
                      ? '${repSong.artist} • $countLabel • $durationLabel'
                      : '$countLabel • $durationLabel',
                  style: const TextStyle(color: Colors.grey, fontSize: 12),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  String _resolveHeaderTitle(Playlist? activePlaylist, AppLanguage lang) {
    switch (_currentView) {
      case SelectedView.home:
        switch (_expandedHomeSection) {
          case HomeSectionType.playlists:
            return AppStrings.t(lang, 'your_playlists');
          case HomeSectionType.albums:
            return AppStrings.t(lang, 'your_albums');
          case HomeSectionType.artists:
            return AppStrings.t(lang, 'your_artists');
          case HomeSectionType.recents:
            return AppStrings.t(lang, 'recents');
          case null:
            return AppStrings.t(lang, 'home');
        }
      case SelectedView.search:
        return AppStrings.t(lang, 'search');
      case SelectedView.onlineDetail:
        return _onlineTarget?.title ?? AppStrings.t(lang, 'explore');
      case SelectedView.lyrics:
        return AppStrings.t(lang, 'lyrics');
      case SelectedView.settings:
        return AppStrings.t(lang, 'settings');
      case SelectedView.playlist:
        return activePlaylist?.name ?? AppStrings.t(lang, 'playlist');
      case SelectedView.album:
        return _selectedAlbumName ?? AppStrings.t(lang, 'album');
      case SelectedView.artist:
        return _selectedArtistName ?? AppStrings.t(lang, 'artist');
      case SelectedView.library:
        return AppStrings.t(lang, 'local_library');
    }
  }

  Widget _buildSidebarPlaylistListTile({
    required Playlist pl,
    required List<Song> plSongs,
    required List<Playlist> allPlaylists,
    required List<PlaylistFolder> allFolders,
    required bool isDrawer,
    required AppLanguage lang,
    bool indented = false,
  }) {
    final isSelected =
        _currentView == SelectedView.playlist && _selectedPlaylistId == pl.id;
    final accent = _accent;

    return Padding(
      padding: EdgeInsets.only(left: indented ? 16 : 0, bottom: 4),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onSecondaryTapDown: (details) {
          _showPlaylistContextMenu(
            globalPosition: details.globalPosition,
            playlist: pl,
            plSongs: plSongs,
            allPlaylists: allPlaylists,
            allFolders: allFolders,
          );
        },
        onLongPressStart: (details) {
          _showPlaylistContextMenu(
            globalPosition: details.globalPosition,
            playlist: pl,
            plSongs: plSongs,
            allPlaylists: allPlaylists,
            allFolders: allFolders,
          );
        },
        child: Material(
          color: isSelected ? const Color(0xFF282828) : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
          child: InkWell(
            borderRadius: BorderRadius.circular(8),
            hoverColor: const Color(0xFF1F1F1F),
            onTap: () {
              _openPlaylist(pl);
              if (isDrawer) Navigator.pop(context);
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
              child: Row(
                children: [
                  PlaylistCoverWidget(
                    customCoverPath: pl.customCoverPath,
                    songs: plSongs,
                    size: indented ? 42 : 48,
                    borderRadius: 6,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          pl.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: isSelected ? accent : Colors.white,
                            fontSize: indented ? 13.5 : 14.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          AppStrings.songCount(lang, plSongs.length),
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
          ),
        ),
      ),
    );
  }

  Widget _buildSidebarFolderListTile({
    required PlaylistFolder folder,
    required List<Playlist> folderPlaylists,
    required bool isExpanded,
    required AppLanguage lang,
  }) {
    final accent = _accent;

    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onSecondaryTapDown: (details) {
          _showFolderContextMenu(
            globalPosition: details.globalPosition,
            folder: folder,
          );
        },
        onLongPressStart: (details) {
          _showFolderContextMenu(
            globalPosition: details.globalPosition,
            folder: folder,
          );
        },
        child: Material(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(8),
          child: InkWell(
            borderRadius: BorderRadius.circular(8),
            hoverColor: const Color(0xFF1F1F1F),
            onTap: () {
              setState(() {
                if (isExpanded) {
                  _expandedFolderIds.remove(folder.id);
                } else {
                  _expandedFolderIds.add(folder.id);
                }
              });
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
              child: Row(
                children: [
                  Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      color: const Color(0xFF222222),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    alignment: Alignment.center,
                    child: Icon(
                      isExpanded ? Icons.folder_open : Icons.folder,
                      color: accent,
                      size: 26,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          folder.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 14.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          AppStrings.playlistCount(lang, folderPlaylists.length),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: Colors.grey, fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                  Icon(
                    isExpanded ? Icons.expand_more : Icons.chevron_right,
                    color: Colors.grey,
                    size: 20,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSidebarPlaylistGridTile({
    required Playlist pl,
    required List<Song> plSongs,
    required List<Playlist> allPlaylists,
    required List<PlaylistFolder> allFolders,
    required bool isDrawer,
  }) {
    final isSelected =
        _currentView == SelectedView.playlist && _selectedPlaylistId == pl.id;
    final accent = _accent;

    return LayoutBuilder(
      builder: (context, constraints) {
        final tileSize = constraints.maxWidth;
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onSecondaryTapDown: (details) {
            _showPlaylistContextMenu(
              globalPosition: details.globalPosition,
              playlist: pl,
              plSongs: plSongs,
              allPlaylists: allPlaylists,
              allFolders: allFolders,
            );
          },
          onLongPressStart: (details) {
            _showPlaylistContextMenu(
              globalPosition: details.globalPosition,
              playlist: pl,
              plSongs: plSongs,
              allPlaylists: allPlaylists,
              allFolders: allFolders,
            );
          },
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            child: GestureDetector(
              onTap: () {
                _openPlaylist(pl);
                if (isDrawer) Navigator.pop(context);
              },
              child: Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(8),
                  border: isSelected ? Border.all(color: accent, width: 2) : null,
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(isSelected ? 6 : 8),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      PlaylistCoverWidget(
                        customCoverPath: pl.customCoverPath,
                        songs: plSongs,
                        size: tileSize,
                        borderRadius: 0,
                      ),
                      Positioned.fill(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              stops: const [0.4, 1.0],
                              colors: [
                                Colors.transparent,
                                Colors.black.withValues(alpha: 0.86),
                              ],
                            ),
                          ),
                        ),
                      ),
                      Positioned(
                        left: 7,
                        right: 7,
                        bottom: 7,
                        child: Text(
                          pl.name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: isSelected ? accent : Colors.white,
                            fontWeight: FontWeight.bold,
                            fontSize: 12.5,
                            height: 1.15,
                            shadows: const [
                              Shadow(
                                color: Colors.black,
                                blurRadius: 6,
                                offset: Offset(0, 1),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildSidebarFolderGridTile({
    required PlaylistFolder folder,
    required List<Playlist> folderPlaylists,
  }) {
    final accent = _accent;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onSecondaryTapDown: (details) {
        _showFolderContextMenu(
          globalPosition: details.globalPosition,
          folder: folder,
        );
      },
      onLongPressStart: (details) {
        _showFolderContextMenu(
          globalPosition: details.globalPosition,
          folder: folder,
        );
      },
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          onTap: () => setState(() => _openedGridFolderId = folder.id),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: Stack(
              fit: StackFit.expand,
              children: [
                Container(
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [Color(0xFF282828), Color(0xFF161616)],
                    ),
                  ),
                  alignment: Alignment.center,
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 16),
                    child: Icon(
                      Icons.folder,
                      color: accent,
                      size: 40,
                    ),
                  ),
                ),
                Positioned(
                  top: 6,
                  right: 6,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.65),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      '${folderPlaylists.length}',
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 10.5,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),
                Positioned(
                  left: 7,
                  right: 7,
                  bottom: 7,
                  child: Text(
                    folder.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                      fontSize: 12.5,
                      height: 1.15,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSidebarPlaylistsArea({
    required List<Playlist> playlists,
    required List<PlaylistFolder> folders,
    required PlaylistSongsMap playlistSongsMap,
    required bool isDrawer,
    required AppLanguage lang,
  }) {
    final accent = _accent;

    if (playlists.isEmpty && folders.isEmpty) {
      return Text(
        AppStrings.t(lang, 'no_playlists_yet'),
        style: const TextStyle(color: Colors.grey, fontSize: 12),
      );
    }

    final validFolderIds = folders.map((f) => f.id).toSet();
    final playlistsByFolder = <String, List<Playlist>>{};
    final rootPlaylists = <Playlist>[];

    for (final pl in playlists) {
      final fid = pl.folderId;
      if (fid != null && validFolderIds.contains(fid)) {
        playlistsByFolder.putIfAbsent(fid, () => []).add(pl);
      } else {
        rootPlaylists.add(pl);
      }
    }

    if (_playlistViewMode == PlaylistSidebarViewMode.grid) {
      PlaylistFolder? activeGridFolder;
      if (_openedGridFolderId != null) {
        for (final f in folders) {
          if (f.id == _openedGridFolderId) {
            activeGridFolder = f;
            break;
          }
        }
      }

      if (activeGridFolder != null) {
        final insidePlaylists = playlistsByFolder[activeGridFolder.id] ?? const <Playlist>[];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: () => setState(() => _openedGridFolderId = null),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
                child: Row(
                  children: [
                    const Icon(Icons.arrow_back, size: 17, color: Colors.white70),
                    const SizedBox(width: 6),
                    Icon(Icons.folder_open, size: 17, color: accent),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        activeGridFolder.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 13,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 6),
            Expanded(
              child: insidePlaylists.isEmpty
                  ? Center(
                      child: Text(
                        AppStrings.t(lang, 'empty_folder_hint'),
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Colors.grey, fontSize: 12),
                      ),
                    )
                  : GridView.builder(
                      physics: const BouncingScrollPhysics(
                        parent: AlwaysScrollableScrollPhysics(),
                      ),
                      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: 2,
                        crossAxisSpacing: 8,
                        mainAxisSpacing: 8,
                        childAspectRatio: 1.0,
                      ),
                      itemCount: insidePlaylists.length,
                      itemBuilder: (context, idx) {
                        final pl = insidePlaylists[idx];
                        return _buildSidebarPlaylistGridTile(
                          pl: pl,
                          plSongs: playlistSongsMap[pl.id] ?? const [],
                          allPlaylists: playlists,
                          allFolders: folders,
                          isDrawer: isDrawer,
                        );
                      },
                    ),
            ),
          ],
        );
      }

      final totalGridItems = folders.length + rootPlaylists.length;
      return GridView.builder(
        physics: const BouncingScrollPhysics(
          parent: AlwaysScrollableScrollPhysics(),
        ),
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 2,
          crossAxisSpacing: 8,
          mainAxisSpacing: 8,
          childAspectRatio: 1.0,
        ),
        itemCount: totalGridItems,
        itemBuilder: (context, idx) {
          if (idx < folders.length) {
            final folder = folders[idx];
            return _buildSidebarFolderGridTile(
              folder: folder,
              folderPlaylists: playlistsByFolder[folder.id] ?? const [],
            );
          }
          final pl = rootPlaylists[idx - folders.length];
          return _buildSidebarPlaylistGridTile(
            pl: pl,
            plSongs: playlistSongsMap[pl.id] ?? const [],
            allPlaylists: playlists,
            allFolders: folders,
            isDrawer: isDrawer,
          );
        },
      );
    }

    final listChildren = <Widget>[];
    for (final folder in folders) {
      final folderPlaylists = playlistsByFolder[folder.id] ?? const <Playlist>[];
      final isExpanded = _expandedFolderIds.contains(folder.id);

      listChildren.add(
        _buildSidebarFolderListTile(
          folder: folder,
          folderPlaylists: folderPlaylists,
          isExpanded: isExpanded,
          lang: lang,
        ),
      );

      if (isExpanded) {
        if (folderPlaylists.isEmpty) {
          listChildren.add(
            Padding(
              padding: const EdgeInsets.only(left: 24, bottom: 8, top: 2),
              child: Text(
                AppStrings.t(lang, 'empty_folder'),
                style: const TextStyle(
                  color: Colors.grey,
                  fontSize: 12,
                  fontStyle: FontStyle.italic,
                ),
              ),
            ),
          );
        } else {
          for (final pl in folderPlaylists) {
            listChildren.add(
              _buildSidebarPlaylistListTile(
                pl: pl,
                plSongs: playlistSongsMap[pl.id] ?? const [],
                allPlaylists: playlists,
                allFolders: folders,
                isDrawer: isDrawer,
                lang: lang,
                indented: true,
              ),
            );
          }
        }
      }
    }

    for (final pl in rootPlaylists) {
      listChildren.add(
        _buildSidebarPlaylistListTile(
          pl: pl,
          plSongs: playlistSongsMap[pl.id] ?? const [],
          allPlaylists: playlists,
          allFolders: folders,
          isDrawer: isDrawer,
          lang: lang,
        ),
      );
    }

    return ListView(
      physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
      children: listChildren,
    );
  }

  Widget _buildSidebarContent(
    AsyncValue<List<Playlist>> playlistsAsync,
    List<PlaylistFolder> folders,
    PlaylistSongsMap playlistSongsMap, {
    required bool isDrawer,
    required double width,
    required AppLanguage lang,
  }) {
    final isImportBusy = _isScanning || _isImporting;
    final accent = _accent;

    return Container(
      width: width,
      color: Colors.black,
      padding: const EdgeInsets.all(14),
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.library_music, color: accent, size: 30),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text(
                        'B.S.I.D.E.',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 19, fontWeight: FontWeight.bold),
                      ),
                      Text(
                        AppStrings.t(lang, 'app_tagline'),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 9, color: Colors.grey[500]),
                      ),
                    ],
                  ),
                ),
                if (Platform.isAndroid)
                  IconButton(
                    tooltip: AppStrings.t(lang, 'settings'),
                    icon: Icon(
                      Icons.settings,
                      color: _currentView == SelectedView.settings ? accent : Colors.grey[300],
                      size: 22,
                    ),
                    onPressed: () {
                      _toggleSettingsView();
                      if (isDrawer) Navigator.pop(context);
                    },
                  ),
              ],
            ),
            const SizedBox(height: 18),
            ListTile(
              dense: true,
              leading: Icon(
                Icons.home_filled,
                color: _currentView == SelectedView.home ? accent : Colors.white,
              ),
              title: Text(
                AppStrings.t(lang, 'home'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              selected: _currentView == SelectedView.home,
              selectedTileColor: const Color(0xFF282828),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
              onTap: () {
                _navigateTo(const _NavEntry(view: SelectedView.home));
                if (isDrawer) Navigator.pop(context);
              },
            ),
            if (isDrawer) ...[
              const SizedBox(height: 4),
              ListTile(
                dense: true,
                leading: Icon(
                  Icons.search,
                  color: _currentView == SelectedView.search ? accent : Colors.white,
                ),
                title: Text(
                  AppStrings.t(lang, 'search'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                selected: _currentView == SelectedView.search,
                selectedTileColor: const Color(0xFF282828),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                onTap: () {
                  Navigator.pop(context);
                  _openSearch(requestFocus: true);
                },
              ),
            ],
            const SizedBox(height: 4),
            ListTile(
              dense: true,
              leading: Icon(
                Icons.library_music,
                color: _currentView == SelectedView.library ? accent : Colors.white,
              ),
              title: Text(
                AppStrings.t(lang, 'local_library'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              selected: _currentView == SelectedView.library,
              selectedTileColor: const Color(0xFF282828),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
              onTap: () {
                _navigateTo(const _NavEntry(view: SelectedView.library));
                if (isDrawer) Navigator.pop(context);
              },
            ),
            const SizedBox(height: 14),

            // Botón 1: Crear
            SizedBox(
              width: double.infinity,
              child: PopupMenuButton<String>(
                tooltip: AppStrings.t(lang, 'create'),
                color: const Color(0xFF282828),
                offset: const Offset(0, 46),
                onSelected: (value) {
                  if (value == 'create_playlist') {
                    _showCreatePlaylistDialog();
                  } else if (value == 'create_folder') {
                    _showCreateFolderDialog();
                  }
                },
                itemBuilder: (context) => [
                  PopupMenuItem(
                    value: 'create_playlist',
                    child: Row(
                      children: [
                        Icon(Icons.playlist_add, size: 18, color: accent),
                        const SizedBox(width: 10),
                        Text(AppStrings.t(lang, 'create_playlist')),
                      ],
                    ),
                  ),
                  PopupMenuItem(
                    value: 'create_folder',
                    child: Row(
                      children: [
                        Icon(Icons.create_new_folder_outlined, size: 18, color: accent),
                        const SizedBox(width: 10),
                        Text(AppStrings.t(lang, 'create_folder')),
                      ],
                    ),
                  ),
                ],
                child: IgnorePointer(
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: accent,
                      foregroundColor: Colors.black,
                      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 10),
                    ),
                    onPressed: () {},
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Icon(Icons.add, size: 18, color: Colors.black),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            AppStrings.t(lang, 'create'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              color: Colors.black,
                            ),
                          ),
                        ),
                        const SizedBox(width: 4),
                        const Icon(Icons.arrow_drop_down, size: 20, color: Colors.black),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 10),

            // Botón 2: Importar
            SizedBox(
              width: double.infinity,
              child: PopupMenuButton<String>(
                tooltip: AppStrings.t(lang, 'import'),
                enabled: !isImportBusy,
                color: const Color(0xFF282828),
                offset: const Offset(0, 46),
                onSelected: (value) {
                  if (value == 'local_folder') {
                    _scanLocalMusic();
                  } else if (value == 'playlist_url') {
                    _showImportPlaylistDialog();
                  }
                },
                itemBuilder: (context) => [
                  PopupMenuItem(
                    value: 'local_folder',
                    child: Row(
                      children: [
                        Icon(Icons.create_new_folder, size: 18, color: accent),
                        const SizedBox(width: 10),
                        Text(AppStrings.t(lang, 'import_local_folder')),
                      ],
                    ),
                  ),
                  PopupMenuItem(
                    value: 'playlist_url',
                    child: Row(
                      children: [
                        Icon(Icons.cloud_download, size: 18, color: accent),
                        const SizedBox(width: 10),
                        Text(AppStrings.t(lang, 'import_playlist')),
                      ],
                    ),
                  ),
                ],
                child: IgnorePointer(
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 10),
                      side: const BorderSide(color: Color(0xFF3E3E3E)),
                    ),
                    onPressed: isImportBusy ? null : () {},
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        if (isImportBusy)
                          SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: accent,
                            ),
                          )
                        else
                          Icon(
                            Icons.download_outlined,
                            size: 18,
                            color: accent,
                          ),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Text(
                            _isScanning
                                ? AppStrings.t(lang, 'scanning')
                                : (_isImporting
                                    ? AppStrings.t(lang, 'importing')
                                    : AppStrings.t(lang, 'import')),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: Colors.white),
                          ),
                        ),
                        if (!isImportBusy) ...[
                          const SizedBox(width: 4),
                          const Icon(Icons.arrow_drop_down, size: 20, color: Colors.grey),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),

            const SizedBox(height: 16),
            const Divider(color: Color(0xFF282828)),

            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      AppStrings.t(lang, 'your_playlists_upper'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.grey,
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  Tooltip(
                    message: AppStrings.t(lang, 'view_list'),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(6),
                      onTap: () => setState(() {
                        _playlistViewMode = PlaylistSidebarViewMode.list;
                      }),
                      child: Container(
                        padding: const EdgeInsets.all(4),
                        decoration: BoxDecoration(
                          color: _playlistViewMode == PlaylistSidebarViewMode.list
                              ? const Color(0xFF282828)
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Icon(
                          Icons.view_list_rounded,
                          size: 18,
                          color: _playlistViewMode == PlaylistSidebarViewMode.list
                              ? accent
                              : Colors.grey,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  Tooltip(
                    message: AppStrings.t(lang, 'view_grid'),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(6),
                      onTap: () => setState(() {
                        _playlistViewMode = PlaylistSidebarViewMode.grid;
                      }),
                      child: Container(
                        padding: const EdgeInsets.all(4),
                        decoration: BoxDecoration(
                          color: _playlistViewMode == PlaylistSidebarViewMode.grid
                              ? const Color(0xFF282828)
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Icon(
                          Icons.grid_view_rounded,
                          size: 17,
                          color: _playlistViewMode == PlaylistSidebarViewMode.grid
                              ? accent
                              : Colors.grey,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),

            Expanded(
              child: playlistsAsync.when(
                loading: () => const Center(child: CircularProgressIndicator()),
                error: (e, _) => Text('Error: $e'),
                data: (playlists) => _buildSidebarPlaylistsArea(
                  playlists: playlists,
                  folders: folders,
                  playlistSongsMap: playlistSongsMap,
                  isDrawer: isDrawer,
                  lang: lang,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBatchDownloadButton(
    DownloaderService downloader,
    List<Song> currentSongs,
    AppLanguage lang,
  ) {
    final accent = _accent;
    return ListenableBuilder(
      listenable: downloader,
      builder: (context, _) {
        final pendingCount = currentSongs.where((s) => s.status == 'CLOUD_ONLY').length;

        if (downloader.isBatchDownloading) {
          return Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Chip(
                backgroundColor: const Color(0xFF282828),
                avatar: SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: accent,
                  ),
                ),
                label: Text(
                  '${downloader.completedCount}/${downloader.totalToDownload}',
                  style: const TextStyle(fontSize: 12),
                ),
              ),
              IconButton(
                tooltip: AppStrings.t(lang, 'cancel_all_downloads'),
                icon: const Icon(Icons.cancel, color: Colors.redAccent, size: 20),
                onPressed: () => downloader.cancelAllDownloads(),
              ),
            ],
          );
        }

        if (pendingCount == 0) return const SizedBox.shrink();

        return ElevatedButton.icon(
          style: ElevatedButton.styleFrom(
            backgroundColor: accent,
            foregroundColor: Colors.black,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          ),
          onPressed: () => downloader.downloadPendingSongs(currentSongs),
          icon: const Icon(Icons.download_for_offline, size: 18),
          label: Text('${AppStrings.t(lang, 'download')} ($pendingCount)'),
        );
      },
    );
  }

  Widget _buildTrackToolbar({
    required bool isMobile,
    required bool showTitleInToolbar,
    required String title,
    required DownloaderService downloader,
    required List<Song> currentSongs,
    required AppLanguage lang,
  }) {
    final accent = _accent;

    if (!isMobile) {
      return Row(
        children: [
          if (showTitleInToolbar) ...[
            Expanded(
              flex: 3,
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 26, fontWeight: FontWeight.bold),
              ),
            ),
            const SizedBox(width: 8),
            _buildBatchDownloadButton(downloader, currentSongs, lang),
            const SizedBox(width: 8),
          ],
          Expanded(
            flex: showTitleInToolbar ? 2 : 3,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 260),
              child: SizedBox(
                height: 38,
                child: TextField(
                  controller: _searchController,
                  onChanged: (val) => setState(() => _searchQuery = val),
                  decoration: InputDecoration(
                    hintText: AppStrings.t(lang, 'filter_in_list'),
                    hintStyle: const TextStyle(fontSize: 13, color: Colors.grey),
                    prefixIcon: const Icon(Icons.search, size: 18, color: Colors.grey),
                    suffixIcon: _searchQuery.isNotEmpty
                        ? IconButton(
                            tooltip: AppStrings.t(lang, 'clear_search'),
                            icon: const Icon(Icons.clear, size: 16),
                            onPressed: () {
                              _searchController.clear();
                              setState(() => _searchQuery = '');
                            },
                          )
                        : null,
                    filled: true,
                    fillColor: const Color(0xFF282828),
                    contentPadding: const EdgeInsets.symmetric(vertical: 0),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(20),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              color: const Color(0xFF282828),
              borderRadius: BorderRadius.circular(20),
            ),
            child: DropdownButtonHideUnderline(
              child: DropdownButton<SortField>(
                value: _sortField,
                dropdownColor: const Color(0xFF282828),
                style: const TextStyle(color: Colors.white, fontSize: 13),
                items: [
                  DropdownMenuItem(
                    value: SortField.title,
                    child: Text(AppStrings.t(lang, 'sort_name')),
                  ),
                  DropdownMenuItem(
                    value: SortField.artist,
                    child: Text(AppStrings.t(lang, 'sort_artist')),
                  ),
                  DropdownMenuItem(
                    value: SortField.album,
                    child: Text(AppStrings.t(lang, 'sort_album')),
                  ),
                  DropdownMenuItem(
                    value: SortField.duration,
                    child: Text(AppStrings.t(lang, 'sort_duration')),
                  ),
                  DropdownMenuItem(
                    value: SortField.addedDate,
                    child: Text(AppStrings.t(lang, 'sort_date')),
                  ),
                ],
                onChanged: (val) {
                  if (val != null) setState(() => _sortField = val);
                },
              ),
            ),
          ),
          const SizedBox(width: 4),
          IconButton(
            tooltip: _isAscending
                ? AppStrings.t(lang, 'sort_asc')
                : AppStrings.t(lang, 'sort_desc'),
            icon: Icon(
              _isAscending ? Icons.arrow_upward : Icons.arrow_downward,
              size: 20,
              color: accent,
            ),
            onPressed: () => setState(() => _isAscending = !_isAscending),
          ),
        ],
      );
    }

    return Row(
      children: [
        Expanded(
          child: SizedBox(
            height: 38,
            child: TextField(
              controller: _searchController,
              onChanged: (val) => setState(() => _searchQuery = val),
              decoration: InputDecoration(
                hintText: AppStrings.t(lang, 'filter_song_artist'),
                hintStyle: const TextStyle(fontSize: 12, color: Colors.grey),
                prefixIcon: const Icon(Icons.search, size: 18, color: Colors.grey),
                suffixIcon: _searchQuery.isNotEmpty
                    ? IconButton(
                        tooltip: AppStrings.t(lang, 'clear_search'),
                        icon: const Icon(Icons.clear, size: 16),
                        onPressed: () {
                          _searchController.clear();
                          setState(() => _searchQuery = '');
                        },
                      )
                    : null,
                filled: true,
                fillColor: const Color(0xFF282828),
                contentPadding: const EdgeInsets.symmetric(vertical: 0),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(20),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            color: const Color(0xFF282828),
            borderRadius: BorderRadius.circular(20),
          ),
          child: DropdownButtonHideUnderline(
            child: DropdownButton<SortField>(
              value: _sortField,
              dropdownColor: const Color(0xFF282828),
              style: const TextStyle(color: Colors.white, fontSize: 12),
              items: [
                DropdownMenuItem(
                  value: SortField.title,
                  child: Text(AppStrings.t(lang, 'sort_name_short')),
                ),
                DropdownMenuItem(
                  value: SortField.artist,
                  child: Text(AppStrings.t(lang, 'sort_artist_short')),
                ),
                DropdownMenuItem(
                  value: SortField.duration,
                  child: Text(AppStrings.t(lang, 'sort_duration_short')),
                ),
                DropdownMenuItem(
                  value: SortField.addedDate,
                  child: Text(AppStrings.t(lang, 'sort_date_short')),
                ),
              ],
              onChanged: (val) {
                if (val != null) setState(() => _sortField = val);
              },
            ),
          ),
        ),
        IconButton(
          tooltip: _isAscending
              ? AppStrings.t(lang, 'sort_asc')
              : AppStrings.t(lang, 'sort_desc'),
          visualDensity: VisualDensity.compact,
          icon: Icon(
            _isAscending ? Icons.arrow_upward : Icons.arrow_downward,
            size: 18,
            color: accent,
          ),
          onPressed: () => setState(() => _isAscending = !_isAscending),
        ),
      ],
    );
  }

  PreferredSizeWidget _buildMobileAppBar({
    required String headerTitle,
    required DownloaderService downloader,
    required List<Song> currentSongs,
    required AppLanguage lang,
  }) {
    if (_currentView == SelectedView.search) {
      return AppBar(
        backgroundColor: Colors.black,
        leading: IconButton(
          tooltip: AppStrings.t(lang, 'back'),
          icon: const Icon(Icons.arrow_back),
          onPressed: () {
            if (_backStack.isNotEmpty) {
              _goBack();
            } else {
              _applyNavEntry(const _NavEntry(view: SelectedView.home));
            }
          },
        ),
        titleSpacing: 0,
        title: Padding(
          padding: const EdgeInsets.only(right: 12),
          child: SizedBox(
            height: 38,
            child: ValueListenableBuilder<TextEditingValue>(
              valueListenable: _globalSearchController,
              builder: (context, value, _) {
                return TextField(
                  controller: _globalSearchController,
                  focusNode: _globalSearchFocusNode,
                  autofocus: true,
                  onChanged: _onGlobalSearchChanged,
                  style: const TextStyle(color: Colors.white, fontSize: 14),
                  decoration: InputDecoration(
                    hintText: AppStrings.t(lang, 'search_hint'),
                    hintStyle: const TextStyle(color: Colors.grey, fontSize: 13),
                    prefixIcon: const Icon(Icons.search, size: 20, color: Colors.grey),
                    suffixIcon: value.text.isNotEmpty
                        ? IconButton(
                            tooltip: AppStrings.t(lang, 'clear_search'),
                            icon: const Icon(Icons.close, size: 18, color: Colors.grey),
                            onPressed: _clearGlobalSearch,
                          )
                        : null,
                    filled: true,
                    fillColor: const Color(0xFF242424),
                    contentPadding: const EdgeInsets.symmetric(vertical: 0, horizontal: 12),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(20),
                      borderSide: BorderSide.none,
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      );
    }

    return AppBar(
      backgroundColor: Colors.black,
      title: Text(
        headerTitle,
        style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
      ),
      actions: [
        IconButton(
          tooltip: AppStrings.t(lang, 'search'),
          icon: const Icon(Icons.search, color: Colors.white),
          onPressed: () => _openSearch(requestFocus: true),
        ),
        if (_currentView != SelectedView.settings &&
            _currentView != SelectedView.home &&
            _currentView != SelectedView.onlineDetail &&
            _currentView != SelectedView.lyrics)
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: _buildBatchDownloadButton(downloader, currentSongs, lang),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(syncServiceProvider);
    ref.watch(playerStateStreamProvider);
    final settings = ref.watch(appSettingsProvider);
    final playlistsAsync = ref.watch(playlistsStreamProvider);
    final allFolders = ref.watch(foldersStreamProvider).value ?? const <PlaylistFolder>[];
    final playlistSongsMap = ref.watch(playlistSongsMapStreamProvider).value ?? const {};
    final allSongsAsync = ref.watch(songsStreamProvider);
    final audioService = ref.watch(audioPlayerProvider);
    final downloader = ref.watch(downloaderProvider);

    final allPlaylists = playlistsAsync.value ?? const <Playlist>[];
    final allLibrarySongs = allSongsAsync.value ?? const <Song>[];
    final accent = _accent;

    return ListenableBuilder(
      listenable: settings,
      builder: (context, _) {
        final lang = settings.language;

        Playlist? activePlaylist;
        if (_selectedPlaylistId != null) {
          for (final pItem in allPlaylists) {
            if (pItem.id == _selectedPlaylistId) {
              activePlaylist = pItem;
              break;
            }
          }
        }

        final AsyncValue<List<Song>> activeSongsAsync;
        if (_currentView == SelectedView.playlist && _selectedPlaylistId != null) {
          activeSongsAsync = ref.watch(playlistSongsStreamProvider(_selectedPlaylistId!));
        } else if (_currentView == SelectedView.album && _selectedAlbumName != null) {
          activeSongsAsync = allSongsAsync.whenData(
            (list) => list.where((s) => s.album.trim() == _selectedAlbumName).toList(),
          );
        } else if (_currentView == SelectedView.artist && _selectedArtistName != null) {
          activeSongsAsync = allSongsAsync.whenData(
            (list) => list.where((s) => s.artist.trim() == _selectedArtistName).toList(),
          );
        } else {
          activeSongsAsync = allSongsAsync;
        }

        final currentSongs = activeSongsAsync.value ?? const <Song>[];
        final headerTitle = _resolveHeaderTitle(activePlaylist, lang);
        final bool isDesktopPlatform =
            Platform.isWindows || Platform.isLinux || Platform.isMacOS;

        final bool isAtRootHome =
            _currentView == SelectedView.home && _expandedHomeSection == null;
        final bool allowSystemPop = isAtRootHome && !_isDrawerOpen;

        return Listener(
          behavior: HitTestBehavior.translucent,
          onPointerDown: _handleMouseNavigation,
          child: PopScope(
            canPop: allowSystemPop,
            onPopInvokedWithResult: (didPop, _) {
              if (didPop) return;
              if (_isDrawerOpen) {
                _scaffoldKey.currentState?.closeDrawer();
                return;
              }
              if (_currentView == SelectedView.settings) {
                _closeSettingsView();
                return;
              }
              if (_backStack.isNotEmpty) {
                _goBack();
              } else if (!isAtRootHome) {
                _applyNavEntry(const _NavEntry(view: SelectedView.home));
              }
            },
            child: LayoutBuilder(
              builder: (context, constraints) {
                final totalWidth = constraints.maxWidth;
                final isMobile = totalWidth < 850;
                final showRightPanel = totalWidth >= 1020;
                final double scrollbarSafePadding = isMobile ? 24 : 20;

                double effectiveLeftWidth = _leftSidebarWidth.clamp(_minLeftWidth, _maxLeftWidth);
                double effectiveRightWidth =
                    _rightPanelWidth.clamp(_minRightWidth, _maxRightWidth);

                if (!isMobile) {
                  final double maxCombinedSidebars =
                      (totalWidth - _minCenterWidth - (showRightPanel ? 12.0 : 6.0))
                          .clamp(_minLeftWidth, double.infinity);

                  if (showRightPanel) {
                    if (effectiveLeftWidth + effectiveRightWidth > maxCombinedSidebars) {
                      final overflow =
                          (effectiveLeftWidth + effectiveRightWidth) - maxCombinedSidebars;
                      final reduceRight =
                          (overflow / 2).clamp(0.0, effectiveRightWidth - _minRightWidth);
                      effectiveRightWidth -= reduceRight;
                      final remaining = overflow - reduceRight;
                      effectiveLeftWidth =
                          (effectiveLeftWidth - remaining).clamp(_minLeftWidth, _maxLeftWidth);
                    }
                  } else {
                    effectiveLeftWidth =
                        effectiveLeftWidth.clamp(_minLeftWidth, maxCombinedSidebars);
                  }
                }

                Widget buildCenterContent() {
                  if (_currentView == SelectedView.settings) {
                    return SettingsView(
                      activeSection: _activeSettingsSection,
                      onSectionChanged: _openSettingsSection,
                      onClose: _closeSettingsView,
                    );
                  }

                  if (_currentView == SelectedView.lyrics) {
                    return LyricsView(
                      isMobile: isMobile,
                      onClose: _closeLyricsView,
                    );
                  }

                  if (_currentView == SelectedView.search) {
                    return SearchView(
                      query: _globalSearchQuery,
                      allLocalSongs: allLibrarySongs,
                      allLocalPlaylists: allPlaylists,
                      playlistSongsMap: playlistSongsMap,
                      isMobile: isMobile,
                      onPlayLocalSong: (song, queue) {
                        audioService.playSong(
                          song,
                          currentQueue: queue,
                          contextName: AppStrings.t(lang, 'search'),
                          contextType: PlaybackContextType.search,
                        );
                      },
                      onOpenLocalPlaylist: _openPlaylist,
                      onOpenLocalAlbum: _openAlbum,
                      onOpenLocalArtist: _openArtist,
                      onOpenOnlineCollection: _openOnlineCollection,
                      onDownloadOnlineTrack: _downloadOnlineTrack,
                      onAddOnlineTrackToPlaylist: (track) =>
                          _addOnlineTrackToPlaylist(track, allPlaylists),
                      onAddSongToQueue: _addSongToQueue,
                      onShowSongContextMenu: ({
                        required Offset globalPosition,
                        required Song song,
                      }) =>
                          _showSongContextMenu(
                        globalPosition: globalPosition,
                        song: song,
                        allPlaylists: allPlaylists,
                        isLocal: _isSongLocal(song),
                        isDownloading: song.status == 'DOWNLOADING',
                      ),
                      onShowPlaylistContextMenu: ({
                        required Offset globalPosition,
                        required Playlist playlist,
                      }) =>
                          _showPlaylistContextMenu(
                        globalPosition: globalPosition,
                        playlist: playlist,
                        plSongs: playlistSongsMap[playlist.id] ?? const [],
                        allPlaylists: allPlaylists,
                        allFolders: allFolders,
                      ),
                      onImportOnlineCollectionByTarget: _importOnlineCollectionByTarget,
                    );
                  }

                  if (_currentView == SelectedView.onlineDetail && _onlineTarget != null) {
                    return OnlineCollectionDetailView(
                      target: _onlineTarget!,
                      allLocalSongs: allLibrarySongs,
                      isMobile: isMobile,
                      onBack: () {
                        if (_backStack.isNotEmpty) {
                          _goBack();
                        } else {
                          _navigateTo(const _NavEntry(view: SelectedView.search));
                        }
                      },
                      onPlayLocalSong: (song, queue) {
                        audioService.playSong(
                          song,
                          currentQueue: queue,
                          contextName: _onlineTarget!.title,
                          contextType: PlaybackContextType.onlineDetail,
                        );
                      },
                      onDownloadOnlineTrack: _downloadOnlineTrack,
                      onAddOnlineTrackToPlaylist: (track) =>
                          _addOnlineTrackToPlaylist(track, allPlaylists),
                      onImportCollectionAsPlaylist: _importOnlineCollectionAsPlaylist,
                      onDownloadAllTracks: _downloadAllOnlineTracks,
                      onAddSongToQueue: _addSongToQueue,
                      onShowSongContextMenu: ({
                        required Offset globalPosition,
                        required Song song,
                      }) =>
                          _showSongContextMenu(
                        globalPosition: globalPosition,
                        song: song,
                        allPlaylists: allPlaylists,
                        isLocal: _isSongLocal(song),
                        isDownloading: song.status == 'DOWNLOADING',
                      ),
                    );
                  }

                  if (_currentView == SelectedView.home) {
                    final hub = HomeHubView(
                      playlists: allPlaylists,
                      playlistSongsMap: playlistSongsMap,
                      allSongs: allLibrarySongs,
                      isMobile: isMobile,
                      expandedSection: _expandedHomeSection,
                      onSectionChanged: _openHomeSection,
                      onOpenPlaylist: _openPlaylist,
                      onOpenAlbum: _openAlbum,
                      onOpenArtist: _openArtist,
                      onPlayRecentSong: (song, queue) {
                        if (_isSongLocal(song)) {
                          audioService.playSong(
                            song,
                            currentQueue: queue,
                            contextName: AppStrings.t(lang, 'recents'),
                            contextType: PlaybackContextType.recents,
                          );
                        } else {
                          downloader.downloadSingleSong(song);
                        }
                      },
                    );

                    if (isMobile && _expandedHomeSection == null) {
                      return Container(
                        color: const Color(0xFF121212),
                        child: Column(
                          children: [
                            Padding(
                              padding: const EdgeInsets.fromLTRB(14, 10, 14, 4),
                              child: InkWell(
                                borderRadius: BorderRadius.circular(22),
                                onTap: () => _openSearch(requestFocus: true),
                                child: Container(
                                  height: 42,
                                  padding: const EdgeInsets.symmetric(horizontal: 14),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFF242424),
                                    borderRadius: BorderRadius.circular(22),
                                  ),
                                  child: Row(
                                    children: [
                                      const Icon(Icons.search, color: Colors.grey, size: 20),
                                      const SizedBox(width: 10),
                                      Text(
                                        AppStrings.t(lang, 'search_hint'),
                                        style: const TextStyle(color: Colors.grey, fontSize: 14),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                            Expanded(child: hub),
                          ],
                        ),
                      );
                    }

                    return hub;
                  }

                  final bool isPlaylistView =
                      _currentView == SelectedView.playlist && activePlaylist != null;
                  final bool isAlbumView =
                      _currentView == SelectedView.album && _selectedAlbumName != null;
                  final bool isArtistView =
                      _currentView == SelectedView.artist && _selectedArtistName != null;

                  return Container(
                    padding: EdgeInsets.all(isMobile ? 12 : 20),
                    color: const Color(0xFF121212),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (isPlaylistView)
                          _buildPlaylistHeader(
                            playlist: activePlaylist,
                            playlistSongs: currentSongs,
                            isMobile: isMobile,
                            downloader: downloader,
                            lang: lang,
                          )
                        else if (isAlbumView)
                          _buildAlbumOrArtistHeader(
                            isAlbum: true,
                            title: _selectedAlbumName!,
                            songs: currentSongs,
                            isMobile: isMobile,
                            lang: lang,
                          )
                        else if (isArtistView)
                          _buildAlbumOrArtistHeader(
                            isAlbum: false,
                            title: _selectedArtistName!,
                            songs: currentSongs,
                            isMobile: isMobile,
                            lang: lang,
                          ),

                        _buildTrackToolbar(
                          isMobile: isMobile,
                          showTitleInToolbar: !isPlaylistView && !isAlbumView && !isArtistView,
                          title: headerTitle,
                          downloader: downloader,
                          currentSongs: currentSongs,
                          lang: lang,
                        ),

                        _buildStatusFilterBar(currentSongs, lang),

                        SizedBox(height: isMobile ? 8 : 12),

                        Container(
                          padding: EdgeInsets.only(
                            left: isMobile ? 8 : 14,
                            right: (isMobile ? 8 : 14) + scrollbarSafePadding,
                            top: 8,
                            bottom: 8,
                          ),
                          decoration: const BoxDecoration(
                            border: Border(bottom: BorderSide(color: Color(0xFF282828))),
                          ),
                          child: Row(
                            children: [
                              const SizedBox(
                                width: 30,
                                child: Text('#', style: TextStyle(color: Colors.grey)),
                              ),
                              const SizedBox(width: 50),
                              Expanded(
                                flex: 4,
                                child: Text(
                                  AppStrings.t(lang, 'col_title'),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(color: Colors.grey, fontSize: 12),
                                ),
                              ),
                              if (!isMobile)
                                Expanded(
                                  flex: 3,
                                  child: Text(
                                    AppStrings.t(lang, 'col_album'),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(color: Colors.grey, fontSize: 12),
                                  ),
                                ),
                              SizedBox(
                                width: 50,
                                child: Center(
                                  child: Text(
                                    AppStrings.t(lang, 'col_status'),
                                    style: const TextStyle(color: Colors.grey, fontSize: 11),
                                  ),
                                ),
                              ),
                              const SizedBox(
                                width: 44,
                                child: Align(
                                  alignment: Alignment.centerRight,
                                  child: Icon(Icons.timer_outlined, size: 16, color: Colors.grey),
                                ),
                              ),
                              const SizedBox(width: 30),
                            ],
                          ),
                        ),

                        Expanded(
                          child: activeSongsAsync.when(
                            loading: () => const Center(child: CircularProgressIndicator()),
                            error: (err, _) => Center(child: Text('Error: $err')),
                            data: (allSongs) {
                              if (allSongs.isEmpty) {
                                return Center(
                                  child: Text(
                                    AppStrings.t(lang, 'no_songs_in_view'),
                                    style: const TextStyle(color: Colors.grey, fontSize: 15),
                                  ),
                                );
                              }

                              final displayedSongs = _filterAndSortSongs(allSongs);

                              if (displayedSongs.isEmpty) {
                                return Center(
                                  child: Text(
                                    AppStrings.t(lang, 'no_songs_with_filter'),
                                    style: const TextStyle(color: Colors.grey, fontSize: 15),
                                  ),
                                );
                              }

                              return Listener(
                                onPointerSignal: _handleDesktopPointerSignal,
                                child: _FastMusicScrollbar(
                                  controller: _songListScrollController,
                                  itemCount: displayedSongs.length,
                                  isMobile: isMobile,
                                  onUserInteract: _cancelWheelAnimation,
                                  labelBuilder: (index) =>
                                      _getScrollIndicatorLabel(displayedSongs[index]),
                                  child: ListView.builder(
                                    controller: _songListScrollController,
                                    padding: EdgeInsets.only(right: scrollbarSafePadding),
                                    itemExtent: 64.0,
                                    cacheExtent: 800.0,
                                    physics: Platform.isWindows
                                        ? const NeverScrollableScrollPhysics()
                                        : const BouncingScrollPhysics(
                                            parent: AlwaysScrollableScrollPhysics(),
                                          ),
                                    itemCount: displayedSongs.length,
                                    itemBuilder: (context, index) {
                                      final song = displayedSongs[index];
                                      final isCurrent = audioService.currentSong?.id == song.id;
                                      final isLocal = _isSongLocal(song);
                                      final isDownloading = song.status == 'DOWNLOADING';

                                      final Widget songRow = Container(
                                        decoration: BoxDecoration(
                                          color: const Color(0xFF121212),
                                          border: isCurrent
                                              ? null
                                              : const Border(
                                                  bottom: BorderSide(
                                                    color: Color(0xFF282828),
                                                    width: 1,
                                                  ),
                                                ),
                                        ),
                                        padding: isCurrent
                                            ? const EdgeInsets.symmetric(
                                                horizontal: 4,
                                                vertical: 3,
                                              )
                                            : EdgeInsets.zero,
                                        child: AnimatedContainer(
                                          duration: const Duration(milliseconds: 180),
                                          decoration: isCurrent
                                              ? BoxDecoration(
                                                  color: accent.withValues(alpha: 0.1),
                                                  borderRadius: BorderRadius.circular(10),
                                                  border: Border.all(
                                                    color: accent,
                                                    width: 1.5,
                                                  ),
                                                )
                                              : null,
                                          child: GestureDetector(
                                            behavior: HitTestBehavior.opaque,
                                            onSecondaryTapDown: (details) {
                                              _showSongContextMenu(
                                                globalPosition: details.globalPosition,
                                                song: song,
                                                allPlaylists: allPlaylists,
                                                isLocal: isLocal,
                                                isDownloading: isDownloading,
                                              );
                                            },
                                            onLongPressStart: (details) {
                                              _showSongContextMenu(
                                                globalPosition: details.globalPosition,
                                                song: song,
                                                allPlaylists: allPlaylists,
                                                isLocal: isLocal,
                                                isDownloading: isDownloading,
                                              );
                                            },
                                            child: InkWell(
                                              borderRadius:
                                                  isCurrent ? BorderRadius.circular(10) : null,
                                              onTap: () {
                                                if (isLocal) {
                                                  audioService.playSong(
                                                    song,
                                                    currentQueue: displayedSongs,
                                                    contextName: headerTitle,
                                                    contextType: isPlaylistView
                                                        ? PlaybackContextType.playlist
                                                        : (isAlbumView
                                                            ? PlaybackContextType.album
                                                            : (isArtistView
                                                                ? PlaybackContextType.artist
                                                                : PlaybackContextType.library)),
                                                    contextId: isPlaylistView
                                                        ? _selectedPlaylistId
                                                        : (isAlbumView
                                                            ? _selectedAlbumName
                                                            : (isArtistView
                                                                ? _selectedArtistName
                                                                : null)),
                                                  );
                                                } else if (!isDownloading) {
                                                  downloader.downloadSingleSong(song);
                                                }
                                              },
                                              child: Padding(
                                                padding: EdgeInsets.symmetric(
                                                  horizontal: (isMobile ? 8.0 : 14.0) -
                                                      (isCurrent ? 4.0 : 0.0),
                                                ),
                                                child: Row(
                                                  crossAxisAlignment: CrossAxisAlignment.center,
                                                  children: [
                                                    SizedBox(
                                                      width: 30,
                                                      child: isCurrent
                                                          ? Icon(
                                                              audioService.isPlaying
                                                                  ? Icons.equalizer
                                                                  : Icons.pause,
                                                              color: accent,
                                                              size: 20,
                                                            )
                                                          : Text(
                                                              '${index + 1}',
                                                              style: const TextStyle(
                                                                color: Colors.grey,
                                                                fontSize: 13,
                                                              ),
                                                            ),
                                                    ),
                                                    SongCoverWidget(
                                                      song: song,
                                                      size: 40,
                                                      borderRadius: 5,
                                                    ),
                                                    const SizedBox(width: 10),
                                                    Expanded(
                                                      flex: 4,
                                                      child: Column(
                                                        mainAxisAlignment:
                                                            MainAxisAlignment.center,
                                                        crossAxisAlignment:
                                                            CrossAxisAlignment.start,
                                                        children: [
                                                          Text(
                                                            song.title,
                                                            maxLines: 1,
                                                            overflow: TextOverflow.ellipsis,
                                                            style: TextStyle(
                                                              color: isCurrent
                                                                  ? accent
                                                                  : (isLocal
                                                                      ? Colors.white
                                                                      : Colors.white70),
                                                              fontWeight: isCurrent
                                                                  ? FontWeight.bold
                                                                  : FontWeight.w500,
                                                              fontSize: 14,
                                                            ),
                                                          ),
                                                          const SizedBox(height: 2),
                                                          Text(
                                                            song.artist,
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
                                                    if (!isMobile)
                                                      Expanded(
                                                        flex: 3,
                                                        child: Padding(
                                                          padding: const EdgeInsets.only(right: 8),
                                                          child: Text(
                                                            song.album == 'Spotify Import'
                                                                ? AppStrings.t(lang, 'unknown')
                                                                : song.album,
                                                            maxLines: 1,
                                                            overflow: TextOverflow.ellipsis,
                                                            style: const TextStyle(
                                                              color: Colors.grey,
                                                              fontSize: 13,
                                                            ),
                                                          ),
                                                        ),
                                                      ),
                                                    SizedBox(
                                                      width: 50,
                                                      child: Center(
                                                        child: ListenableBuilder(
                                                          listenable: downloader,
                                                          builder: (context, _) {
                                                            final progress =
                                                                downloader.getProgress(song.id);
                                                            final activelyDownloading =
                                                                isDownloading || progress > 0;

                                                            if (activelyDownloading) {
                                                              return Row(
                                                                mainAxisAlignment:
                                                                    MainAxisAlignment.center,
                                                                mainAxisSize: MainAxisSize.min,
                                                                children: [
                                                                  SizedBox(
                                                                    width: 16,
                                                                    height: 16,
                                                                    child:
                                                                        CircularProgressIndicator(
                                                                      value: progress > 0.05
                                                                          ? progress
                                                                          : null,
                                                                      strokeWidth: 2,
                                                                      color: accent,
                                                                    ),
                                                                  ),
                                                                  const SizedBox(width: 4),
                                                                  Tooltip(
                                                                    message: AppStrings.t(
                                                                      lang,
                                                                      'cancel_download',
                                                                    ),
                                                                    child: InkWell(
                                                                      onTap: () => downloader
                                                                          .cancelSongDownload(
                                                                        song.id,
                                                                      ),
                                                                      child: const Icon(
                                                                        Icons.close,
                                                                        size: 16,
                                                                        color: Colors.redAccent,
                                                                      ),
                                                                    ),
                                                                  ),
                                                                ],
                                                              );
                                                            }

                                                            return Icon(
                                                              isLocal
                                                                  ? Icons.check_circle
                                                                  : Icons.cloud_download_outlined,
                                                              size: 18,
                                                              color:
                                                                  isLocal ? accent : Colors.amber,
                                                            );
                                                          },
                                                        ),
                                                      ),
                                                    ),
                                                    SizedBox(
                                                      width: 44,
                                                      child: Text(
                                                        _formatSeconds(song.durationSeconds),
                                                        textAlign: TextAlign.right,
                                                        style: const TextStyle(
                                                          color: Colors.grey,
                                                          fontSize: 12,
                                                        ),
                                                      ),
                                                    ),
                                                    SizedBox(
                                                      width: 30,
                                                      child: GestureDetector(
                                                        onTapDown: (details) {
                                                          _showSongContextMenu(
                                                            globalPosition:
                                                                details.globalPosition,
                                                            song: song,
                                                            allPlaylists: allPlaylists,
                                                            isLocal: isLocal,
                                                            isDownloading: isDownloading,
                                                          );
                                                        },
                                                        child: const Padding(
                                                          padding: EdgeInsets.all(6.0),
                                                          child: Icon(
                                                            Icons.more_vert,
                                                            size: 18,
                                                            color: Colors.grey,
                                                          ),
                                                        ),
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                      );

                                      if (!Platform.isAndroid) {
                                        return songRow;
                                      }

                                      return Dismissible(
                                        key: ValueKey('swipe_queue_${song.id}_$index'),
                                        direction: DismissDirection.startToEnd,
                                        dismissThresholds: const {
                                          DismissDirection.startToEnd: 0.22,
                                        },
                                        movementDuration: const Duration(milliseconds: 200),
                                        background: Container(
                                          color: isLocal ? accent : const Color(0xFF3A3A3A),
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
                                                isLocal
                                                    ? AppStrings.t(lang, 'add_to_queue')
                                                    : AppStrings.t(lang, 'not_downloaded'),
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
                                          _addSongToQueue(song, isLocal: isLocal);
                                          return false;
                                        },
                                        child: songRow,
                                      );
                                    },
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                      ],
                    ),
                  );
                }

                return Scaffold(
                  key: _scaffoldKey,
                  onDrawerChanged: (isOpen) {
                    if (_isDrawerOpen != isOpen) {
                      setState(() => _isDrawerOpen = isOpen);
                    }
                  },
                  appBar: isMobile
                      ? _buildMobileAppBar(
                          headerTitle: headerTitle,
                          downloader: downloader,
                          currentSongs: currentSongs,
                          lang: lang,
                        )
                      : null,
                  drawer: isMobile
                      ? Drawer(
                          backgroundColor: Colors.black,
                          child: _buildSidebarContent(
                            playlistsAsync,
                            allFolders,
                            playlistSongsMap,
                            isDrawer: true,
                            width: 270,
                            lang: lang,
                          ),
                        )
                      : null,
                  body: Column(
                    children: [
                      if (isDesktopPlatform)
                        DesktopTitleBar(
                          isSettingsOpen: _currentView == SelectedView.settings,
                          onSettingsPressed: _toggleSettingsView,
                          searchController: _globalSearchController,
                          searchFocusNode: _globalSearchFocusNode,
                          onSearchTap: () => _openSearch(requestFocus: false),
                          onSearchChanged: _onGlobalSearchChanged,
                          onClearSearch: _clearGlobalSearch,
                          canGoBack: _backStack.isNotEmpty,
                          canGoForward: _forwardStack.isNotEmpty,
                          onBack: _goBack,
                          onForward: _goForward,
                        ),
                      Expanded(
                        child: Row(
                          children: [
                            if (!isMobile) ...[
                              RepaintBoundary(
                                child: _buildSidebarContent(
                                  playlistsAsync,
                                  allFolders,
                                  playlistSongsMap,
                                  isDrawer: false,
                                  width: effectiveLeftWidth,
                                  lang: lang,
                                ),
                              ),
                              _ResizableDivider(
                                onDragStart: () => _dragStartLeftWidth = effectiveLeftWidth,
                                onDragOffset: (totalDx) {
                                  setState(() {
                                    final maxAllowed = (totalWidth -
                                            _minCenterWidth -
                                            (showRightPanel ? effectiveRightWidth + 12.0 : 6.0))
                                        .clamp(_minLeftWidth, _maxLeftWidth);
                                    _leftSidebarWidth = (_dragStartLeftWidth + totalDx)
                                        .clamp(_minLeftWidth, maxAllowed);
                                  });
                                },
                              ),
                            ],
                            Expanded(
                              child: RepaintBoundary(child: buildCenterContent()),
                            ),
                            if (showRightPanel) ...[
                              _ResizableDivider(
                                onDragStart: () => _dragStartRightWidth = effectiveRightWidth,
                                onDragOffset: (totalDx) {
                                  setState(() {
                                    final maxAllowed = (totalWidth -
                                            _minCenterWidth -
                                            effectiveLeftWidth -
                                            12.0)
                                        .clamp(_minRightWidth, _maxRightWidth);
                                    _rightPanelWidth = (_dragStartRightWidth - totalDx)
                                        .clamp(_minRightWidth, maxAllowed);
                                  });
                                },
                              ),
                              RepaintBoundary(
                                child: NowPlayingPanel(
                                  width: effectiveRightWidth,
                                  isLyricsOpen: _currentView == SelectedView.lyrics,
                                  onOpenArtist: _openArtist,
                                  onOpenLyrics: _toggleLyricsView,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      PlayerBar(
                        isLyricsOpen: _currentView == SelectedView.lyrics,
                        onToggleLyrics: _toggleLyricsView,
                        onOpenContext: () => _openCurrentPlaybackContext(allPlaylists),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        );
      },
    );
  }
}

/// Separador vertical arrastrable 1:1 en coordenadas globales
class _ResizableDivider extends StatefulWidget {
  final VoidCallback onDragStart;
  final ValueChanged<double> onDragOffset;

  const _ResizableDivider({
    required this.onDragStart,
    required this.onDragOffset,
  });

  @override
  State<_ResizableDivider> createState() => _ResizableDividerState();
}

class _ResizableDividerState extends State<_ResizableDivider> {
  bool _isHovered = false;
  bool _isDragging = false;
  double _dragStartGlobalX = 0.0;

  @override
  Widget build(BuildContext context) {
    final bool active = _isHovered || _isDragging;
    final accent = Theme.of(context).colorScheme.primary;

    return MouseRegion(
      cursor: SystemMouseCursors.resizeColumn,
      onEnter: (_) => setState(() => _isHovered = true),
      onExit: (_) => setState(() => _isHovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        dragStartBehavior: DragStartBehavior.down,
        onHorizontalDragStart: (details) {
          _dragStartGlobalX = details.globalPosition.dx;
          widget.onDragStart();
          setState(() => _isDragging = true);
        },
        onHorizontalDragUpdate: (details) {
          widget.onDragOffset(details.globalPosition.dx - _dragStartGlobalX);
        },
        onHorizontalDragEnd: (_) => setState(() => _isDragging = false),
        onHorizontalDragCancel: () => setState(() => _isDragging = false),
        child: Container(
          width: 6,
          color: Colors.black,
          alignment: Alignment.center,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            width: active ? 2.5 : 1.0,
            color: _isDragging
                ? accent
                : (active ? Colors.white38 : const Color(0xFF1F1F1F)),
          ),
        ),
      ),
    );
  }
}

class _EditablePlaylistCover extends StatefulWidget {
  final double size;
  final String? customCoverPath;
  final List<Song> songs;
  final bool isMobile;
  final String editPhotoLabel;
  final VoidCallback onEdit;

  const _EditablePlaylistCover({
    required this.size,
    required this.customCoverPath,
    required this.songs,
    required this.isMobile,
    required this.editPhotoLabel,
    required this.onEdit,
  });

  @override
  State<_EditablePlaylistCover> createState() => _EditablePlaylistCoverState();
}

class _EditablePlaylistCoverState extends State<_EditablePlaylistCover> {
  bool _isHovered = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _isHovered = true),
      onExit: (_) => setState(() => _isHovered = false),
      child: GestureDetector(
        onTap: widget.onEdit,
        child: Stack(
          children: [
            PlaylistCoverWidget(
              customCoverPath: widget.customCoverPath,
              songs: widget.songs,
              size: widget.size,
              borderRadius: 8,
            ),
            Positioned.fill(
              child: AnimatedOpacity(
                opacity: _isHovered ? 1.0 : 0.0,
                duration: const Duration(milliseconds: 140),
                child: Container(
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.65),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Icon(Icons.edit, color: Colors.white, size: 28),
                      const SizedBox(height: 6),
                      Text(
                        widget.editPhotoLabel,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            if (widget.isMobile)
              Positioned(
                right: 4,
                bottom: 4,
                child: Container(
                  padding: const EdgeInsets.all(5),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.72),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.edit, color: Colors.white, size: 14),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _EditablePlaylistTitle extends StatefulWidget {
  final String title;
  final bool isMobile;
  final VoidCallback onEdit;

  const _EditablePlaylistTitle({
    required this.title,
    required this.isMobile,
    required this.onEdit,
  });

  @override
  State<_EditablePlaylistTitle> createState() => _EditablePlaylistTitleState();
}

class _EditablePlaylistTitleState extends State<_EditablePlaylistTitle> {
  bool _isHovered = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _isHovered = true),
      onExit: (_) => setState(() => _isHovered = false),
      child: GestureDetector(
        onTap: widget.onEdit,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                widget.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: widget.isMobile ? 22 : 34,
                  fontWeight: FontWeight.bold,
                  decoration: _isHovered ? TextDecoration.underline : TextDecoration.none,
                  decorationColor: Colors.white54,
                ),
              ),
            ),
            const SizedBox(width: 8),
            AnimatedOpacity(
              opacity: (_isHovered || widget.isMobile) ? 1.0 : 0.0,
              duration: const Duration(milliseconds: 140),
              child: Icon(
                Icons.edit,
                size: widget.isMobile ? 16 : 20,
                color: Colors.white70,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Barra de desplazamiento interactiva para Windows y Android con etiqueta flotante dinámica
class _FastMusicScrollbar extends StatefulWidget {
  final ScrollController controller;
  final Widget child;
  final int itemCount;
  final bool isMobile;
  final String Function(int index) labelBuilder;
  final VoidCallback? onUserInteract;

  const _FastMusicScrollbar({
    required this.controller,
    required this.child,
    required this.itemCount,
    required this.isMobile,
    required this.labelBuilder,
    this.onUserInteract,
  });

  @override
  State<_FastMusicScrollbar> createState() => _FastMusicScrollbarState();
}

class _FastMusicScrollbarState extends State<_FastMusicScrollbar> {
  static const double _trackVerticalPadding = 6.0;

  bool _isDragging = false;
  bool _isHovering = false;
  bool _showBubble = false;
  double _dragGrabOffset = 0.0;
  Timer? _hideBubbleTimer;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onScrollChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void didUpdateWidget(covariant _FastMusicScrollbar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onScrollChanged);
      widget.controller.addListener(_onScrollChanged);
    }
    if (oldWidget.itemCount != widget.itemCount) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() {});
      });
    }
  }

  @override
  void dispose() {
    _hideBubbleTimer?.cancel();
    widget.controller.removeListener(_onScrollChanged);
    super.dispose();
  }

  void _onScrollChanged() {
    if (mounted) setState(() {});
  }

  void _scheduleHideBubble([Duration delay = const Duration(milliseconds: 450)]) {
    _hideBubbleTimer?.cancel();
    _hideBubbleTimer = Timer(delay, () {
      if (mounted && !_isDragging) {
        setState(() => _showBubble = false);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;
    final childWithoutDefaultScrollbar = ScrollConfiguration(
      behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
      child: widget.child,
    );

    return NotificationListener<ScrollMetricsNotification>(
      onNotification: (_) {
        if (mounted) setState(() {});
        return false;
      },
      child: LayoutBuilder(
        builder: (context, constraints) {
          final trackHeight = constraints.maxHeight;
          final hasPosition =
              widget.controller.hasClients && widget.controller.positions.length == 1;

          double maxExtent = 0.0;
          double viewport = 0.0;
          double pixels = 0.0;

          if (hasPosition) {
            final pos = widget.controller.position;
            maxExtent = pos.maxScrollExtent;
            viewport = pos.viewportDimension;
            pixels = pos.pixels;
          }

          final usableHeight =
              (trackHeight - _trackVerticalPadding * 2).clamp(0.0, double.infinity);
          final bool canScroll = hasPosition &&
              maxExtent > 0.0 &&
              viewport > 0.0 &&
              widget.itemCount > 0 &&
              usableHeight >= 36.0;

          if (!canScroll) {
            return childWithoutDefaultScrollbar;
          }

          final totalContent = maxExtent + viewport;
          final maxThumb = (usableHeight * 0.55).clamp(16.0, usableHeight);
          final minThumb = 44.0.clamp(16.0, maxThumb);
          final thumbHeight =
              ((viewport / totalContent) * usableHeight).clamp(minThumb, maxThumb);
          final availableTrack = (usableHeight - thumbHeight).clamp(1.0, double.infinity);
          final scrollFraction = (pixels / maxExtent).clamp(0.0, 1.0);
          final thumbTop = _trackVerticalPadding + scrollFraction * availableTrack;

          final activeIndex =
              (scrollFraction * (widget.itemCount - 1)).round().clamp(0, widget.itemCount - 1);
          final activeLabel = widget.labelBuilder(activeIndex);

          final double hitStripWidth = widget.isMobile ? 28.0 : 22.0;
          final double visualThumbWidth = _isDragging
              ? (widget.isMobile ? 10.0 : 9.0)
              : (_isHovering ? 8.0 : 6.0);

          final double bubbleTop = (thumbTop + thumbHeight / 2 - 20.0)
              .clamp(4.0, (trackHeight - 44.0).clamp(4.0, double.infinity));

          void jumpToLocalY(double localY, {required bool animate}) {
            final desiredTop =
                (localY - _dragGrabOffset - _trackVerticalPadding).clamp(0.0, availableTrack);
            final newFraction = (desiredTop / availableTrack).clamp(0.0, 1.0);
            final targetOffset = newFraction * maxExtent;

            if (animate) {
              widget.controller.animateTo(
                targetOffset,
                duration: const Duration(milliseconds: 240),
                curve: Curves.easeOutCubic,
              );
            } else {
              widget.controller.jumpTo(targetOffset);
            }
          }

          return Stack(
            clipBehavior: Clip.none,
            children: [
              childWithoutDefaultScrollbar,
              Positioned(
                right: hitStripWidth + 10,
                top: bubbleTop,
                child: IgnorePointer(
                  child: AnimatedOpacity(
                    opacity: _showBubble ? 1.0 : 0.0,
                    duration: const Duration(milliseconds: 140),
                    curve: Curves.easeOut,
                    child: AnimatedScale(
                      scale: _showBubble ? 1.0 : 0.9,
                      duration: const Duration(milliseconds: 140),
                      curve: Curves.easeOut,
                      child: Container(
                        constraints: const BoxConstraints(minWidth: 42, minHeight: 38),
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: accent,
                          borderRadius: BorderRadius.circular(20),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.45),
                              blurRadius: 10,
                              offset: const Offset(0, 3),
                            ),
                          ],
                        ),
                        child: Text(
                          activeLabel,
                          maxLines: 1,
                          softWrap: false,
                          style: const TextStyle(
                            color: Colors.black,
                            fontWeight: FontWeight.bold,
                            fontSize: 14,
                            letterSpacing: 0.2,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              Positioned(
                top: 0,
                bottom: 0,
                right: 0,
                width: hitStripWidth,
                child: MouseRegion(
                  cursor: _isDragging
                      ? SystemMouseCursors.grabbing
                      : SystemMouseCursors.grab,
                  onEnter: (_) => setState(() => _isHovering = true),
                  onExit: (_) => setState(() => _isHovering = false),
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTapUp: (details) {
                      widget.onUserInteract?.call();
                      _hideBubbleTimer?.cancel();
                      _dragGrabOffset = thumbHeight / 2;
                      setState(() => _showBubble = true);
                      jumpToLocalY(details.localPosition.dy, animate: true);
                      _scheduleHideBubble(const Duration(milliseconds: 650));
                    },
                    onVerticalDragStart: (details) {
                      widget.onUserInteract?.call();
                      _hideBubbleTimer?.cancel();
                      final localY = details.localPosition.dy;
                      final touchedThumb =
                          localY >= thumbTop - 10 && localY <= thumbTop + thumbHeight + 10;

                      _dragGrabOffset = touchedThumb ? (localY - thumbTop) : (thumbHeight / 2);

                      setState(() {
                        _isDragging = true;
                        _showBubble = true;
                      });

                      if (!touchedThumb) {
                        jumpToLocalY(localY, animate: false);
                      }
                    },
                    onVerticalDragUpdate: (details) {
                      if (!_isDragging) return;
                      jumpToLocalY(details.localPosition.dy, animate: false);
                    },
                    onVerticalDragEnd: (_) {
                      setState(() => _isDragging = false);
                      _scheduleHideBubble();
                    },
                    onVerticalDragCancel: () {
                      setState(() => _isDragging = false);
                      _scheduleHideBubble();
                    },
                    child: Stack(
                      children: [
                        Positioned.fill(
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 160),
                            margin: EdgeInsets.symmetric(
                              vertical: _trackVerticalPadding,
                              horizontal: (hitStripWidth - visualThumbWidth) / 2,
                            ),
                            decoration: BoxDecoration(
                              color: (_isDragging || _isHovering)
                                  ? Colors.white.withValues(alpha: 0.08)
                                  : Colors.transparent,
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                        ),
                        Positioned(
                          top: thumbTop,
                          left: 0,
                          right: 0,
                          height: thumbHeight,
                          child: Center(
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 120),
                              width: visualThumbWidth,
                              height: thumbHeight,
                              decoration: BoxDecoration(
                                color: _isDragging
                                    ? accent
                                    : (_isHovering
                                        ? Colors.white.withValues(alpha: 0.7)
                                        : Colors.white.withValues(alpha: 0.35)),
                                borderRadius: BorderRadius.circular(10),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}