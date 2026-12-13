import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

class LibraryData {
  const LibraryData({this.folders = const [], this.files = const []});

  final List<String> folders;
  final List<({String name, String path})> files;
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
    return LibraryData(folders: folders, files: files);
  }

  Future<void> save(LibraryData data) async {
    final file = await _file();
    final temporary = File('${file.path}.$pid.tmp');
    await temporary.writeAsString(
      jsonEncode({
        'folders': data.folders,
        'files': [
          for (final item in data.files) {'name': item.name, 'path': item.path},
        ],
      }),
      flush: true,
    );
    await temporary.rename(file.path);
  }
}
