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

  Future<Song?> findMatchingSong(String title, String artist) async {
    final allSongs = await select(songs).get();
    if (allSongs.isEmpty) return null;

    final normTitle = normalizeMusicText(title, isTitle: true);
    final normArtist = normalizeMusicText(artist, isTitle: false);

    allSongs.sort((a, b) {
      final aLocal = (a.status == 'LOCAL' && a.localFilePath != null) ? 0 : 1;
      final bLocal = (b.status == 'LOCAL' && b.localFilePath != null) ? 0 : 1;
      return aLocal.compareTo(bLocal);
    });

    for (final s in allSongs) {
      final sTitle = normalizeMusicText(s.title, isTitle: true);
      final sArtist = normalizeMusicText(s.artist, isTitle: false);

      if (sTitle == normTitle && sTitle.isNotEmpty) {
        final artistMatches = sArtist == normArtist ||
            sArtist.contains(normArtist) ||
            normArtist.contains(sArtist) ||
            sArtist == 'artista desconocido';
        if (artistMatches) return s;
      }

      if (normArtist.isNotEmpty &&
          normTitle.isNotEmpty &&
          (sTitle == '$normArtist $normTitle' || sTitle == '$normTitle $normArtist')) {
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
      final cTitle = normalizeMusicText(cloud.title, isTitle: true);
      final cArtist = normalizeMusicText(cloud.artist, isTitle: false);
      if (cTitle.isEmpty) continue;

      Song? matchedLocal;
      for (final local in localSongs) {
        final lTitle = normalizeMusicText(local.title, isTitle: true);
        final lArtist = normalizeMusicText(local.artist, isTitle: false);

        final sameTitle = lTitle == cTitle;
        final compatibleArtist = lArtist == cArtist ||
            lArtist.contains(cArtist) ||
            cArtist.contains(lArtist) ||
            lArtist == 'artista desconocido';
        final combinedInTitle = cArtist.isNotEmpty &&
            (lTitle == '$cArtist $cTitle' || lTitle == '$cTitle $cArtist');

        if ((sameTitle && compatibleArtist) || combinedInTitle) {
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
}

LazyDatabase _openConnection() {
  return LazyDatabase(() async {
    final dbFolder = await getApplicationSupportDirectory();
    final file = File(p.join(dbFolder.path, 'mi_musica_db.sqlite'));
    return NativeDatabase.createInBackground(file);
  });
}