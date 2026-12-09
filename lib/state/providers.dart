import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart';
import '../data/database.dart';
import '../services/app_settings_service.dart';
import '../services/audio_player_service.dart';
import '../services/downloader_service.dart';
import '../services/local_scanner_service.dart';
import '../services/lyrics_service.dart';
import '../services/metadata_service.dart';
import '../services/online_search_service.dart';
import '../services/playlist_importer_service.dart';
import '../services/sleep_timer_service.dart';
import '../services/sync_service.dart';

final appSettingsProvider = Provider<AppSettingsService>((ref) {
  final service = AppSettingsService();
  ref.onDispose(() => service.dispose());
  return service;
});

final databaseProvider = Provider<AppDatabase>((ref) {
  final db = AppDatabase();
  ref.onDispose(() => db.close());
  return db;
});

final metadataServiceProvider = Provider<MetadataService>((ref) {
  final db = ref.watch(databaseProvider);
  final settings = ref.watch(appSettingsProvider);
  return MetadataService(db, settings);
});

final lyricsServiceProvider = Provider<LyricsService>((ref) {
  final db = ref.watch(databaseProvider);
  final settings = ref.watch(appSettingsProvider);
  return LyricsService(db, settings);
});

final onlineSearchServiceProvider = Provider<OnlineSearchService>((ref) {
  return OnlineSearchService();
});

final localScannerProvider = Provider<LocalScannerService>((ref) {
  final db = ref.watch(databaseProvider);
  return LocalScannerService(db);
});

final playlistImporterProvider = Provider<PlaylistImporterService>((ref) {
  final db = ref.watch(databaseProvider);
  final metadata = ref.watch(metadataServiceProvider);
  return PlaylistImporterService(db, metadata);
});

final downloaderProvider = Provider<DownloaderService>((ref) {
  final db = ref.watch(databaseProvider);
  final settings = ref.watch(appSettingsProvider);
  final lyrics = ref.watch(lyricsServiceProvider);
  final service = DownloaderService(db, settings, lyrics);
  ref.onDispose(() => service.dispose());
  return service;
});

final songsStreamProvider = StreamProvider<List<Song>>((ref) {
  final db = ref.watch(databaseProvider);
  return db.watchAllSongs();
});

final playlistsStreamProvider = StreamProvider<List<Playlist>>((ref) {
  final db = ref.watch(databaseProvider);
  return db.watchAllPlaylists();
});

final foldersStreamProvider = StreamProvider<List<PlaylistFolder>>((ref) {
  final db = ref.watch(databaseProvider);
  return db.watchAllFolders();
});

final playlistSongsStreamProvider = StreamProvider.family<List<Song>, String>((ref, playlistId) {
  final db = ref.watch(databaseProvider);
  return db.watchSongsInPlaylist(playlistId);
});

final playlistSongsMapStreamProvider = StreamProvider<PlaylistSongsMap>((ref) {
  final db = ref.watch(databaseProvider);
  return db.watchPlaylistSongsMap();
});

final audioPlayerProvider = Provider<AudioPlayerService>((ref) {
  final db = ref.watch(databaseProvider);
  final settings = ref.watch(appSettingsProvider);
  final lyrics = ref.watch(lyricsServiceProvider);
  final service = AudioPlayerService(db, settings, lyrics);
  ref.onDispose(() => service.dispose());
  return service;
});

final sleepTimerProvider = Provider<SleepTimerService>((ref) {
  final audioService = ref.watch(audioPlayerProvider);
  final service = SleepTimerService(audioService);
  ref.onDispose(() => service.dispose());
  return service;
});

final playerStateStreamProvider = StreamProvider<PlayerState>((ref) {
  final service = ref.watch(audioPlayerProvider);
  return service.playerStateStream;
});
final syncServiceProvider = Provider<SyncService>((ref) {
  final db = ref.watch(databaseProvider);
  final settings = ref.watch(appSettingsProvider);
  final service = SyncService(db, settings);
  ref.onDispose(() => service.dispose());
  return service;
});