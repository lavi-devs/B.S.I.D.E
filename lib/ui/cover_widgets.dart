import 'dart:io';
import 'package:flutter/material.dart';
import '../data/database.dart';

class SongCoverWidget extends StatelessWidget {
  final Song? song;
  final String? coverUrl;
  final String? localCoverPath;
  final double size;
  final double borderRadius;
  final IconData fallbackIcon;

  const SongCoverWidget({
    super.key,
    this.song,
    this.coverUrl,
    this.localCoverPath,
    required this.size,
    this.borderRadius = 6,
    this.fallbackIcon = Icons.music_note,
  });

  @override
  Widget build(BuildContext context) {
    final localPath = localCoverPath ?? song?.localCoverPath;
    final url = coverUrl ?? song?.coverUrl;

    Widget content;
    if (localPath != null && localPath.isNotEmpty && File(localPath).existsSync()) {
      content = Image.file(
        File(localPath),
        width: size,
        height: size,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => _placeholder(),
      );
    } else if (url != null && url.isNotEmpty) {
      content = Image.network(
        url,
        width: size,
        height: size,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => _placeholder(),
        loadingBuilder: (context, child, progress) {
          if (progress == null) return child;
          return _placeholder();
        },
      );
    } else {
      content = _placeholder();
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(borderRadius),
      child: SizedBox(width: size, height: size, child: content),
    );
  }

  Widget _placeholder() {
    return Container(
      width: size,
      height: size,
      color: const Color(0xFF282828),
      alignment: Alignment.center,
      child: Icon(
        fallbackIcon,
        color: const Color(0xFF1DB954),
        size: (size * 0.44).clamp(16.0, 56.0),
      ),
    );
  }
}

class ArtistAvatarWidget extends StatelessWidget {
  final String? imageUrl;
  final String? fallbackCoverUrl;
  final double size;

  const ArtistAvatarWidget({
    super.key,
    this.imageUrl,
    this.fallbackCoverUrl,
    required this.size,
  });

  @override
  Widget build(BuildContext context) {
    final effectiveUrl = (imageUrl != null && imageUrl!.isNotEmpty)
        ? imageUrl
        : (fallbackCoverUrl != null && fallbackCoverUrl!.isNotEmpty ? fallbackCoverUrl : null);

    return ClipOval(
      child: SizedBox(
        width: size,
        height: size,
        child: effectiveUrl != null
            ? Image.network(
                effectiveUrl,
                width: size,
                height: size,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => _placeholder(),
              )
            : _placeholder(),
      ),
    );
  }

  Widget _placeholder() {
    return Container(
      width: size,
      height: size,
      color: const Color(0xFF282828),
      alignment: Alignment.center,
      child: Icon(
        Icons.person,
        color: Colors.grey[400],
        size: (size * 0.5).clamp(18.0, 60.0),
      ),
    );
  }
}

/// Portada de playlist: usa portada personalizada si existe o mosaico 2x2 de las primeras 4 canciones
class PlaylistCoverWidget extends StatelessWidget {
  final String? customCoverPath;
  final List<Song> songs;
  final double size;
  final double borderRadius;

  const PlaylistCoverWidget({
    super.key,
    this.customCoverPath,
    required this.songs,
    required this.size,
    this.borderRadius = 8,
  });

  List<Song> _pickCollageSongs() {
    final withCovers = songs.where((s) {
      final hasUrl = s.coverUrl != null && s.coverUrl!.isNotEmpty;
      final hasLocal = s.localCoverPath != null && s.localCoverPath!.isNotEmpty;
      return hasUrl || hasLocal;
    }).toList();

    if (withCovers.isEmpty) return const [];

    // Prioriza portadas distintas para que el mosaico 2x2 luzca como Spotify
    final unique = <Song>[];
    final seen = <String>{};
    for (final s in withCovers) {
      final key = s.localCoverPath ?? s.coverUrl ?? s.id;
      if (seen.add(key)) {
        unique.add(s);
        if (unique.length == 4) return unique;
      }
    }

    if (unique.length >= 2) return unique;

    // Si varias canciones comparten portada, al menos devolvemos 1 para mostrarla limpia
    return [withCovers.first];
  }

  @override
  Widget build(BuildContext context) {
    Widget content;

    if (customCoverPath != null &&
        customCoverPath!.isNotEmpty &&
        File(customCoverPath!).existsSync()) {
      content = Image.file(
        File(customCoverPath!),
        width: size,
        height: size,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => _emptyPlaceholder(),
      );
    } else {
      final collageSongs = _pickCollageSongs();
      if (collageSongs.isEmpty) {
        content = _emptyPlaceholder();
      } else if (collageSongs.length == 1) {
        content = SongCoverWidget(
          song: collageSongs.first,
          size: size,
          borderRadius: 0,
        );
      } else {
        final half = size / 2;
        Widget cell(int index) {
          if (index < collageSongs.length) {
            return SongCoverWidget(
              song: collageSongs[index],
              size: half,
              borderRadius: 0,
            );
          }
          return Container(
            width: half,
            height: half,
            color: const Color(0xFF242424),
            alignment: Alignment.center,
            child: Icon(
              Icons.music_note,
              color: Colors.grey[700],
              size: (half * 0.42).clamp(10.0, 28.0),
            ),
          );
        }

        content = Column(
          children: [
            Row(children: [cell(0), cell(1)]),
            Row(children: [cell(2), cell(3)]),
          ],
        );
      }
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(borderRadius),
      child: SizedBox(width: size, height: size, child: content),
    );
  }

  Widget _emptyPlaceholder() {
    return Container(
      width: size,
      height: size,
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF2B2B2B), Color(0xFF1A1A1A)],
        ),
      ),
      alignment: Alignment.center,
      child: Icon(
        Icons.queue_music,
        color: const Color(0xFF1DB954),
        size: (size * 0.44).clamp(16.0, 56.0),
      ),
    );
  }
}