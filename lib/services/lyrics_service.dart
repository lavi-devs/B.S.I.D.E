import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:drift/drift.dart' show Value;
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import '../data/database.dart';
import 'app_settings_service.dart';

typedef JsonMap = Map<String, dynamic>;

class LyricLine {
  final Duration timestamp;
  final String text;

  const LyricLine({
    required this.timestamp,
    required this.text,
  });
}

class LyricsData {
  final String songId;
  final List<LyricLine> syncedLines;
  final String? plainLyrics;
  final bool isInstrumental;
  final int offsetMs;
  final String source;

  const LyricsData({
    required this.songId,
    this.syncedLines = const [],
    this.plainLyrics,
    this.isInstrumental = false,
    this.offsetMs = 0,
    this.source = 'lrclib',
  });

  bool get hasSynced => syncedLines.isNotEmpty;
  bool get hasPlain => plainLyrics != null && plainLyrics!.trim().isNotEmpty;
  bool get isEmpty => !hasSynced && !hasPlain && !isInstrumental;

  LyricsData copyWith({int? offsetMs}) {
    return LyricsData(
      songId: songId,
      syncedLines: syncedLines,
      plainLyrics: plainLyrics,
      isInstrumental: isInstrumental,
      offsetMs: offsetMs ?? this.offsetMs,
      source: source,
    );
  }
}

class LyricsService {
  static const Duration _timeout = Duration(seconds: 9);
  static const Map<String, String> _headers = {
    'User-Agent': 'BSIDE/1.0 (https://github.com/lavi-devs/B.S.I.D.E)',
  };
  static final RegExp _lrcTimestampRegex = RegExp(r'\[(\d{1,2}):(\d{2})(?:[.:](\d{1,3}))?\]');

  final AppDatabase _db;
  final AppSettingsService? _settings;

  LyricsService(this._db, [this._settings]);

  Future<LyricsData?> getLyrics(Song song, {bool forceRefresh = false}) async {
    final isOfflineOnly = _settings?.offlineOnlyMode ?? false;

    // 1. Caché local en SQLite (funciona offline)
    if (!forceRefresh || isOfflineOnly) {
      final cached = await _db.getLyricsForSong(song.id);
      if (cached != null) {
        return _fromDbRow(cached);
      }
    } else {
      await _db.deleteLyricsForSong(song.id);
    }

    // 2. Respaldo de archivo .lrc junto al archivo de audio local
    final localLrc = await _readSidecarLrc(song.localFilePath);
    if (localLrc != null && localLrc.trim().isNotEmpty) {
      final parsed = parseLrc(localLrc);
      final synced = parsed.isNotEmpty ? localLrc : null;
      final plain = parsed.isEmpty ? localLrc : null;
      await _db.saveLyrics(
        SongLyricsCompanion.insert(
          songId: song.id,
          syncedLyrics: Value(synced),
          plainLyrics: Value(plain),
          isInstrumental: const Value(false),
          offsetMs: const Value(0),
          source: const Value('local_lrc'),
          updatedAt: Value(DateTime.now()),
        ),
      );
      return LyricsData(
        songId: song.id,
        syncedLines: parsed,
        plainLyrics: plain,
        source: 'local_lrc',
      );
    }

    // Si el modo solo offline está activo, no consultamos LRCLIB
    if (isOfflineOnly) {
      return null;
    }

    // 3. Consulta exacta a LRCLIB
    final cleanTitle = AppDatabase.normalizeMusicText(song.title, isTitle: true);
    final primaryArtist = song.artist.split(',').first.trim();
    final albumValid = song.album.trim().isNotEmpty &&
        song.album != 'Desconocido' &&
        song.album != 'Spotify Import';

    JsonMap? record = await _fetchLrcLibExact(
      trackName: song.title.trim(),
      artistName: primaryArtist,
      albumName: albumValid ? song.album.trim() : null,
      durationSeconds: song.durationSeconds > 0 ? song.durationSeconds : null,
    );

    // 4. Búsqueda flexible en LRCLIB si la consulta exacta no dio resultado o no traía sincronización
    if (record == null || _isRecordEmpty(record) || !_hasSyncedInRecord(record)) {
      final searched = await _searchLrcLib(
        trackName: cleanTitle.isNotEmpty ? cleanTitle : song.title.trim(),
        artistName: primaryArtist,
        targetDuration: song.durationSeconds,
      );
      if (searched != null &&
          (_hasSyncedInRecord(searched) || record == null || _isRecordEmpty(record))) {
        record = searched;
      }
    }

    if (record == null || _isRecordEmpty(record)) {
      return null;
    }

    final syncedStr = _cleanString(record['syncedLyrics']);
    final plainStr = _cleanString(record['plainLyrics']);
    final instrumental = record['instrumental'] == true;

    await _db.saveLyrics(
      SongLyricsCompanion.insert(
        songId: song.id,
        syncedLyrics: Value(syncedStr),
        plainLyrics: Value(plainStr),
        isInstrumental: Value(instrumental),
        offsetMs: const Value(0),
        source: const Value('lrclib'),
        updatedAt: Value(DateTime.now()),
      ),
    );

    return LyricsData(
      songId: song.id,
      syncedLines: syncedStr != null ? parseLrc(syncedStr) : const [],
      plainLyrics: plainStr,
      isInstrumental: instrumental,
      offsetMs: 0,
      source: 'lrclib',
    );
  }

  Future<void> saveOffset(String songId, int offsetMs) {
    return _db.updateLyricsOffset(songId, offsetMs);
  }

  LyricsData _fromDbRow(SongLyric row) {
    final synced = row.syncedLyrics != null ? parseLrc(row.syncedLyrics!) : const <LyricLine>[];
    return LyricsData(
      songId: row.songId,
      syncedLines: synced,
      plainLyrics: row.plainLyrics,
      isInstrumental: row.isInstrumental,
      offsetMs: row.offsetMs,
      source: row.source,
    );
  }

  Future<String?> _readSidecarLrc(String? audioPath) async {
    if (audioPath == null || audioPath.isEmpty) return null;
    try {
      final lrcPath = p.setExtension(audioPath, '.lrc');
      final file = File(lrcPath);
      if (await file.exists()) {
        return await file.readAsString();
      }
    } catch (_) {}
    return null;
  }

  Future<JsonMap?> _fetchLrcLibExact({
    required String trackName,
    required String artistName,
    String? albumName,
    int? durationSeconds,
  }) async {
    try {
      final params = <String, String>{
        'track_name': trackName,
        'artist_name': artistName,
      };
      if (albumName != null && albumName.isNotEmpty) {
        params['album_name'] = albumName;
      }
      if (durationSeconds != null && durationSeconds > 0) {
        params['duration'] = durationSeconds.toString();
      }

      final uri = Uri.https('lrclib.net', '/api/get', params);
      final resp = await http.get(uri, headers: _headers).timeout(_timeout);
      if (resp.statusCode != 200) return null;

      final decoded = jsonDecode(resp.body);
      return decoded is JsonMap ? decoded : null;
    } catch (_) {
      return null;
    }
  }

  Future<JsonMap?> _searchLrcLib({
    required String trackName,
    required String artistName,
    required int targetDuration,
  }) async {
    try {
      final params = <String, String>{
        'track_name': trackName,
        if (artistName.isNotEmpty &&
            artistName.toLowerCase() != 'desconocido' &&
            artistName.toLowerCase() != 'artista desconocido')
          'artist_name': artistName,
      };
      final uri = Uri.https('lrclib.net', '/api/search', params);
      final resp = await http.get(uri, headers: _headers).timeout(_timeout);
      if (resp.statusCode != 200) return null;

      final decoded = jsonDecode(resp.body);
      if (decoded is! List || decoded.isEmpty) return null;

      final candidates = decoded.whereType<JsonMap>().where((r) => !_isRecordEmpty(r)).toList();
      if (candidates.isEmpty) return null;

      candidates.sort((a, b) {
        final aSynced = _hasSyncedInRecord(a) ? 0 : 1;
        final bSynced = _hasSyncedInRecord(b) ? 0 : 1;
        if (aSynced != bSynced) return aSynced.compareTo(bSynced);

        if (targetDuration > 0) {
          final aDur = (a['duration'] as num?)?.round() ?? 0;
          final bDur = (b['duration'] as num?)?.round() ?? 0;
          final aDiff = (aDur - targetDuration).abs();
          final bDiff = (bDur - targetDuration).abs();
          return aDiff.compareTo(bDiff);
        }
        return 0;
      });

      return candidates.first;
    } catch (_) {
      return null;
    }
  }

  String? _cleanString(dynamic value) {
    if (value == null) return null;
    final s = value.toString().trim();
    return s.isEmpty ? null : s;
  }

  bool _hasSyncedInRecord(JsonMap record) => _cleanString(record['syncedLyrics']) != null;

  bool _isRecordEmpty(JsonMap record) {
    return _cleanString(record['syncedLyrics']) == null &&
        _cleanString(record['plainLyrics']) == null &&
        record['instrumental'] != true;
  }

  static List<LyricLine> parseLrc(String rawLrc) {
    final result = <LyricLine>[];
    final lines = const LineSplitter().convert(rawLrc);

    for (final rawLine in lines) {
      final matches = _lrcTimestampRegex.allMatches(rawLine).toList();
      if (matches.isEmpty) continue;

      final text = rawLine.replaceAll(_lrcTimestampRegex, '').trim();
      for (final m in matches) {
        final min = int.tryParse(m.group(1) ?? '0') ?? 0;
        final sec = int.tryParse(m.group(2) ?? '0') ?? 0;
        final fracStr = m.group(3) ?? '0';
        int ms = 0;
        if (fracStr.length == 1) {
          ms = (int.tryParse(fracStr) ?? 0) * 100;
        } else if (fracStr.length == 2) {
          ms = (int.tryParse(fracStr) ?? 0) * 10;
        } else {
          ms = int.tryParse(fracStr.substring(0, 3)) ?? 0;
        }

        result.add(
          LyricLine(
            timestamp: Duration(minutes: min, seconds: sec, milliseconds: ms),
            text: text.isEmpty ? '♪' : text,
          ),
        );
      }
    }

    result.sort((a, b) => a.timestamp.compareTo(b.timestamp));
    return result;
  }
}