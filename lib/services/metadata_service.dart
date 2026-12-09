import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import '../data/database.dart';
import 'app_settings_service.dart';

class TrackMetadata {
  final String? album;
  final String? coverUrl;
  final String? artistImageUrl;

  const TrackMetadata({
    this.album,
    this.coverUrl,
    this.artistImageUrl,
  });
}

class MetadataService {
  final AppDatabase _db;
  final AppSettingsService? _settings;
  bool _isEnriching = false;
  final Map<String, String> _artistImageCache = {};

  MetadataService(this._db, [this._settings]);

  Future<TrackMetadata?> fetchTrackMetadata(String title, String artist) async {
    if (_settings?.offlineOnlyMode ?? false) return null;

    final cleanTitle = AppDatabase.normalizeMusicText(title, isTitle: true);
    final primaryArtist = artist.split(',').first.trim();
    final cleanArtist = AppDatabase.normalizeMusicText(primaryArtist, isTitle: false);

    if (cleanTitle.isEmpty) return null;

    // 1. Consulta principal en Deezer (álbum real + portada + foto de artista)
    TrackMetadata? meta = await _queryDeezer(
      'artist:"$primaryArtist" track:"$cleanTitle"',
      cleanTitle,
      cleanArtist,
    );

    meta ??= await _queryDeezer(
      '$primaryArtist $cleanTitle',
      cleanTitle,
      cleanArtist,
    );

    // 2. Respaldo en iTunes Search API si Deezer no encontró coincidencia
    if (meta == null || meta.album == null || meta.coverUrl == null) {
      final itunes = await _queryItunes('$primaryArtist $cleanTitle');
      if (itunes != null) {
        meta = TrackMetadata(
          album: meta?.album ?? itunes.album,
          coverUrl: meta?.coverUrl ?? itunes.coverUrl,
          artistImageUrl: meta?.artistImageUrl ?? _artistImageCache[cleanArtist],
        );
      }
    }

    if (meta?.artistImageUrl != null && cleanArtist.isNotEmpty) {
      _artistImageCache[cleanArtist] = meta!.artistImageUrl!;
    }

    return meta;
  }

  Future<TrackMetadata?> _queryDeezer(
    String query,
    String normTitle,
    String normArtist,
  ) async {
    try {
      final uri = Uri.parse(
        'https://api.deezer.com/search?q=${Uri.encodeQueryComponent(query)}&limit=5',
      );
      final resp = await http.get(uri).timeout(const Duration(seconds: 7));
      if (resp.statusCode != 200) return null;

      final decoded = jsonDecode(resp.body);
      final List<dynamic> items = decoded['data'] ?? [];
      if (items.isEmpty) return null;

      Map<String, dynamic>? best;
      for (final raw in items) {
        if (raw is! Map<String, dynamic>) continue;
        final itemTitle = AppDatabase.normalizeMusicText((raw['title'] ?? '').toString());
        final itemArtist = AppDatabase.normalizeMusicText(
          (raw['artist']?['name'] ?? '').toString(),
          isTitle: false,
        );
        if (itemTitle == normTitle &&
            (normArtist.isEmpty ||
                itemArtist == normArtist ||
                itemArtist.contains(normArtist) ||
                normArtist.contains(itemArtist))) {
          best = raw;
          break;
        }
      }

      best ??= items.first as Map<String, dynamic>;

      final albumTitle = best['album']?['title']?.toString().trim();
      final cover = (best['album']?['cover_big'] ??
              best['album']?['cover_medium'] ??
              best['album']?['cover'])
          ?.toString();
      final artistPic = (best['artist']?['picture_big'] ??
              best['artist']?['picture_medium'] ??
              best['artist']?['picture'])
          ?.toString();

      return TrackMetadata(
        album: (albumTitle != null && albumTitle.isNotEmpty) ? albumTitle : null,
        coverUrl: (cover != null && cover.isNotEmpty) ? cover : null,
        artistImageUrl: (artistPic != null && artistPic.isNotEmpty) ? artistPic : null,
      );
    } catch (_) {
      return null;
    }
  }

  Future<TrackMetadata?> _queryItunes(String query) async {
    try {
      final uri = Uri.parse(
        'https://itunes.apple.com/search?term=${Uri.encodeQueryComponent(query)}&entity=song&limit=3',
      );
      final resp = await http.get(uri).timeout(const Duration(seconds: 7));
      if (resp.statusCode != 200) return null;

      final decoded = jsonDecode(resp.body);
      final List<dynamic> results = decoded['results'] ?? [];
      if (results.isEmpty) return null;

      final first = results.first as Map<String, dynamic>;
      final album = first['collectionName']?.toString().trim();
      final artwork = first['artworkUrl100']
          ?.toString()
          .replaceAll('100x100bb', '600x600bb');

      return TrackMetadata(
        album: (album != null && album.isNotEmpty) ? album : null,
        coverUrl: (artwork != null && artwork.isNotEmpty) ? artwork : null,
      );
    } catch (_) {
      return null;
    }
  }

  /// Rellena en segundo plano álbum real, portada y foto de artista en canciones incompletas
  Future<void> enrichMissingMetadata() async {
    if (_isEnriching || (_settings?.offlineOnlyMode ?? false)) return;
    _isEnriching = true;

    try {
      final songsToEnrich = await _db.getSongsNeedingMetadata();
      if (songsToEnrich.isEmpty) return;

      final queue = List<Song>.from(songsToEnrich);
      final workerCount = math.min(3, queue.length);

      final workers = List.generate(workerCount, (_) async {
        while (queue.isNotEmpty) {
          if (_settings?.offlineOnlyMode ?? false) break;
          final song = queue.removeAt(0);
          try {
            final meta = await fetchTrackMetadata(song.title, song.artist);
            if (meta != null) {
              final needsAlbum = song.album.trim().isEmpty ||
                  song.album == 'Spotify Import' ||
                  song.album == 'Desconocido';
              final needsCover = (song.coverUrl == null || song.coverUrl!.isEmpty) &&
                  (song.localCoverPath == null || song.localCoverPath!.isEmpty);
              final needsArtistImg =
                  song.artistImageUrl == null || song.artistImageUrl!.isEmpty;

              final newAlbum = needsAlbum ? meta.album : null;
              final newCover = needsCover ? meta.coverUrl : null;
              final newArtistImg = needsArtistImg ? meta.artistImageUrl : null;

              if (newAlbum != null || newCover != null || newArtistImg != null) {
                await _db.updateSongMetadata(
                  songId: song.id,
                  album: newAlbum,
                  coverUrl: newCover,
                  artistImageUrl: newArtistImg,
                );
              }
            }
          } catch (e) {
            debugPrint('Error enriqueciendo metadatos (${song.title}): $e');
          }
          await Future.delayed(const Duration(milliseconds: 140));
        }
      });

      await Future.wait(workers);
    } finally {
      _isEnriching = false;
    }
  }
}