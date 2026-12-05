import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../data/database.dart';
import '../services/app_localizations.dart';
import '../services/app_settings_service.dart';
import '../state/providers.dart';
import 'cover_widgets.dart';

enum HomeSectionType { playlists, albums, artists, recents }

class _AlbumSummary {
  final String name;
  final String artist;
  final String? coverUrl;
  final String? localCoverPath;
  final int songCount;

  _AlbumSummary({
    required this.name,
    required this.artist,
    this.coverUrl,
    this.localCoverPath,
    required this.songCount,
  });
}

class _ArtistSummary {
  final String name;
  final String? imageUrl;
  final String? fallbackCoverUrl;
  final int songCount;

  _ArtistSummary({
    required this.name,
    this.imageUrl,
    this.fallbackCoverUrl,
    required this.songCount,
  });
}

class HomeHubView extends ConsumerWidget {
  final List<Playlist> playlists;
  final PlaylistSongsMap playlistSongsMap;
  final List<Song> allSongs;
  final bool isMobile;
  final HomeSectionType? expandedSection;
  final ValueChanged<HomeSectionType?> onSectionChanged;
  final ValueChanged<Playlist> onOpenPlaylist;
  final ValueChanged<String> onOpenAlbum;
  final ValueChanged<String> onOpenArtist;
  final void Function(Song song, List<Song> queue) onPlayRecentSong;

  const HomeHubView({
    super.key,
    required this.playlists,
    required this.playlistSongsMap,
    required this.allSongs,
    required this.isMobile,
    required this.expandedSection,
    required this.onSectionChanged,
    required this.onOpenPlaylist,
    required this.onOpenAlbum,
    required this.onOpenArtist,
    required this.onPlayRecentSong,
  });

  List<_AlbumSummary> _buildAlbums() {
    final grouped = <String, List<Song>>{};
    for (final s in allSongs) {
      final albumName = s.album.trim();
      if (albumName.isEmpty || albumName == 'Desconocido' || albumName == 'Spotify Import') {
        continue;
      }
      grouped.putIfAbsent(albumName, () => []).add(s);
    }

    final result = grouped.entries.map((e) {
      final list = e.value;
      final withCover = list.firstWhere(
        (s) =>
            (s.coverUrl != null && s.coverUrl!.isNotEmpty) ||
            (s.localCoverPath != null && s.localCoverPath!.isNotEmpty),
        orElse: () => list.first,
      );
      return _AlbumSummary(
        name: e.key,
        artist: list.first.artist,
        coverUrl: withCover.coverUrl,
        localCoverPath: withCover.localCoverPath,
        songCount: list.length,
      );
    }).toList();

    result.sort((a, b) => b.songCount.compareTo(a.songCount));
    return result;
  }

  List<_ArtistSummary> _buildArtists() {
    final grouped = <String, List<Song>>{};
    for (final s in allSongs) {
      final artistName = s.artist.trim();
      if (artistName.isEmpty ||
          artistName.toLowerCase() == 'desconocido' ||
          artistName.toLowerCase() == 'artista desconocido') {
        continue;
      }
      grouped.putIfAbsent(artistName, () => []).add(s);
    }

    final result = grouped.entries.map((e) {
      final list = e.value;
      String? artistImg;
      String? fallbackCover;
      for (final s in list) {
        if (artistImg == null && s.artistImageUrl != null && s.artistImageUrl!.isNotEmpty) {
          artistImg = s.artistImageUrl;
        }
        if (fallbackCover == null && s.coverUrl != null && s.coverUrl!.isNotEmpty) {
          fallbackCover = s.coverUrl;
        }
        if (artistImg != null && fallbackCover != null) break;
      }
      return _ArtistSummary(
        name: e.key,
        imageUrl: artistImg,
        fallbackCoverUrl: fallbackCover,
        songCount: list.length,
      );
    }).toList();

    result.sort((a, b) => b.songCount.compareTo(a.songCount));
    return result;
  }

  List<Song> _buildRecents({required bool showAll}) {
    final played = allSongs.where((s) => s.lastPlayedAt != null).toList()
      ..sort((a, b) => b.lastPlayedAt!.compareTo(a.lastPlayedAt!));

    final result = <Song>[...(showAll ? played : played.take(20))];
    final targetMin = showAll ? 40 : 12;

    if (result.length < targetMin) {
      final seen = result.map((s) => s.id).toSet();
      final fallback = allSongs
          .where((s) => s.localFilePath != null && s.status == 'LOCAL' && !seen.contains(s.id))
          .toList()
        ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
      result.addAll(fallback.take(targetMin - result.length));
    }
    return result;
  }

  Widget _buildExpandedGrid({
    required HomeSectionType section,
    required List<_AlbumSummary> albums,
    required List<_ArtistSummary> artists,
    required List<Song> recents,
    required AppLanguage lang,
  }) {
    final String title;
    final int itemCount;
    final String emptyMessage;

    switch (section) {
      case HomeSectionType.playlists:
        title = AppStrings.t(lang, 'your_playlists');
        itemCount = playlists.length;
        emptyMessage = AppStrings.t(lang, 'empty_playlists_grid');
        break;
      case HomeSectionType.albums:
        title = AppStrings.t(lang, 'your_albums');
        itemCount = albums.length;
        emptyMessage = AppStrings.t(lang, 'empty_albums_grid');
        break;
      case HomeSectionType.artists:
        title = AppStrings.t(lang, 'your_artists');
        itemCount = artists.length;
        emptyMessage = AppStrings.t(lang, 'empty_artists_grid');
        break;
      case HomeSectionType.recents:
        title = AppStrings.t(lang, 'recents');
        itemCount = recents.length;
        emptyMessage = AppStrings.t(lang, 'empty_recents_grid');
        break;
    }

    return Container(
      color: const Color(0xFF121212),
      padding: EdgeInsets.fromLTRB(
        isMobile ? 14 : 24,
        isMobile ? 12 : 20,
        isMobile ? 14 : 24,
        16,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              IconButton(
                tooltip: AppStrings.t(lang, 'back_to_home'),
                icon: const Icon(Icons.arrow_back, color: Colors.white),
                onPressed: () => onSectionChanged(null),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: isMobile ? 20 : 26,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              Text(
                '$itemCount',
                style: const TextStyle(color: Colors.grey, fontSize: 13),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Expanded(
            child: itemCount == 0
                ? Center(
                    child: Text(
                      emptyMessage,
                      style: const TextStyle(color: Colors.grey, fontSize: 14),
                    ),
                  )
                : GridView.builder(
                    padding: const EdgeInsets.only(bottom: 20),
                    physics: const BouncingScrollPhysics(
                      parent: AlwaysScrollableScrollPhysics(),
                    ),
                    gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                      maxCrossAxisExtent: isMobile ? 168 : 184,
                      mainAxisSpacing: 14,
                      crossAxisSpacing: 14,
                      childAspectRatio: 0.76,
                    ),
                    itemCount: itemCount,
                    itemBuilder: (context, idx) {
                      return LayoutBuilder(
                        builder: (context, cardConstraints) {
                          final coverSize = (cardConstraints.maxWidth - 20).clamp(80.0, 220.0);

                          switch (section) {
                            case HomeSectionType.playlists:
                              final pl = playlists[idx];
                              final plSongs = playlistSongsMap[pl.id] ?? const [];
                              return _MediaCard(
                                width: cardConstraints.maxWidth,
                                onTap: () => onOpenPlaylist(pl),
                                cover: PlaylistCoverWidget(
                                  customCoverPath: pl.customCoverPath,
                                  songs: plSongs,
                                  size: coverSize,
                                  borderRadius: 8,
                                ),
                                title: pl.name,
                                subtitle: AppStrings.songCount(lang, plSongs.length),
                              );

                            case HomeSectionType.albums:
                              final album = albums[idx];
                              return _MediaCard(
                                width: cardConstraints.maxWidth,
                                onTap: () => onOpenAlbum(album.name),
                                cover: SongCoverWidget(
                                  coverUrl: album.coverUrl,
                                  localCoverPath: album.localCoverPath,
                                  size: coverSize,
                                  borderRadius: 8,
                                  fallbackIcon: Icons.album,
                                ),
                                title: album.name,
                                subtitle: album.artist,
                              );

                            case HomeSectionType.artists:
                              final artist = artists[idx];
                              return _MediaCard(
                                width: cardConstraints.maxWidth,
                                centeredText: true,
                                onTap: () => onOpenArtist(artist.name),
                                cover: ArtistAvatarWidget(
                                  imageUrl: artist.imageUrl,
                                  fallbackCoverUrl: artist.fallbackCoverUrl,
                                  size: coverSize,
                                ),
                                title: artist.name,
                                subtitle: AppStrings.t(lang, 'artist'),
                              );

                            case HomeSectionType.recents:
                              final song = recents[idx];
                              return _MediaCard(
                                width: cardConstraints.maxWidth,
                                onTap: () => onPlayRecentSong(song, recents),
                                cover: SongCoverWidget(
                                  song: song,
                                  size: coverSize,
                                  borderRadius: 8,
                                ),
                                title: song.title,
                                subtitle: song.artist,
                              );
                          }
                        },
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(appSettingsProvider);
    final albums = _buildAlbums();
    final artists = _buildArtists();
    final recents = _buildRecents(showAll: expandedSection == HomeSectionType.recents);

    return ListenableBuilder(
      listenable: settings,
      builder: (context, _) {
        final lang = settings.language;

        if (expandedSection != null) {
          return _buildExpandedGrid(
            section: expandedSection!,
            albums: albums,
            artists: artists,
            recents: recents,
            lang: lang,
          );
        }

        final cardWidth = isMobile ? 132.0 : 154.0;
        final showAllLabel = AppStrings.t(lang, 'show_all');

        return Container(
          color: const Color(0xFF121212),
          child: ListView(
            padding: EdgeInsets.fromLTRB(
              isMobile ? 14 : 24,
              isMobile ? 12 : 20,
              isMobile ? 14 : 24,
              28,
            ),
            physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
            children: [
              if (!isMobile)
                Padding(
                  padding: const EdgeInsets.only(bottom: 18),
                  child: Text(
                    AppStrings.t(lang, 'home'),
                    style: const TextStyle(fontSize: 28, fontWeight: FontWeight.bold),
                  ),
                ),

              // 1. Tus playlists
              _HorizontalMediaSection(
                title: AppStrings.t(lang, 'your_playlists'),
                emptyMessage: AppStrings.t(lang, 'empty_playlists_home'),
                showAllLabel: showAllLabel,
                itemCount: playlists.length,
                sectionHeight: cardWidth + 58,
                onShowAll: playlists.isEmpty
                    ? null
                    : () => onSectionChanged(HomeSectionType.playlists),
                itemBuilder: (context, idx) {
                  final pl = playlists[idx];
                  final plSongs = playlistSongsMap[pl.id] ?? const [];
                  return _MediaCard(
                    width: cardWidth,
                    onTap: () => onOpenPlaylist(pl),
                    cover: PlaylistCoverWidget(
                      customCoverPath: pl.customCoverPath,
                      songs: plSongs,
                      size: cardWidth - 20,
                      borderRadius: 8,
                    ),
                    title: pl.name,
                    subtitle: AppStrings.songCount(lang, plSongs.length),
                  );
                },
              ),

              const SizedBox(height: 24),

              // 2. Tus álbumes
              _HorizontalMediaSection(
                title: AppStrings.t(lang, 'your_albums'),
                emptyMessage: AppStrings.t(lang, 'empty_albums_home'),
                showAllLabel: showAllLabel,
                itemCount: albums.length,
                sectionHeight: cardWidth + 58,
                onShowAll:
                    albums.isEmpty ? null : () => onSectionChanged(HomeSectionType.albums),
                itemBuilder: (context, idx) {
                  final album = albums[idx];
                  return _MediaCard(
                    width: cardWidth,
                    onTap: () => onOpenAlbum(album.name),
                    cover: SongCoverWidget(
                      coverUrl: album.coverUrl,
                      localCoverPath: album.localCoverPath,
                      size: cardWidth - 20,
                      borderRadius: 8,
                      fallbackIcon: Icons.album,
                    ),
                    title: album.name,
                    subtitle: album.artist,
                  );
                },
              ),

              const SizedBox(height: 24),

              // 3. Tus artistas
              _HorizontalMediaSection(
                title: AppStrings.t(lang, 'your_artists'),
                emptyMessage: AppStrings.t(lang, 'empty_artists_home'),
                showAllLabel: showAllLabel,
                itemCount: artists.length,
                sectionHeight: cardWidth + 58,
                onShowAll:
                    artists.isEmpty ? null : () => onSectionChanged(HomeSectionType.artists),
                itemBuilder: (context, idx) {
                  final artist = artists[idx];
                  return _MediaCard(
                    width: cardWidth,
                    centeredText: true,
                    onTap: () => onOpenArtist(artist.name),
                    cover: ArtistAvatarWidget(
                      imageUrl: artist.imageUrl,
                      fallbackCoverUrl: artist.fallbackCoverUrl,
                      size: cardWidth - 20,
                    ),
                    title: artist.name,
                    subtitle: AppStrings.t(lang, 'artist'),
                  );
                },
              ),

              const SizedBox(height: 24),

              // 4. Recientes
              _HorizontalMediaSection(
                title: AppStrings.t(lang, 'recents'),
                emptyMessage: AppStrings.t(lang, 'empty_recents_home'),
                showAllLabel: showAllLabel,
                itemCount: recents.length,
                sectionHeight: cardWidth + 58,
                onShowAll:
                    recents.isEmpty ? null : () => onSectionChanged(HomeSectionType.recents),
                itemBuilder: (context, idx) {
                  final song = recents[idx];
                  return _MediaCard(
                    width: cardWidth,
                    onTap: () => onPlayRecentSong(song, recents),
                    cover: SongCoverWidget(
                      song: song,
                      size: cardWidth - 20,
                      borderRadius: 8,
                    ),
                    title: song.title,
                    subtitle: song.artist,
                  );
                },
              ),
            ],
          ),
        );
      },
    );
  }
}

class _HorizontalMediaSection extends StatelessWidget {
  final String title;
  final String emptyMessage;
  final String showAllLabel;
  final int itemCount;
  final double sectionHeight;
  final VoidCallback? onShowAll;
  final IndexedWidgetBuilder itemBuilder;

  const _HorizontalMediaSection({
    required this.title,
    required this.emptyMessage,
    required this.showAllLabel,
    required this.itemCount,
    required this.sectionHeight,
    required this.onShowAll,
    required this.itemBuilder,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                title,
                style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
              ),
            ),
            if (onShowAll != null)
              TextButton(
                style: TextButton.styleFrom(
                  foregroundColor: Colors.grey[300],
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                onPressed: onShowAll,
                child: Text(
                  showAllLabel,
                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold),
                ),
              ),
          ],
        ),
        const SizedBox(height: 10),
        if (itemCount == 0)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 14),
            decoration: BoxDecoration(
              color: const Color(0xFF1A1A1A),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              emptyMessage,
              style: const TextStyle(color: Colors.grey, fontSize: 13),
            ),
          )
        else
          SizedBox(
            height: sectionHeight,
            child: ScrollConfiguration(
              behavior: ScrollConfiguration.of(context).copyWith(
                scrollbars: false,
                dragDevices: {
                  PointerDeviceKind.touch,
                  PointerDeviceKind.mouse,
                  PointerDeviceKind.trackpad,
                },
              ),
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
                itemCount: itemCount,
                separatorBuilder: (_, _) => const SizedBox(width: 12),
                itemBuilder: itemBuilder,
              ),
            ),
          ),
      ],
    );
  }
}

class _MediaCard extends StatefulWidget {
  final double width;
  final Widget cover;
  final String title;
  final String subtitle;
  final bool centeredText;
  final VoidCallback onTap;

  const _MediaCard({
    required this.width,
    required this.cover,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.centeredText = false,
  });

  @override
  State<_MediaCard> createState() => _MediaCardState();
}

class _MediaCardState extends State<_MediaCard> {
  bool _isHovered = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _isHovered = true),
      onExit: (_) => setState(() => _isHovered = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          width: widget.width,
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: _isHovered ? const Color(0xFF282828) : const Color(0xFF181818),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Column(
            crossAxisAlignment:
                widget.centeredText ? CrossAxisAlignment.center : CrossAxisAlignment.start,
            children: [
              widget.cover,
              const SizedBox(height: 10),
              Text(
                widget.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: widget.centeredText ? TextAlign.center : TextAlign.start,
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 13,
                  color: Colors.white,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                widget.subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: widget.centeredText ? TextAlign.center : TextAlign.start,
                style: const TextStyle(
                  color: Colors.grey,
                  fontSize: 11,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}