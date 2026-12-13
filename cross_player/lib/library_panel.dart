import 'package:flutter/material.dart';

import 'player_controller.dart';

class LibraryPanel extends StatefulWidget {
  const LibraryPanel({super.key, required this.player, required this.row});

  final PlayerController player;
  final Widget Function(int) row;

  @override
  State<LibraryPanel> createState() => _LibraryPanelState();
}

class _LibraryPanelState extends State<LibraryPanel> {
  final _expanded = <String>{};

  Future<void> _remove(String name, Future<void> Function() remove) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Убрать из медиатеки?'),
        content: Text(
          '«$name» исчезнет из этого списка. Файлы на устройстве сохранятся.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Отмена'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Убрать'),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) await remove();
  }

  @override
  Widget build(BuildContext context) {
    final player = widget.player;
    final folders = player.libraryFolders;
    final files = player.individualIndices;
    final colors = Theme.of(context).colorScheme;
    final busy = player.libraryBusy;
    return CustomScrollView(
      key: const PageStorageKey('library'),
      primary: false,
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 4,
              children: [
                FilledButton.tonalIcon(
                  onPressed: busy ? null : player.pickFolder,
                  icon: const Icon(Icons.create_new_folder_outlined),
                  label: const Text('Добавить папку'),
                ),
                IconButton(
                  tooltip: 'Добавить файлы',
                  icon: const Icon(Icons.note_add_outlined),
                  onPressed: busy ? null : player.pickFiles,
                ),
                IconButton(
                  tooltip: 'Обновить содержимое папок',
                  icon: const Icon(Icons.refresh_rounded),
                  onPressed: busy || folders.isEmpty
                      ? null
                      : player.rescanLibrary,
                ),
              ],
            ),
          ),
        ),
        if (busy) const SliverToBoxAdapter(child: LinearProgressIndicator()),
        if (!busy && folders.isEmpty)
          const SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.symmetric(vertical: 16),
              child: Text(
                'Подключите папку с музыкой. При следующем запуске она откроется автоматически.',
              ),
            ),
          ),
        for (final path in folders)
          ..._group(
            path,
            player.folderName(path),
            player.folderIndices(path),
            colors,
          ),
        if (files.isNotEmpty) ..._group('', 'Отдельные файлы', files, colors),
      ],
    );
  }

  List<Widget> _group(
    String path,
    String title,
    List<int> indices,
    ColorScheme colors,
  ) {
    final open = _expanded.contains(path);
    final player = widget.player;
    final files = path.isEmpty;
    return [
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Material(
            color: colors.surfaceContainerLow,
            borderRadius: BorderRadius.circular(18),
            clipBehavior: Clip.antiAlias,
            child: Row(
              children: [
                Expanded(
                  child: Semantics(
                    expanded: open,
                    child: ListTile(
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 12,
                      ),
                      horizontalTitleGap: 10,
                      leading: Icon(
                        files
                            ? Icons.library_music_outlined
                            : open
                            ? Icons.folder_open_rounded
                            : Icons.folder_rounded,
                        color: colors.primary,
                      ),
                      title: Text(
                        title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: Text('Треков: ${indices.length}'),
                      trailing: Icon(
                        open ? Icons.expand_less : Icons.expand_more,
                      ),
                      onTap: () => setState(() {
                        if (open) {
                          _expanded.remove(path);
                        } else {
                          _expanded.add(path);
                        }
                      }),
                    ),
                  ),
                ),
                if (!files)
                  IconButton(
                    tooltip: 'Отключить папку «$title»',
                    onPressed: player.libraryBusy
                        ? null
                        : () => _remove(title, () => player.removeFolder(path)),
                    icon: const Icon(Icons.remove_circle_outline_rounded),
                  ),
              ],
            ),
          ),
        ),
      ),
      if (open)
        SliverList.builder(
          itemCount: indices.length,
          itemBuilder: (context, i) {
            final index = indices[i];
            if (!files) return widget.row(index);
            final track = player.tracks[index];
            return Row(
              children: [
                Expanded(child: widget.row(index)),
                IconButton(
                  tooltip: 'Убрать файл',
                  icon: const Icon(Icons.close_rounded),
                  onPressed: player.libraryBusy
                      ? null
                      : () => _remove(track.name, () async {
                          final current = player.tracks.indexOf(track);
                          if (current >= 0) await player.removeTrack(current);
                        }),
                ),
              ],
            );
          },
        ),
    ];
  }
}
