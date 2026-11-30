import 'dart:io';
import 'package:audio_metadata_reader/audio_metadata_reader.dart';
import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';
import 'package:file_picker/file_picker.dart';
import 'package:path/path.dart' as p;
import 'package:permission_handler/permission_handler.dart';
import 'package:uuid/uuid.dart';
import '../data/database.dart';

class LocalScannerService {
  final AppDatabase _db;
  final _uuid = const Uuid();

  LocalScannerService(this._db);

  static const _supportedExtensions = {'.mp3', '.flac', '.m4a', '.wav', '.ogg', '.opus'};

  Future<int> pickAndScanFolder() async {
    // Si estamos en Android, solicitamos permisos de audio/almacenamiento en tiempo de ejecución
    if (Platform.isAndroid) {
      PermissionStatus status = await Permission.audio.status;
      if (!status.isGranted) {
        status = await Permission.audio.request();
      }
      if (!status.isGranted) {
        status = await Permission.storage.request();
      }
      if (!status.isGranted) {
        throw Exception('Se necesitan permisos de almacenamiento para leer la música del dispositivo.');
      }
    }

    final selectedDirectory = await FilePicker.getDirectoryPath(
      dialogTitle: 'Selecciona tu carpeta de música',
    );

    if (selectedDirectory == null) return 0;
    return await scanDirectory(Directory(selectedDirectory));
  }

  Future<int> scanDirectory(Directory dir) async {
    int importedCount = 0;
    final files = dir.listSync(recursive: true).whereType<File>();

    for (final file in files) {
      final ext = p.extension(file.path).toLowerCase();
      if (!_supportedExtensions.contains(ext)) continue;

      try {
        final bytes = await file.readAsBytes();
        final hash = sha256.convert(bytes).toString();

        final existing = await _db.findByPathOrHash(file.path, hash);
        if (existing != null) continue;

        AudioMetadata? meta;
        try {
          meta = readMetadata(file, getImage: false);
        } catch (_) {}

        final fallbackTitle = p.basenameWithoutExtension(file.path);
        final title = (meta?.title != null && meta!.title!.trim().isNotEmpty)
            ? meta.title!.trim()
            : fallbackTitle;
        final artist = (meta?.artist != null && meta!.artist!.trim().isNotEmpty)
            ? meta.artist!.trim()
            : 'Artista Desconocido';
        final album = (meta?.album != null && meta!.album!.trim().isNotEmpty)
            ? meta.album!.trim()
            : 'Álbum Desconocido';
        final duration = meta?.duration?.inSeconds ?? 0;

        await _db.upsertSong(
          SongsCompanion.insert(
            id: _uuid.v4(),
            title: title,
            artist: artist,
            album: Value(album),
            durationSeconds: Value(duration),
            localFilePath: Value(file.path),
            fileHash: Value(hash),
            status: const Value('LOCAL'),
            updatedAt: Value(DateTime.now()),
          ),
        );
        importedCount++;
      } catch (e) {
        continue;
      }
    }
    return importedCount;
  }
}