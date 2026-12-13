import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

class LibraryData {
  const LibraryData({
    this.folders = const [],
    this.files = const [],
    this.folderCache = const {},
  });

  final List<String> folders;
  final List<({String name, String path})> files;
  final Map<String, List<({String name, String path})>> folderCache;
}

class LibraryStorage {
  Future<File> _file() async {
    final directory = await getApplicationSupportDirectory();
    return File('${directory.path}${Platform.pathSeparator}library.json');
  }

  Future<LibraryData> load() async {
    final File file = await _file();
    if (!await file.exists()) return const LibraryData();
    final data = jsonDecode(await file.readAsString());
    if (data is! Map || data['folders'] is! List || data['files'] is! List) {
      throw const FormatException('Invalid library');
    }
    final folders = <String>[];
    for (final value in data['folders'] as List) {
      if (value is! String || value.isEmpty) {
        throw const FormatException('Invalid folder');
      }
      folders.add(value);
    }
    final files = <({String name, String path})>[];
    for (final value in data['files'] as List) {
      if (value is! Map ||
          value['name'] is! String ||
          value['path'] is! String ||
          (value['name'] as String).isEmpty ||
          (value['path'] as String).isEmpty) {
        throw const FormatException('Invalid file');
      }
      files.add((name: value['name'] as String, path: value['path'] as String));
    }
    List<({String name, String path})> readItems(dynamic values) {
      if (values is! List) return [];
      return [
        for (final item in values)
          if (item is Map &&
              item['name'] is String &&
              item['path'] is String &&
              (item['name'] as String).isNotEmpty &&
              (item['path'] as String).isNotEmpty)
            (name: item['name'] as String, path: item['path'] as String),
      ];
    }

    final cache = <String, List<({String name, String path})>>{};
    final rawCache = data['folderCache'];
    if (rawCache is Map) {
      for (final folder in folders) {
        cache[folder] = readItems(rawCache[folder]);
      }
    }
    return LibraryData(folders: folders, files: files, folderCache: cache);
  }

  Future<SessionData> loadSession() async {
    final library = await _file();
    final file = File(
      '${library.parent.path}${Platform.pathSeparator}session.json',
    );
    if (!await file.exists()) return const SessionData();
    final data = jsonDecode(await file.readAsString());
    if (data is! Map) throw const FormatException('Invalid session');
    final rawVolume = data['volume'];
    final volume = rawVolume is num && rawVolume.isFinite
        ? rawVolume.toDouble().clamp(0.0, 1.0)
        : 1.0;
    final rawEq = data['equalizer'];
    final equalizer =
        rawEq is List &&
            rawEq.length == 5 &&
            rawEq.every((v) => v is num && v.isFinite)
        ? [for (final v in rawEq) (v as num).toDouble().clamp(-8.0, 8.0)]
        : <double>[0, 0, 0, 0, 0];
    int milliseconds(dynamic value) => value is int && value >= 0 ? value : 0;
    return SessionData(
      currentPath: data['currentPath'] is String
          ? data['currentPath'] as String
          : null,
      positionMs: milliseconds(data['positionMs']),
      durationMs: milliseconds(data['durationMs']),
      volume: volume,
      equalizer: equalizer,
      history: data['history'] is List
          ? [
              for (final item in data['history'] as List)
                if (item is String) item,
            ]
          : [],
    );
  }

  Future<void> saveSession(SessionData data) async {
    final library = await _file();
    final file = File(
      '${library.parent.path}${Platform.pathSeparator}session.json',
    );
    final temporary = File('${file.path}.$pid.tmp');
    await temporary.writeAsString(
      jsonEncode({
        'currentPath': data.currentPath,
        'positionMs': data.positionMs,
        'durationMs': data.durationMs,
        'volume': data.volume,
        'equalizer': data.equalizer,
        'history': data.history,
      }),
      flush: true,
    );
    await temporary.rename(file.path);
  }

  Future<void> save(LibraryData data) async {
    final file = await _file();
    final temporary = File('${file.path}.$pid.tmp');
    await temporary.writeAsString(
      jsonEncode({
        'folders': data.folders,
        'folderCache': {
          for (final entry in data.folderCache.entries)
            entry.key: [
              for (final item in entry.value)
                {'name': item.name, 'path': item.path},
            ],
        },
        'files': [
          for (final item in data.files) {'name': item.name, 'path': item.path},
        ],
      }),
      flush: true,
    );
    await temporary.rename(file.path);
  }
}

class SessionData {
  const SessionData({
    this.currentPath,
    this.positionMs = 0,
    this.durationMs = 0,
    this.volume = 1,
    this.equalizer = const [0, 0, 0, 0, 0],
    this.history = const [],
  });
  final String? currentPath;
  final int positionMs;
  final int durationMs;
  final double volume;
  final List<double> equalizer;
  final List<String> history;
}
