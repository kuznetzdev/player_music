import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

const _media = MethodChannel('dev.kuznetz.volna/media');
const _audioExtensions = {
  'aac',
  'aif',
  'aiff',
  'alac',
  'amr',
  'flac',
  'm4a',
  'mka',
  'mp3',
  'oga',
  'ogg',
  'opus',
  'wav',
  'wave',
  'wma',
};

typedef MusicItem = ({String name, String path});

Future<String?> pickMusicFolderPath() async {
  if (Platform.isAndroid) {
    return _media.invokeMethod<String>('pickFolder');
  }
  final directory = await FilePicker.pickDirectory(
    dialogTitle: 'Выберите папку с музыкой',
  );
  if (directory == null) return null;
  if (directory.scheme != 'file') {
    throw const FileSystemException('Папка недоступна');
  }
  return Directory.fromUri(directory).path;
}

Future<List<MusicItem>> listMusicFolder(String folder) async {
  if (Platform.isAndroid && folder.startsWith('content://')) {
    final items = await _media.invokeListMethod<Map<Object?, Object?>>(
      'listFolder',
      {'uri': folder},
    );
    return [
      for (final item in items ?? const <Map<Object?, Object?>>[])
        if (item case {'name': final String name, 'uri': final String uri})
          (name: name, path: uri),
    ];
  }
  final paths = await scanMusicDirectory(Directory(folder));
  return [
    for (final file in paths)
      (name: file.uri.pathSegments.last, path: file.path),
  ];
}

Future<List<MusicItem>?> pickMusicFolder() async {
  final folder = await pickMusicFolderPath();
  return folder == null ? null : listMusicFolder(folder);
}

Future<List<MusicItem>?> pickMusicFiles() async {
  if (Platform.isAndroid) {
    final items = await _media.invokeListMethod<Map<Object?, Object?>>(
      'pickFiles',
    );
    if (items == null) return null;
    return [
      for (final item in items)
        if (item case {'name': final String name, 'uri': final String uri})
          (name: name, path: uri),
    ];
  }
  final files = await FilePicker.pickFiles(type: FileType.audio);
  if (files.isEmpty) return null;
  return [
    for (final file in files)
      if (_filePath(file) case final String path) (name: file.name, path: path),
  ];
}

String? _filePath(PlatformFile file) {
  if (file.path case final path?) return path;
  final uri = file.uri;
  if (uri.scheme == 'content') return uri.toString();
  if (uri.scheme == 'file') return uri.toFilePath();
  return null;
}

Future<List<File>> scanMusicDirectory(Directory directory) async {
  final files = <File>[];
  final directories = [directory];
  while (directories.isNotEmpty) {
    final next = directories.removeLast();
    try {
      await for (final entry in next.list(followLinks: false)) {
        if (entry is Directory) {
          directories.add(entry);
        } else if (entry is File) {
          final name = entry.uri.pathSegments.last;
          final extension = name
              .substring(name.lastIndexOf('.') + 1)
              .toLowerCase();
          if (name.contains('.') && _audioExtensions.contains(extension)) {
            files.add(entry);
          }
        }
      }
    } on FileSystemException catch (error) {
      if (next == directory) rethrow;
      debugPrint('Пропущена недоступная подпапка: $error');
    }
  }
  files.sort((a, b) {
    final result = a.path.toLowerCase().compareTo(b.path.toLowerCase());
    return result == 0 ? a.path.compareTo(b.path) : result;
  });
  return files;
}

Future<String> resolveMusicPath(String path, String name) async {
  if (Platform.isAndroid && path.startsWith('content://')) {
    final localPath = await _media.invokeMethod<String>('cacheFile', {
      'uri': path,
      'name': name,
    });
    if (localPath == null || localPath.isEmpty) {
      throw const FileSystemException('Аудиофайл недоступен');
    }
    return localPath;
  }
  return path;
}

class FolderWatcher {
  final _subscriptions = <StreamSubscription<FileSystemEvent>>[];

  void update(Iterable<String> folders, VoidCallback changed) {
    if (Platform.isAndroid) {
      _media.setMethodCallHandler(
        folders.isEmpty
            ? null
            : (call) async {
                if (call.method == 'foldersChanged') changed();
              },
      );
      unawaited(_watchAndroid(folders.toList()));
      return;
    }
    for (final subscription in _subscriptions) {
      unawaited(subscription.cancel());
    }
    _subscriptions.clear();
    if (!Platform.isWindows) return;
    for (final path in folders) {
      final events = Directory(path).watch(
        recursive: true,
        events:
            FileSystemEvent.create |
            FileSystemEvent.delete |
            FileSystemEvent.move,
      );
      _subscriptions.add(
        events.listen(
          (_) => changed(),
          onError: (Object error) {
            debugPrint('Не удалось следить за папкой: $error');
          },
        ),
      );
    }
  }

  Future<void> _watchAndroid(List<String> folders) async {
    try {
      await _media.invokeMethod<void>('watchFolders', {'folders': folders});
    } on PlatformException catch (error) {
      debugPrint('Нет уведомлений об изменениях: $error');
    } on MissingPluginException {
      // The Android activity can be detached while audio keeps playing.
    }
  }
}
