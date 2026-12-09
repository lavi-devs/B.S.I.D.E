import 'dart:io';
import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:path_provider/path_provider.dart';
import 'package:path/path.dart' as p;

part 'database.g.dart';

typedef PlaylistSongsMap = Map<String, List<Song>>;

class Songs extends Table {
  TextColumn get id => text()();
  TextColumn get title => text()();
  TextColumn get artist => text()();
  TextColumn get album => text().withDefault(const Constant('Desconocido'))();
  IntColumn get durationSeconds => integer().withDefault(const Constant(0))();
  TextColumn get coverUrl => text().nullable()();
  TextColumn get localCoverPath => text().nullable()();
  TextColumn get artistImageUrl => text().nullable()();
  TextColumn get localFilePath => text().nullable()();
  TextColumn get fileHash => text().nullable()();
  // Estados: 'LOCAL', 'CLOUD_ONLY', 'DOWNLOADING'
  TextColumn get status => text().withDefault(const Constant('LOCAL'))();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get lastPlayedAt => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('PlaylistFolder')
class PlaylistFolders extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {id};
}

class Playlists extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();
  TextColumn get sourceUrl => text().nullable()();
  TextColumn get customCoverPath => text().nullable()();
  TextColumn get folderId => text().nullable()();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {id};
}

class PlaylistSongs extends Table {
  TextColumn get playlistId => text().references(Playlists, #id, onDelete: KeyAction.cascade)();
  TextColumn get songId => text().references(Songs, #id, onDelete: KeyAction.cascade)();
  IntColumn get position => integer()();

  @override
  Set<Column> get primaryKey => {playlistId, songId};
}

@DataClassName('SongLyric')
class SongLyrics extends Table {
  TextColumn get songId => text().references(Songs, #id, onDelete: KeyAction.cascade)();
  TextColumn get syncedLyrics => text().nullable()();
  TextColumn get plainLyrics => text().nullable()();
  BoolColumn get isInstrumental => boolean().withDefault(const Constant(false))();
  IntColumn get offsetMs => integer().withDefault(const Constant(0))();
  TextColumn get source => text().withDefault(const Constant('lrclib'))();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {songId};
}

@DriftDatabase(tables: [Songs, PlaylistFolders, Playlists, PlaylistSongs, SongLyrics])
class AppDatabase extends _$AppDatabase {
  AppDatabase() : super(_openConnection());

  @override
  int get schemaVersion => 4;

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: (Migrator m) async {
          await m.createAll();
        },
        onUpgrade: (Migrator m, int from, int to) async {
          if (from < 2) {
            await m.addColumn(songs, songs.artistImageUrl);
            await m.addColumn(songs, songs.lastPlayedAt);
            await m.addColumn(playlists, playlists.customCoverPath);
          }
          if (from < 3) {
            await m.createTable(songLyrics);
          }
          if (from < 4) {
            await m.createTable(playlistFolders);
            await m.addColumn(playlists, playlists.folderId);
          }
        },
      );

  Stream<List<Song>> watchAllSongs() {
    return (select(songs)..orderBy([(t) => OrderingTerm.asc(t.title)])).watch();
  }

  Stream<List<Playlist>> watchAllPlaylists() {
    return (select(playlists)..orderBy([(t) => OrderingTerm.desc(t.updatedAt)])).watch();
  }

  Stream<List<PlaylistFolder>> watchAllFolders() {
    return (select(playlistFolders)..orderBy([(t) => OrderingTerm.asc(t.name)])).watch();
  }

  Stream<List<Song>> watchSongsInPlaylist(String playlistId) {
    final query = select(playlistSongs).join([
      innerJoin(songs, songs.id.equalsExp(playlistSongs.songId)),
    ])
      ..where(playlistSongs.playlistId.equals(playlistId))
      ..orderBy([OrderingTerm.asc(playlistSongs.position)]);

    return query.watch().map((rows) => rows.map((row) => row.readTable(songs)).toList());
  }

  /// Devuelve en tiempo real un mapa playlistId -> lista ordenada de canciones
  Stream<PlaylistSongsMap> watchPlaylistSongsMap() {
    final query = select(playlistSongs).join([
      innerJoin(songs, songs.id.equalsExp(playlistSongs.songId)),
    ])
      ..orderBy([OrderingTerm.asc(playlistSongs.position)]);

    return query.watch().map((rows) {
      final map = <String, List<Song>>{};
      for (final row in rows) {
        final rel = row.readTable(playlistSongs);
        final song = row.readTable(songs);
        map.putIfAbsent(rel.playlistId, () => []).add(song);
      }
      return map;
    });
  }

  Future<void> createOrUpdateFolder(PlaylistFoldersCompanion folder) {
    return into(playlistFolders).insertOnConflictUpdate(folder);
  }

  Future<void> renameFolder(String folderId, String newName) async {
    await (update(playlistFolders)..where((t) => t.id.equals(folderId))).write(
      PlaylistFoldersCompanion(
        name: Value(newName),
        updatedAt: Value(DateTime.now()),
      ),
    );
  }

  /// Elimina la carpeta y devuelve sus playlists a la raíz sin borrarlas
  Future<void> deleteFolder(String folderId) async {
    await (update(playlists)..where((t) => t.folderId.equals(folderId))).write(
      const PlaylistsCompanion(folderId: Value(null)),
    );
    await (delete(playlistFolders)..where((t) => t.id.equals(folderId))).go();
  }

  Future<void> movePlaylistToFolder(String playlistId, String? folderId) async {
    await (update(playlists)..where((t) => t.id.equals(playlistId))).write(
      PlaylistsCompanion(
        folderId: Value(folderId),
        updatedAt: Value(DateTime.now()),
      ),
    );
  }

  Future<SongLyric?> getLyricsForSong(String songId) async {
    final rows = await (select(songLyrics)
          ..where((t) => t.songId.equals(songId))
          ..limit(1))
        .get();
    return rows.isEmpty ? null : rows.first;
  }

  Future<void> saveLyrics(SongLyricsCompanion entry) {
    return into(songLyrics).insertOnConflictUpdate(entry);
  }

  Future<void> updateLyricsOffset(String songId, int offsetMs) async {
    await (update(songLyrics)..where((t) => t.songId.equals(songId))).write(
      SongLyricsCompanion(
        offsetMs: Value(offsetMs),
        updatedAt: Value(DateTime.now()),
      ),
    );
  }

  Future<void> deleteLyricsForSong(String songId) {
    return (delete(songLyrics)..where((t) => t.songId.equals(songId))).go();
  }

  Future<void> upsertSong(SongsCompanion song) {
    return into(songs).insertOnConflictUpdate(song);
  }

  Future<Song?> findByPathOrHash(String path, String hash) async {
    final rows = await (select(songs)
          ..where((t) => t.localFilePath.equals(path) | t.fileHash.equals(hash))
          ..limit(1))
        .get();
    return rows.isEmpty ? null : rows.first;
  }

  Future<Song?> getSongById(String id) async {
    final rows = await (select(songs)
          ..where((t) => t.id.equals(id))
          ..limit(1))
        .get();
    return rows.isEmpty ? null : rows.first;
  }

  Future<List<Song>> getSongsNeedingMetadata() async {
    final all = await select(songs).get();
    return all.where((s) {
      final badAlbum = s.album.trim().isEmpty ||
          s.album == 'Spotify Import' ||
          s.album == 'Desconocido';
      final missingCover = (s.coverUrl == null || s.coverUrl!.isEmpty) &&
          (s.localCoverPath == null || s.localCoverPath!.isEmpty);
      final missingArtistImg = s.artistImageUrl == null || s.artistImageUrl!.isEmpty;
      return badAlbum || missingCover || missingArtistImg;
    }).toList();
  }

  Future<void> updateSongMetadata({
    required String songId,
    String? album,
    String? coverUrl,
    String? artistImageUrl,
  }) async {
    await (update(songs)..where((t) => t.id.equals(songId))).write(
      SongsCompanion(
        album: album != null ? Value(album) : const Value.absent(),
        coverUrl: coverUrl != null ? Value(coverUrl) : const Value.absent(),
        artistImageUrl: artistImageUrl != null ? Value(artistImageUrl) : const Value.absent(),
      ),
    );
  }

  Future<void> markSongPlayed(String songId) async {
    await (update(songs)..where((t) => t.id.equals(songId))).write(
      SongsCompanion(
        lastPlayedAt: Value(DateTime.now()),
      ),
    );
  }

  Future<void> updatePlaylistDetails({
    required String playlistId,
    String? name,
    String? customCoverPath,
    bool clearCustomCover = false,
  }) async {
    await (update(playlists)..where((t) => t.id.equals(playlistId))).write(
      PlaylistsCompanion(
        name: name != null ? Value(name) : const Value.absent(),
        customCoverPath: clearCustomCover
            ? const Value(null)
            : (customCoverPath != null ? Value(customCoverPath) : const Value.absent()),
        updatedAt: Value(DateTime.now()),
      ),
    );
  }

  static String normalizeMusicText(String input, {bool isTitle = true}) {
    var text = input.toLowerCase().trim();

    const withDia = 'áàäâãéèëêíìïîóòöôõúùüûñç';
    const withoutDia = 'aaaaaeeeeiiiiooooouuuunc';
    for (int i = 0; i < withDia.length; i++) {
      text = text.replaceAll(withDia[i], withoutDia[i]);
    }

    if (isTitle) {
      text = text.replaceAll(
        RegExp(
          r'[\(\[][^\)\]]*(remaster|version|deluxe|edicion|edition|live|directo|mix|edit|mono|stereo|official|oficial|audio|video|lyric|feat|ft\.|19\d\d|20\d\d)[^\)\]]*[\)\]]',
        ),
        ' ',
      );
      text = text.replaceAll(
        RegExp(
          r'\s+[-–—/]\s+.*(remaster|version|deluxe|edicion|edition|live|directo|mix|edit|mono|stereo|19\d\d|20\d\d).*$',
        ),
        ' ',
      );
      text = text.replaceAll(RegExp(r'\b(feat|ft)\.? .*$'), ' ');
    }

    text = text.replaceAll(RegExp(r'[^a-z0-9\s]'), ' ');
    return text.replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  static final RegExp _variantSpeedSlow8dRegex = RegExp(
    r'\b(sped\s*up|speed\s*up|nightcore|slowed|reverb|8d|8d\s*audio|bass\s*boost(ed)?|anti[\s-]*nightcore)\b',
  );
  static final RegExp _variantInstrumentalRegex = RegExp(
    r'\b(instrumental|karaoke|acapella|a\s*cappella|backing\s*track|off\s*vocal|minus\s*one|sin\s*voz|pista\s*instrumental)\b',
  );
  static final RegExp _variantExtendedRegex = RegExp(
    r"""\b(extended|extended\s*mix|extended\s*version|full\s*length|long\s*version|club\s*version|version\s*extendida|maxi\s*single)\b|12["”']?\s*mix\b""",
  );
  static final RegExp _variantRemixRegex = RegExp(
    r'\b(remix|rmx|club\s*mix|dance\s*mix|dub\s*mix|rework|mashup|bootleg|flip|vip\s*mix)\b',
  );
  static final RegExp _variantLiveStrongRegex = RegExp(
    r'\b(en\s*vivo|en\s*directo|unplugged|acoustic|acustico|live\s+at|live\s+from|live\s+in|live\s+on|live\s+session|live\s+version|live\s+recording|tiny\s*desk)\b',
  );
  static final RegExp _variantLiveTagRegex = RegExp(
    r'(?:[\(\[]\s*(?:live|directo|concert|concierto)\b|\s+[-–—/]\s*(?:live|directo|concert|concierto)\b)',
  );

  static String _stripAccentsLower(String input) {
    var text = input.toLowerCase().trim();
    const withDia = 'áàäâãéèëêíìïîóòöôõúùüûñç';
    const withoutDia = 'aaaaaeeeeiiiiooooouuuunc';
    for (int i = 0; i < withDia.length; i++) {
      text = text.replaceAll(withDia[i], withoutDia[i]);
    }
    return text;
  }

  static String detectVariantKey(String title, [String? album]) {
    final normTitle = _stripAccentsLower(title);
    final normAlbum = _stripAccentsLower(album ?? '');
    final combined = '$normTitle $normAlbum';

    if (_variantSpeedSlow8dRegex.hasMatch(combined)) return 'speed_slow_8d';
    if (_variantInstrumentalRegex.hasMatch(combined)) return 'instrumental';
    if (_variantExtendedRegex.hasMatch(combined)) return 'extended';
    if (_variantRemixRegex.hasMatch(combined)) return 'remix';
    if (_variantLiveStrongRegex.hasMatch(combined) ||
        _variantLiveTagRegex.hasMatch(normTitle) ||
        _variantLiveTagRegex.hasMatch(normAlbum)) {
      return 'live';
    }
    return 'original';
  }

  static bool isKnownAlbum(String? album) {
    if (album == null) return false;
    final lower = album.trim().toLowerCase();
    return lower.isNotEmpty && lower != 'desconocido' && lower != 'spotify import';
  }

  static bool tracksMatch({
    required String titleA,
    required String artistA,
    String? albumA,
    int durationA = 0,
    required String titleB,
    required String artistB,
    String? albumB,
    int durationB = 0,
    bool requireAlbumMatchIfKnown = false,
    int maxDurationDiffSeconds = 12,
  }) {
    final normTitleA = normalizeMusicText(titleA, isTitle: true);
    final normTitleB = normalizeMusicText(titleB, isTitle: true);
    if (normTitleA.isEmpty || normTitleB.isEmpty) return false;

    final normArtistA = normalizeMusicText(artistA, isTitle: false);
    final normArtistB = normalizeMusicText(artistB, isTitle: false);

    final sameTitle = normTitleA == normTitleB;
    final artistMatches = normArtistA == normArtistB ||
        normArtistA.contains(normArtistB) ||
        normArtistB.contains(normArtistA) ||
        normArtistA == 'artista desconocido' ||
        normArtistB == 'artista desconocido';

    final combinedInTitle = normArtistA.isNotEmpty &&
        (normTitleB == '$normArtistA $normTitleA' || normTitleB == '$normTitleA $normArtistA');

    if (!((sameTitle && artistMatches) || combinedInTitle)) {
      return false;
    }

    // 1. Si ambas pistas tienen duración conocida, deben coincidir dentro de la tolerancia
    if (durationA > 0 && durationB > 0) {
      if ((durationA - durationB).abs() > maxDurationDiffSeconds) {
        return false;
      }
    }

    // 2. No mezclar versiones distintas (Live, Remix, Extended, Slowed, Instrumental)
    if (detectVariantKey(titleA, albumA) != detectVariantKey(titleB, albumB)) {
      return false;
    }

    // 3. Si ambos álbumes son reales, exigir que pertenezcan al mismo álbum
    if (requireAlbumMatchIfKnown && isKnownAlbum(albumA) && isKnownAlbum(albumB)) {
      final normAlbumA = normalizeMusicText(albumA!, isTitle: true);
      final normAlbumB = normalizeMusicText(albumB!, isTitle: true);
      if (normAlbumA.isNotEmpty && normAlbumB.isNotEmpty) {
        final sameAlbum = normAlbumA == normAlbumB ||
            normAlbumA.contains(normAlbumB) ||
            normAlbumB.contains(normAlbumA);
        if (!sameAlbum) return false;
      }
    }

    return true;
  }

  Future<Song?> findMatchingSong(
    String title,
    String artist, {
    int? durationSeconds,
    String? album,
    bool requireAlbumMatchIfKnown = false,
  }) async {
    final allSongs = await select(songs).get();
    if (allSongs.isEmpty) return null;

    allSongs.sort((a, b) {
      final aLocal = (a.status == 'LOCAL' && a.localFilePath != null) ? 0 : 1;
      final bLocal = (b.status == 'LOCAL' && b.localFilePath != null) ? 0 : 1;
      return aLocal.compareTo(bLocal);
    });

    for (final s in allSongs) {
      if (tracksMatch(
        titleA: title,
        artistA: artist,
        albumA: album,
        durationA: durationSeconds ?? 0,
        titleB: s.title,
        artistB: s.artist,
        albumB: s.album,
        durationB: s.durationSeconds,
        requireAlbumMatchIfKnown: requireAlbumMatchIfKnown,
      )) {
        return s;
      }
    }

    return null;
  }

  Future<int> relinkCloudSongsWithLocal() async {
    final allSongs = await select(songs).get();
    final localSongs =
        allSongs.where((s) => s.status == 'LOCAL' && s.localFilePath != null).toList();
    final cloudSongs =
        allSongs.where((s) => s.status != 'LOCAL' || s.localFilePath == null).toList();

    if (localSongs.isEmpty || cloudSongs.isEmpty) return 0;

    int linkedCount = 0;

    for (final cloud in cloudSongs) {
      Song? matchedLocal;
      for (final local in localSongs) {
        if (tracksMatch(
          titleA: cloud.title,
          artistA: cloud.artist,
          albumA: cloud.album,
          durationA: cloud.durationSeconds,
          titleB: local.title,
          artistB: local.artist,
          albumB: local.album,
          durationB: local.durationSeconds,
          maxDurationDiffSeconds: 15,
        )) {
          matchedLocal = local;
          break;
        }
      }

      if (matchedLocal != null) {
        final rels = await (select(playlistSongs)..where((t) => t.songId.equals(cloud.id))).get();
        for (final rel in rels) {
          final alreadyInPlaylist = await (select(playlistSongs)
                ..where((t) =>
                    t.playlistId.equals(rel.playlistId) & t.songId.equals(matchedLocal!.id))
                ..limit(1))
              .get();

          if (alreadyInPlaylist.isEmpty) {
            await into(playlistSongs).insert(
              PlaylistSongsCompanion.insert(
                playlistId: rel.playlistId,
                songId: matchedLocal.id,
                position: rel.position,
              ),
            );
          }
          await (delete(playlistSongs)
                ..where((t) => t.playlistId.equals(rel.playlistId) & t.songId.equals(cloud.id)))
              .go();
        }

        await (delete(songs)..where((t) => t.id.equals(cloud.id))).go();
        linkedCount++;
      }
    }

    return linkedCount;
  }

  Future<void> createOrUpdatePlaylist(PlaylistsCompanion playlist) {
    return into(playlists).insertOnConflictUpdate(playlist);
  }

  Future<void> deletePlaylist(String playlistId) {
    return (delete(playlists)..where((t) => t.id.equals(playlistId))).go();
  }

  Future<void> deleteSong(String songId) async {
    await (delete(songLyrics)..where((tbl) => tbl.songId.equals(songId))).go();
    await (delete(playlistSongs)..where((tbl) => tbl.songId.equals(songId))).go();
    await (delete(songs)..where((tbl) => tbl.id.equals(songId))).go();
  }

  Future<void> addSongToPlaylist(String playlistId, String songId) async {
    final existing = await (select(playlistSongs)
          ..where((t) => t.playlistId.equals(playlistId) & t.songId.equals(songId))
          ..limit(1))
        .get();
    if (existing.isNotEmpty) return;

    final currentList = await (select(playlistSongs)
          ..where((t) => t.playlistId.equals(playlistId)))
        .get();
    final nextPos = currentList.length;

    await into(playlistSongs).insert(
      PlaylistSongsCompanion.insert(
        playlistId: playlistId,
        songId: songId,
        position: nextPos,
      ),
    );
  }

  Future<int> addSongsToPlaylist(String playlistId, List<String> songIds) async {
    if (songIds.isEmpty) return 0;

    final currentList = await (select(playlistSongs)
          ..where((t) => t.playlistId.equals(playlistId)))
        .get();
    final existingIds = currentList.map((e) => e.songId).toSet();
    int nextPos = currentList.length;
    int addedCount = 0;

    for (final songId in songIds) {
      if (existingIds.add(songId)) {
        await into(playlistSongs).insert(
          PlaylistSongsCompanion.insert(
            playlistId: playlistId,
            songId: songId,
            position: nextPos++,
          ),
        );
        addedCount++;
      }
    }
    return addedCount;
  }

  Future<void> removeSongFromPlaylist(String playlistId, String songId) {
    return (delete(playlistSongs)
          ..where((t) => t.playlistId.equals(playlistId) & t.songId.equals(songId)))
        .go();
  }

  Future<void> updateSongDownloadStatus({
    required String songId,
    required String status,
    String? localFilePath,
    String? fileHash,
    int? durationSeconds,
  }) async {
    await (update(songs)..where((t) => t.id.equals(songId))).write(
      SongsCompanion(
        status: Value(status),
        localFilePath: localFilePath != null ? Value(localFilePath) : const Value.absent(),
        fileHash: fileHash != null ? Value(fileHash) : const Value.absent(),
        durationSeconds: durationSeconds != null ? Value(durationSeconds) : const Value.absent(),
        updatedAt: Value(DateTime.now()),
      ),
    );
  }
  Future<List<Song>> getAllSongsOnce() => select(songs).get();
  Future<List<Playlist>> getAllPlaylistsOnce() => select(playlists).get();
  Future<List<PlaylistFolder>> getAllFoldersOnce() => select(playlistFolders).get();
  Future<List<PlaylistSong>> getAllPlaylistSongsOnce() => select(playlistSongs).get();
  Future<List<SongLyric>> getAllLyricsOnce() => select(songLyrics).get();

  Future<Playlist?> getPlaylistById(String id) async {
    final rows = await (select(playlists)
          ..where((t) => t.id.equals(id))
          ..limit(1))
        .get();
    return rows.isEmpty ? null : rows.first;
  }

  Future<void> upsertPlaylistSongPosition({
    required String playlistId,
    required String songId,
    required int position,
  }) {
    return into(playlistSongs).insertOnConflictUpdate(
      PlaylistSongsCompanion.insert(
        playlistId: playlistId,
        songId: songId,
        position: position,
      ),
    );
  }
}

LazyDatabase _openConnection() {
  return LazyDatabase(() async {
    final dbFolder = await getApplicationSupportDirectory();
    final file = File(p.join(dbFolder.path, 'mi_musica_db.sqlite'));
    return NativeDatabase.createInBackground(file);
  });
}