import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../state/providers.dart';

Future<void> showQueueView(BuildContext context) async {
  final isWide = MediaQuery.of(context).size.width >= 850;

  if (isWide) {
    // Panel lateral derecho en PC
    await showGeneralDialog(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Cerrar cola',
      barrierColor: Colors.black54,
      transitionDuration: const Duration(milliseconds: 220),
      pageBuilder: (ctx, _, _) {
        return Align(
          alignment: Alignment.centerRight,
          child: Material(
            color: const Color(0xFF181818),
            elevation: 16,
            child: SizedBox(
              width: 390,
              height: double.infinity,
              child: const _QueuePanelContent(isSideSheet: true),
            ),
          ),
        );
      },
      transitionBuilder: (ctx, animation, _, child) {
        final offset = Tween<Offset>(
          begin: const Offset(1, 0),
          end: Offset.zero,
        ).animate(CurvedAnimation(parent: animation, curve: Curves.easeOutCubic));
        return SlideTransition(position: offset, child: child);
      },
    );
  } else {
    // Hoja inferior deslizable en Android / pantallas estrechas
    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF181818),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (ctx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.72,
        minChildSize: 0.45,
        maxChildSize: 0.94,
        builder: (_, scrollController) => _QueuePanelContent(
          isSideSheet: false,
          scrollController: scrollController,
        ),
      ),
    );
  }
}

class _QueuePanelContent extends ConsumerWidget {
  final bool isSideSheet;
  final ScrollController? scrollController;

  const _QueuePanelContent({
    required this.isSideSheet,
    this.scrollController,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(playerStateStreamProvider);
    final audioService = ref.watch(audioPlayerProvider);

    return ListenableBuilder(
      listenable: audioService,
      builder: (context, _) {
        final current = audioService.currentSong;
        final priority = audioService.priorityQueue;
        final upNext = audioService.upNextQueue;

        return SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (!isSideSheet)
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    margin: const EdgeInsets.only(top: 10, bottom: 4),
                    decoration: BoxDecoration(
                      color: Colors.grey[700],
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 12, 10, 10),
                child: Row(
                  children: [
                    const Icon(Icons.queue_music, color: Color(0xFF1DB954), size: 22),
                    const SizedBox(width: 10),
                    const Expanded(
                      child: Text(
                        'Cola de reproducción',
                        style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Cerrar',
                      icon: const Icon(Icons.close, color: Colors.grey),
                      onPressed: () => Navigator.pop(context),
                    ),
                  ],
                ),
              ),
              const Divider(color: Color(0xFF282828), height: 1),
              Expanded(
                child: ListView(
                  controller: scrollController,
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
                  children: [
                    // 1. Reproduciendo ahora
                    const Text(
                      'REPRODUCIENDO AHORA',
                      style: TextStyle(
                        color: Colors.grey,
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        letterSpacing: 0.6,
                      ),
                    ),
                    const SizedBox(height: 8),
                    if (current == null)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 12),
                        child: Text(
                          'No hay ninguna canción en reproducción.',
                          style: TextStyle(color: Colors.grey, fontSize: 13),
                        ),
                      )
                    else
                      Container(
                        decoration: BoxDecoration(
                          color: const Color(0xFF242424),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: ListTile(
                          dense: true,
                          leading: Icon(
                            audioService.isPlaying ? Icons.equalizer : Icons.music_note,
                            color: const Color(0xFF1DB954),
                          ),
                          title: Text(
                            current.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Color(0xFF1DB954),
                              fontWeight: FontWeight.bold,
                              fontSize: 14,
                            ),
                          ),
                          subtitle: Text(
                            current.artist,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: Colors.grey, fontSize: 12),
                          ),
                        ),
                      ),

                    const SizedBox(height: 20),

                    // 2. Próximas en la cola (añadidas manualmente)
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'PRÓXIMAS EN LA COLA (${priority.length})',
                            style: const TextStyle(
                              color: Colors.grey,
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                              letterSpacing: 0.6,
                            ),
                          ),
                        ),
                        if (priority.isNotEmpty)
                          TextButton(
                            onPressed: () => audioService.clearPriorityQueue(),
                            child: const Text(
                              'Vaciar cola',
                              style: TextStyle(color: Color(0xFF1DB954), fontSize: 12),
                            ),
                          ),
                      ],
                    ),
                    if (priority.isEmpty)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 10),
                        child: Text(
                          'Sin canciones añadidas a la cola.\nAñade canciones desde el menú o deslizando a la derecha en Android.',
                          style: TextStyle(color: Colors.grey, fontSize: 12),
                        ),
                      )
                    else
                      ReorderableListView.builder(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        buildDefaultDragHandles: false,
                        itemCount: priority.length,
                        onReorder: audioService.reorderPriorityQueue,
                        itemBuilder: (context, idx) {
                          final song = priority[idx];
                          return ListTile(
                            key: ValueKey('pq_${song.id}_$idx'),
                            dense: true,
                            contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                            leading: ReorderableDragStartListener(
                              index: idx,
                              child: const Padding(
                                padding: EdgeInsets.all(6),
                                child: Icon(Icons.drag_handle, color: Colors.grey, size: 20),
                              ),
                            ),
                            title: Text(
                              song.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
                            ),
                            subtitle: Text(
                              song.artist,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(color: Colors.grey, fontSize: 11),
                            ),
                            trailing: IconButton(
                              tooltip: 'Quitar de la cola',
                              icon: const Icon(Icons.close, size: 18, color: Colors.grey),
                              onPressed: () => audioService.removeFromPriorityQueue(idx),
                            ),
                            onTap: () => audioService.playFromPriorityQueue(idx),
                          );
                        },
                      ),

                    const SizedBox(height: 20),

                    // 3. Siguiente en la lista actual
                    Text(
                      'SIGUIENTE EN LA LISTA (${upNext.length})',
                      style: const TextStyle(
                        color: Colors.grey,
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        letterSpacing: 0.6,
                      ),
                    ),
                    const SizedBox(height: 8),
                    if (upNext.isEmpty)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 10),
                        child: Text(
                          'No hay más canciones pendientes en la lista actual.',
                          style: TextStyle(color: Colors.grey, fontSize: 12),
                        ),
                      )
                    else
                      ...List.generate(upNext.length, (idx) {
                        final song = upNext[idx];
                        return ListTile(
                          dense: true,
                          contentPadding: const EdgeInsets.symmetric(horizontal: 6),
                          leading: SizedBox(
                            width: 24,
                            child: Text(
                              '${idx + 1}',
                              textAlign: TextAlign.center,
                              style: const TextStyle(color: Colors.grey, fontSize: 12),
                            ),
                          ),
                          title: Text(
                            song.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 13),
                          ),
                          subtitle: Text(
                            song.artist,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: Colors.grey, fontSize: 11),
                          ),
                          trailing: IconButton(
                            tooltip: 'Omitir de siguientes',
                            icon: const Icon(Icons.remove_circle_outline,
                                size: 17, color: Colors.grey),
                            onPressed: () => audioService.removeFromUpNext(idx),
                          ),
                          onTap: () => audioService.playFromUpNext(idx),
                        );
                      }),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}