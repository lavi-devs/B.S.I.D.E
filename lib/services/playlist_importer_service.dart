import 'dart:async';
import 'dart:convert';
import 'package:drift/drift.dart';
import 'package:http/http.dart' as http;
import 'package:uuid/uuid.dart';
import '../data/database.dart';
import 'metadata_service.dart';

class ImportedTrackInfo {
  final String title;
  final String artist;
  final String album;
  final int durationSeconds;
  final String? coverUrl;
  final String? artistImageUrl;

  ImportedTrackInfo({
    required this.title,
    required this.artist,
    this.album = 'Desconocido',
    required this.durationSeconds,
    this.coverUrl,
    this.artistImageUrl,
  });
}

class PlaylistImporterService {
  final AppDatabase _db;
  final MetadataService _metadataService;
  final _uuid = const Uuid();

  PlaylistImporterService(this._db, this._metadataService);

  Future<String> importFromUrl(String url, {String? customName}) async {
    final cleanUrl = url.trim();
    String playlistTitle =
        customName?.trim().isNotEmpty == true ? customName!.trim() : 'Playlist Importada';
    List<ImportedTrackInfo> tracks = [];

    if (cleanUrl.contains('spotify.com/playlist/')) {
      final result = await _scrapeSpotifyPlaylist(cleanUrl);
      if (customName == null || customName.trim().isEmpty) {
        playlistTitle = result.$1;
      }
      tracks = result.$2;
    } else if (cleanUrl.contains('deezer.com') && cleanUrl.contains('playlist/')) {
      final result = await _fetchDeezerPlaylist(cleanUrl);
      if (customName == null || customName.trim().isEmpty) {
        playlistTitle = result.$1;
      }
      tracks = result.$2;
    } else {
      throw Exception('Formato de URL no soportado. Usa un enlace público de Spotify o Deezer.');
    }

    if (tracks.isEmpty) {
      throw Exception('No se encontraron canciones. Asegúrate de que la playlist sea pública.');
    }

    // 1. Crear la playlist en SQLite
    final playlistId = _uuid.v4();
    await _db.createOrUpdatePlaylist(
      PlaylistsCompanion.insert(
        id: playlistId,
        name: playlistTitle,
        sourceUrl: Value(cleanUrl),
        updatedAt: Value(DateTime.now()),
      ),
    );

    // 2. Insertar canciones o vincular con locales existentes
    for (final track in tracks) {
      final existing = await _db.findMatchingSong(track.title, track.artist);
      String songId;

      if (existing != null) {
        songId = existing.id;
        final needsAlbum = existing.album == 'Spotify Import' || existing.album == 'Desconocido';
        final hasNewAlbum = track.album != 'Desconocido' && track.album.trim().isNotEmpty;
        if ((needsAlbum && hasNewAlbum) ||
            (existing.coverUrl == null && track.coverUrl != null) ||
            (existing.artistImageUrl == null && track.artistImageUrl != null)) {
          await _db.updateSongMetadata(
            songId: existing.id,
            album: (needsAlbum && hasNewAlbum) ? track.album : null,
            coverUrl: existing.coverUrl == null ? track.coverUrl : null,
            artistImageUrl: existing.artistImageUrl == null ? track.artistImageUrl : null,
          );
        }
      } else {
        songId = _uuid.v4();
        await _db.upsertSong(
          SongsCompanion.insert(
            id: songId,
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
      }

      await _db.addSongToPlaylist(playlistId, songId);
    }

    await _db.relinkCloudSongsWithLocal();

    // 3. Completar álbumes, portadas y fotos restantes en segundo plano
    unawaited(_metadataService.enrichMissingMetadata());

    return playlistTitle;
  }

  Future<(String, List<ImportedTrackInfo>)> _scrapeSpotifyPlaylist(String url) async {
    final regExp = RegExp(r'playlist/([a-zA-Z0-9]+)');
    final match = regExp.firstMatch(url);
    if (match == null) throw Exception('ID de playlist de Spotify inválido.');
    final spotifyId = match.group(1)!;

    final embedUrl = Uri.parse('https://open.spotify.com/embed/playlist/$spotifyId');
    final response = await http.get(embedUrl, headers: {
      'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36',
    });

    if (response.statusCode != 200) {
      throw Exception('Error al conectar con Spotify (Código ${response.statusCode}).');
    }

    final html = response.body;
    final nextDataMatch = RegExp(
      r'<script id="__NEXT_DATA__" type="application/json">(.*?)</script>',
      dotAll: true,
    ).firstMatch(html);

    if (nextDataMatch == null) {
      throw Exception('No se pudo leer la estructura de la playlist de Spotify.');
    }

    final jsonData = jsonDecode(nextDataMatch.group(1)!);
    final entity = jsonData['props']?['pageProps']?['state']?['data']?['entity'];
    if (entity == null) throw Exception('Playlist privada o no disponible.');

    final String title = (entity['name'] ?? entity['title'] ?? 'Spotify Playlist').toString();
    final List<dynamic> trackList = entity['trackList'] ?? [];

    final List<ImportedTrackInfo> results = [];
    for (final item in trackList) {
      final trackTitle = (item['title'] ?? '').toString().trim();
      final rawArtist =
          (item['subtitle'] ?? 'Desconocido').toString().replaceAll('\u00a0', ' ').trim();
      final primaryArtist = rawArtist.split(',').first.trim();
      final durationMs = (item['duration'] is int) ? item['duration'] as int : 0;
      final durationSec = durationMs > 0 ? (durationMs / 1000).round() : 0;

      if (trackTitle.isNotEmpty) {
        results.add(
          ImportedTrackInfo(
            title: trackTitle,
            artist: primaryArtist,
            album: 'Desconocido',
            durationSeconds: durationSec,
          ),
        );
      }
    }

    // Enriquecer inmediatamente las 6 primeras canciones para que el mosaico 2x2 y la vista inicial tengan portadas reales al instante
    final initialBatchCount = results.length < 6 ? results.length : 6;
    await Future.wait(
      List.generate(initialBatchCount, (i) async {
        final t = results[i];
        final meta = await _metadataService.fetchTrackMetadata(t.title, t.artist);
        if (meta != null) {
          results[i] = ImportedTrackInfo(
            title: t.title,
            artist: t.artist,
            album: meta.album ?? t.album,
            durationSeconds: t.durationSeconds,
            coverUrl: meta.coverUrl,
            artistImageUrl: meta.artistImageUrl,
          );
        }
      }),
    );

    return (title, results);
  }

  Future<(String, List<ImportedTrackInfo>)> _fetchDeezerPlaylist(String url) async {
    final regExp = RegExp(r'playlist/(\d+)');
    final match = regExp.firstMatch(url);
    if (match == null) throw Exception('ID de playlist de Deezer inválido.');
    final deezerId = match.group(1)!;

    final apiUrl = Uri.parse('https://api.deezer.com/playlist/$deezerId');
    final response = await http.get(apiUrl);
    if (response.statusCode != 200) {
      throw Exception('No se pudo obtener la playlist de Deezer.');
    }

    final data = jsonDecode(response.body);
    final title = (data['title'] ?? 'Deezer Playlist').toString();
    final List<dynamic> tracksData = data['tracks']?['data'] ?? [];

    final List<ImportedTrackInfo> results = [];
    for (final item in tracksData) {
      results.add(
        ImportedTrackInfo(
          title: (item['title'] ?? '').toString(),
          artist: (item['artist']?['name'] ?? 'Desconocido').toString(),
          album: (item['album']?['title'] ?? 'Desconocido').toString(),
          durationSeconds: (item['duration'] is int) ? item['duration'] as int : 0,
          coverUrl: (item['album']?['cover_big'] ?? item['album']?['cover_medium'])?.toString(),
          artistImageUrl:
              (item['artist']?['picture_big'] ?? item['artist']?['picture_medium'])?.toString(),
        ),
      );
    }
    return (title, results);
  }
}