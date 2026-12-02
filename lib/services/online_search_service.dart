import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;

typedef JsonMap = Map<String, dynamic>;

class OnlineTrack {
  final int id;
  final String title;
  final String artist;
  final String album;
  final int durationSeconds;
  final String? coverUrl;
  final String? artistImageUrl;

  const OnlineTrack({
    required this.id,
    required this.title,
    required this.artist,
    required this.album,
    required this.durationSeconds,
    this.coverUrl,
    this.artistImageUrl,
  });
}

class OnlineArtist {
  final int id;
  final String name;
  final String? imageUrl;
  final int fanCount;

  const OnlineArtist({
    required this.id,
    required this.name,
    this.imageUrl,
    this.fanCount = 0,
  });
}

class OnlineAlbum {
  final int id;
  final String title;
  final String artist;
  final String? coverUrl;
  final int trackCount;

  const OnlineAlbum({
    required this.id,
    required this.title,
    required this.artist,
    this.coverUrl,
    this.trackCount = 0,
  });
}

class OnlinePlaylist {
  final int id;
  final String title;
  final String creator;
  final String? coverUrl;
  final int trackCount;

  const OnlinePlaylist({
    required this.id,
    required this.title,
    required this.creator,
    this.coverUrl,
    this.trackCount = 0,
  });
}

class OnlineSearchResults {
  final List<OnlineTrack> tracks;
  final List<OnlineArtist> artists;
  final List<OnlineAlbum> albums;
  final List<OnlinePlaylist> playlists;

  const OnlineSearchResults({
    this.tracks = const [],
    this.artists = const [],
    this.albums = const [],
    this.playlists = const [],
  });

  bool get isEmpty =>
      tracks.isEmpty && artists.isEmpty && albums.isEmpty && playlists.isEmpty;
}

class OnlineSearchService {
  static const Duration _timeout = Duration(seconds: 8);

  Future<OnlineSearchResults> searchAll(String query) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return const OnlineSearchResults();

    final encoded = Uri.encodeQueryComponent(trimmed);
    final results = await Future.wait([
      _fetchList('https://api.deezer.com/search/track?q=$encoded&limit=25'),
      _fetchList('https://api.deezer.com/search/artist?q=$encoded&limit=15'),
      _fetchList('https://api.deezer.com/search/album?q=$encoded&limit=15'),
      _fetchList('https://api.deezer.com/search/playlist?q=$encoded&limit=15'),
    ]);

    final tracks = results[0]
        .map((item) => _parseTrack(item))
        .whereType<OnlineTrack>()
        .toList();

    final artists = results[1]
        .map((item) {
          final id = item['id'];
          final name = (item['name'] ?? '').toString().trim();
          if (id is! int || name.isEmpty) return null;
          return OnlineArtist(
            id: id,
            name: name,
            imageUrl: (item['picture_big'] ?? item['picture_medium'] ?? item['picture'])
                ?.toString(),
            fanCount: item['nb_fan'] is int ? item['nb_fan'] as int : 0,
          );
        })
        .whereType<OnlineArtist>()
        .toList();

    final albums = results[2]
        .map((item) {
          final id = item['id'];
          final title = (item['title'] ?? '').toString().trim();
          if (id is! int || title.isEmpty) return null;
          return OnlineAlbum(
            id: id,
            title: title,
            artist: (item['artist']?['name'] ?? 'Desconocido').toString().trim(),
            coverUrl:
                (item['cover_big'] ?? item['cover_medium'] ?? item['cover'])?.toString(),
            trackCount: item['nb_tracks'] is int ? item['nb_tracks'] as int : 0,
          );
        })
        .whereType<OnlineAlbum>()
        .toList();

    final playlists = results[3]
        .map((item) {
          final id = item['id'];
          final title = (item['title'] ?? '').toString().trim();
          if (id is! int || title.isEmpty) return null;
          return OnlinePlaylist(
            id: id,
            title: title,
            creator: (item['user']?['name'] ?? 'Deezer').toString().trim(),
            coverUrl: (item['picture_big'] ?? item['picture_medium'] ?? item['picture'])
                ?.toString(),
            trackCount: item['nb_tracks'] is int ? item['nb_tracks'] as int : 0,
          );
        })
        .whereType<OnlinePlaylist>()
        .toList();

    return OnlineSearchResults(
      tracks: tracks,
      artists: artists,
      albums: albums,
      playlists: playlists,
    );
  }

  /// Búsqueda dirigida para encontrar versiones específicas (remix, live, slowed, instrumental, etc.)
  Future<List<OnlineTrack>> searchTracksByVariant(
    String query,
    String variantKeyword,
  ) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty || variantKeyword.trim().isEmpty) return const [];

    final combined = Uri.encodeQueryComponent('$trimmed${variantKeyword.trim()}');
    final items =
        await _fetchList('https://api.deezer.com/search/track?q=$combined&limit=25');
    return items.map((item) => _parseTrack(item)).whereType<OnlineTrack>().toList();
  }

  Future<List<OnlineTrack>> fetchAlbumTracks(
    int albumId, {
    required String albumTitle,
    String? albumCoverUrl,
  }) async {
    final items =
        await _fetchList('https://api.deezer.com/album/$albumId/tracks?limit=100');
    return items
        .map(
          (item) => _parseTrack(
            item,
            fallbackAlbum: albumTitle,
            fallbackCoverUrl: albumCoverUrl,
          ),
        )
        .whereType<OnlineTrack>()
        .toList();
  }

  Future<List<OnlineTrack>> fetchArtistTopTracks(
    int artistId, {
    String? artistImageUrl,
  }) async {
    final items =
        await _fetchList('https://api.deezer.com/artist/$artistId/top?limit=30');
    return items
        .map((item) => _parseTrack(item, fallbackArtistImageUrl: artistImageUrl))
        .whereType<OnlineTrack>()
        .toList();
  }

  Future<List<OnlineTrack>> fetchPlaylistTracks(int playlistId) async {
    final items =
        await _fetchList('https://api.deezer.com/playlist/$playlistId/tracks?limit=100');
    return items
        .map((item) => _parseTrack(item))
        .whereType<OnlineTrack>()
        .toList();
  }

  Future<List<JsonMap>> _fetchList(String url) async {
    final resp = await http.get(Uri.parse(url)).timeout(_timeout);
    if (resp.statusCode != 200) {
      throw Exception('Error HTTP ${resp.statusCode}');
    }
    final decoded = jsonDecode(resp.body);
    final rawList = decoded['data'];
    if (rawList is! List) return const [];
    return rawList.whereType<JsonMap>().toList();
  }

  OnlineTrack? _parseTrack(
    JsonMap item, {
    String? fallbackAlbum,
    String? fallbackCoverUrl,
    String? fallbackArtistImageUrl,
  }) {
    final id = item['id'];
    final title = (item['title'] ?? '').toString().trim();
    if (id is! int || title.isEmpty) return null;

    final artistObj = item['artist'] is Map ? item['artist'] as Map : null;
    final albumObj = item['album'] is Map ? item['album'] as Map : null;

    final artistName = (artistObj?['name'] ?? 'Desconocido').toString().trim();
    final albumTitle =
        (albumObj?['title'] ?? fallbackAlbum ?? 'Desconocido').toString().trim();
    final cover = (albumObj?['cover_big'] ??
            albumObj?['cover_medium'] ??
            albumObj?['cover'] ??
            fallbackCoverUrl)
        ?.toString();
    final artistImg = (artistObj?['picture_big'] ??
            artistObj?['picture_medium'] ??
            artistObj?['picture'] ??
            fallbackArtistImageUrl)
        ?.toString();
    final duration = item['duration'] is int ? item['duration'] as int : 0;

    return OnlineTrack(
      id: id,
      title: title,
      artist: artistName,
      album: albumTitle.isNotEmpty ? albumTitle : 'Desconocido',
      durationSeconds: duration,
      coverUrl: cover,
      artistImageUrl: artistImg,
    );
  }
}