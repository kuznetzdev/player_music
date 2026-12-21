import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

import 'player_controller.dart';

class MusicCollections extends ChangeNotifier {
  MusicCollections({this.directory});

  final Directory? directory;
  final List<String> _favorites = [];
  final Map<String, List<String>> _playlists = {};
  Future<void> _writes = Future.value();

  List<String> get favorites => List.unmodifiable(_favorites);
  List<String> get playlistNames => List.unmodifiable(_playlists.keys);
  List<String> playlist(String name) =>
      List.unmodifiable(_playlists[name] ?? []);
  bool isFavorite(String path) => _favorites.contains(path);

  Future<File> _file() async => File(
    '${(directory ?? await getApplicationSupportDirectory()).path}${Platform.pathSeparator}collections.json',
  );

  Future<void> load() async {
    final file = await _file();
    if (!await file.exists()) return;
    final data = jsonDecode(await file.readAsString());
    if (data is! Map ||
        data['favorites'] is! List ||
        data['playlists'] is! Map) {
      throw const FormatException('Некорректный файл коллекций');
    }
    List<String> paths(dynamic value) {
      if (value is! List || value.any((v) => v is! String || v.isEmpty)) {
        throw const FormatException('Некорректный список треков');
      }
      return value.cast<String>().toList();
    }

    final favorites = paths(data['favorites']);
    final playlists = <String, List<String>>{};
    for (final entry in (data['playlists'] as Map).entries) {
      if (entry.key is! String || (entry.key as String).trim().isEmpty) {
        throw const FormatException('Некорректное название плейлиста');
      }
      playlists[entry.key as String] = paths(entry.value);
    }
    _favorites
      ..clear()
      ..addAll(favorites);
    _playlists
      ..clear()
      ..addAll(playlists);
    notifyListeners();
  }

  Future<void> _save() {
    final snapshot = jsonEncode({
      'favorites': _favorites,
      'playlists': _playlists,
    });
    final operation = _writes.then((_) async {
      final file = await _file();
      final temp = File('${file.path}.$pid.tmp');
      await temp.writeAsString(snapshot, flush: true);
      await temp.rename(file.path);
    });
    _writes = operation.catchError((Object _) {});
    return operation;
  }

  Future<void> toggleFavorite(String path) {
    if (!_favorites.remove(path)) _favorites.add(path);
    notifyListeners();
    return _save();
  }

  Future<void> create(String name) {
    if (name.trim().isEmpty || _playlists.containsKey(name)) {
      throw ArgumentError('Некорректное или занятое название');
    }
    _playlists[name] = [];
    notifyListeners();
    return _save();
  }

  Future<void> rename(String oldName, String name) {
    if (!_playlists.containsKey(oldName) ||
        name.trim().isEmpty ||
        (oldName != name && _playlists.containsKey(name))) {
      throw ArgumentError('Некорректное или занятое название');
    }
    final entries = _playlists.entries.toList();
    _playlists.clear();
    for (final entry in entries) {
      _playlists[entry.key == oldName ? name : entry.key] = entry.value;
    }
    notifyListeners();
    return _save();
  }

  Future<void> delete(String name) {
    _playlists.remove(name);
    notifyListeners();
    return _save();
  }

  Future<void> setPlaylist(String name, List<String> paths) {
    if (!_playlists.containsKey(name)) return Future.value();
    _playlists[name] = paths.toSet().toList();
    notifyListeners();
    return _save();
  }
}

Future<void> _saveAction(
  BuildContext context,
  Future<void> Function() action,
) async {
  try {
    await action();
  } catch (_) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Не удалось сохранить коллекции. Повторите действие.'),
        ),
      );
    }
  }
}

Future<String?> _askName(
  BuildContext context,
  MusicCollections collections, {
  String? initial,
}) async {
  return showDialog<String>(
    context: context,
    builder: (_) => _NameDialog(collections: collections, initial: initial),
  );
}

class _NameDialog extends StatefulWidget {
  const _NameDialog({required this.collections, this.initial});
  final MusicCollections collections;
  final String? initial;
  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  late final controller = TextEditingController(text: widget.initial);
  String? error;

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  void submit() {
    final value = controller.text.trim();
    if (value.isEmpty ||
        (value != widget.initial &&
            widget.collections.playlistNames.contains(value))) {
      setState(() => error = 'Введите уникальное название');
    } else {
      Navigator.pop(context, value);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.initial == null ? 'Новый плейлист' : 'Переименовать'),
    content: TextField(
      controller: controller,
      autofocus: true,
      maxLength: 100,
      decoration: InputDecoration(labelText: 'Название', errorText: error),
      onSubmitted: (_) => submit(),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Отмена'),
      ),
      FilledButton(onPressed: submit, child: const Text('Сохранить')),
    ],
  );
}

Future<void> showTrackMenu(
  BuildContext context,
  PlayerController player,
  MusicCollections collections,
  Track track,
) async {
  await showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (sheetContext) => SafeArea(
      child: ListView(
        shrinkWrap: true,
        children: [
          ListTile(
            title: Text(
              track.name,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          ListTile(
            leading: Icon(
              collections.isFavorite(track.path)
                  ? Icons.favorite
                  : Icons.favorite_border,
            ),
            title: Text(
              collections.isFavorite(track.path)
                  ? 'Убрать из избранного'
                  : 'В избранное',
            ),
            onTap: () {
              Navigator.pop(sheetContext);
              unawaited(
                _saveAction(
                  context,
                  () => collections.toggleFavorite(track.path),
                ),
              );
            },
          ),
          ListTile(
            leading: const Icon(Icons.playlist_add),
            title: const Text('Добавить в плейлист'),
            onTap: () async {
              Navigator.pop(sheetContext);
              await _choosePlaylist(context, player, collections, track.path);
            },
          ),
        ],
      ),
    ),
  );
}

Future<void> _choosePlaylist(
  BuildContext context,
  PlayerController player,
  MusicCollections collections,
  String path,
) async {
  final name = await showDialog<String>(
    context: context,
    builder: (context) => SimpleDialog(
      title: const Text('Добавить в плейлист'),
      children: [
        SimpleDialogOption(
          onPressed: () => Navigator.pop(context, ''),
          child: const Text('Создать плейлист'),
        ),
        for (final name in collections.playlistNames)
          SimpleDialogOption(
            onPressed: () => Navigator.pop(context, name),
            child: Text(name),
          ),
      ],
    ),
  );
  if (!context.mounted || name == null) return;
  var selected = name;
  if (selected.isEmpty) {
    final created = await _askName(context, collections);
    if (!context.mounted || created == null) return;
    selected = created;
    await _saveAction(context, () => collections.create(selected));
  }
  if (!context.mounted) return;
  final items = collections.playlist(selected);
  if (!items.contains(path)) {
    await _saveAction(
      context,
      () => collections.setPlaylist(selected, [...items, path]),
    );
  }
}

Future<void> showCollections(
  BuildContext context,
  PlayerController player,
  MusicCollections collections,
) => showModalBottomSheet<void>(
  context: context,
  useSafeArea: true,
  isScrollControlled: true,
  showDragHandle: true,
  builder: (_) => FractionallySizedBox(
    heightFactor: .87,
    child: _CollectionsPage(player: player, collections: collections),
  ),
);

class _CollectionsPage extends StatelessWidget {
  const _CollectionsPage({required this.player, required this.collections});
  final PlayerController player;
  final MusicCollections collections;

  @override
  Widget build(BuildContext context) => DefaultTabController(
    length: 4,
    child: Scaffold(
      appBar: AppBar(
        title: const Text('Моя музыка'),
        leading: IconButton(
          tooltip: 'Свернуть',
          onPressed: () => Navigator.pop(context),
          icon: const Icon(Icons.keyboard_arrow_down_rounded),
        ),
        bottom: const TabBar(
          isScrollable: true,
          tabs: [
            Tab(text: 'Избранное'),
            Tab(text: 'Плейлисты'),
            Tab(text: 'История'),
            Tab(text: 'Очередь'),
          ],
        ),
      ),
      body: AnimatedBuilder(
        animation: Listenable.merge([player, collections]),
        builder: (context, _) => TabBarView(
          children: [
            _TrackList(
              player: player,
              paths: collections.favorites,
              empty: 'Добавьте треки в избранное',
              onRemove: (path) =>
                  _saveAction(context, () => collections.toggleFavorite(path)),
            ),
            _playlists(context),
            _TrackList(
              player: player,
              paths: player.history,
              empty: 'История пока пуста',
            ),
            _TrackList(
              player: player,
              paths: [
                for (final index in player.queueIndices)
                  if (index >= 0 && index < player.tracks.length)
                    player.tracks[index].path,
              ],
              empty: 'Очередь пуста',
              editable: true,
              onReorder: player.setQueue,
              onRemove: (path) {
                final paths = [
                  for (final index in player.queueIndices)
                    player.tracks[index].path,
                ];
                paths.remove(path);
                player.setQueue(paths);
              },
              header: TextButton.icon(
                onPressed: player.clearCollection,
                icon: const Icon(Icons.library_music_outlined),
                label: const Text('Вся библиотека'),
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: _MiniPlayer(player: player),
    ),
  );

  Widget _playlists(BuildContext context) => ListView(
    children: [
      ListTile(
        leading: const Icon(Icons.add_circle_outline),
        title: const Text('Создать плейлист'),
        onTap: () async {
          final name = await _askName(context, collections);
          if (name != null && context.mounted) {
            await _saveAction(context, () => collections.create(name));
          }
        },
      ),
      if (collections.playlistNames.isEmpty)
        const Padding(
          padding: EdgeInsets.all(24),
          child: Text('Здесь появятся ваши плейлисты'),
        ),
      for (final name in collections.playlistNames)
        ListTile(
          leading: const Icon(Icons.queue_music),
          title: Text(name),
          subtitle: Text('Треков: ${collections.playlist(name).length}'),
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute<void>(
              builder: (_) => _PlaylistPage(
                player: player,
                collections: collections,
                name: name,
              ),
            ),
          ),
          trailing: PopupMenuButton<String>(
            onSelected: (value) async {
              if (value == 'rename') {
                final next = await _askName(
                  context,
                  collections,
                  initial: name,
                );
                if (next != null && next != name && context.mounted) {
                  await _saveAction(
                    context,
                    () => collections.rename(name, next),
                  );
                }
              } else {
                final confirmed = await showDialog<bool>(
                  context: context,
                  builder: (context) => AlertDialog(
                    title: const Text('Удалить плейлист?'),
                    content: Text(name),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(context, false),
                        child: const Text('Отмена'),
                      ),
                      TextButton(
                        onPressed: () => Navigator.pop(context, true),
                        child: const Text('Удалить'),
                      ),
                    ],
                  ),
                );
                if (confirmed == true && context.mounted) {
                  await _saveAction(context, () => collections.delete(name));
                }
              }
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'rename', child: Text('Переименовать')),
              PopupMenuItem(value: 'delete', child: Text('Удалить')),
            ],
          ),
        ),
    ],
  );
}

class _PlaylistPage extends StatelessWidget {
  const _PlaylistPage({
    required this.player,
    required this.collections,
    required this.name,
  });
  final PlayerController player;
  final MusicCollections collections;
  final String name;
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(name),
      actions: [
        IconButton(
          tooltip: 'Добавить треки',
          icon: const Icon(Icons.playlist_add),
          onPressed: () => showDialog<void>(
            context: context,
            builder: (context) => _AddTracks(
              player: player,
              collections: collections,
              name: name,
            ),
          ),
        ),
      ],
    ),
    body: AnimatedBuilder(
      animation: Listenable.merge([player, collections]),
      builder: (context, _) => _TrackList(
        player: player,
        paths: collections.playlist(name),
        empty: 'Добавьте треки в плейлист',
        editable: true,
        onReorder: (paths) =>
            _saveAction(context, () => collections.setPlaylist(name, paths)),
        onRemove: (path) {
          final paths = collections.playlist(name).toList()..remove(path);
          _saveAction(context, () => collections.setPlaylist(name, paths));
        },
      ),
    ),
    bottomNavigationBar: _MiniPlayer(player: player),
  );
}

class _AddTracks extends StatelessWidget {
  const _AddTracks({
    required this.player,
    required this.collections,
    required this.name,
  });
  final PlayerController player;
  final MusicCollections collections;
  final String name;
  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Добавить треки'),
    content: SizedBox(
      width: 450,
      child: AnimatedBuilder(
        animation: collections,
        builder: (context, _) => ListView(
          shrinkWrap: true,
          children: [
            for (final track in player.tracks)
              CheckboxListTile(
                title: Text(track.name),
                value: collections.playlist(name).contains(track.path),
                onChanged: (selected) {
                  final paths = collections.playlist(name).toList();
                  if (selected == true) {
                    paths.add(track.path);
                  } else {
                    paths.remove(track.path);
                  }
                  _saveAction(
                    context,
                    () => collections.setPlaylist(name, paths),
                  );
                },
              ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Готово'),
      ),
    ],
  );
}

class _TrackList extends StatelessWidget {
  const _TrackList({
    required this.player,
    required this.paths,
    required this.empty,
    this.editable = false,
    this.onReorder,
    this.onRemove,
    this.header,
  });
  final PlayerController player;
  final List<String> paths;
  final String empty;
  final bool editable;
  final void Function(List<String>)? onReorder;
  final void Function(String)? onRemove;
  final Widget? header;
  @override
  Widget build(BuildContext context) {
    final byPath = {for (final track in player.tracks) track.path: track};
    Widget row(int index) {
      final path = paths[index];
      final track = byPath[path];
      return ListTile(
        key: ValueKey(path),
        leading: Icon(
          track == null ? Icons.music_off_outlined : Icons.music_note,
        ),
        title: Text(
          track?.name ?? path,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        subtitle: track == null ? const Text('Недоступен в библиотеке') : null,
        onTap: track == null
            ? null
            : () {
                final available = paths
                    .where(byPath.containsKey)
                    .toSet()
                    .toList();
                player.playCollection(
                  available,
                  start: available.indexOf(path),
                );
              },
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (onRemove != null)
              IconButton(
                tooltip: 'Удалить',
                icon: const Icon(Icons.close),
                onPressed: () => onRemove!(path),
              ),
            if (editable)
              ReorderableDragStartListener(
                index: index,
                child: const SizedBox.square(
                  dimension: 48,
                  child: Tooltip(
                    message: 'Перетащить трек',
                    child: Icon(Icons.drag_handle_rounded),
                  ),
                ),
              ),
          ],
        ),
      );
    }

    if (paths.isEmpty) {
      return Column(
        children: [
          ?header,
          Expanded(child: Center(child: Text(empty))),
        ],
      );
    }
    return Column(
      children: [
        ?header,
        Expanded(
          child: editable
              ? ReorderableListView.builder(
                  buildDefaultDragHandles: false,
                  itemCount: paths.length,
                  onReorderItem: (oldIndex, newIndex) {
                    final next = paths.toList();
                    next.insert(newIndex, next.removeAt(oldIndex));
                    onReorder?.call(next);
                  },
                  itemBuilder: (_, index) => row(index),
                )
              : ListView.builder(
                  itemCount: paths.length,
                  itemBuilder: (_, index) => row(index),
                ),
        ),
      ],
    );
  }
}

class _MiniPlayer extends StatelessWidget {
  const _MiniPlayer({required this.player});
  final PlayerController player;
  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: player,
    builder: (context, _) => SafeArea(
      top: false,
      child: Material(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        child: ListTile(
          leading: const Icon(Icons.graphic_eq),
          title: Text(
            player.currentTrack?.name ?? 'Ничего не играет',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          trailing: IconButton(
            tooltip: player.isPlaying ? 'Пауза' : 'Воспроизвести',
            icon: Icon(player.isPlaying ? Icons.pause : Icons.play_arrow),
            onPressed: player.currentTrack == null
                ? null
                : player.togglePlayback,
          ),
        ),
      ),
    ),
  );
}
