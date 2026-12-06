import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import 'player_themes.dart';

Future<void> _pendingSave = Future<void>.value();

Future<PlayerPalette> loadPlayerPalette() async {
  try {
    final file = await _paletteFile();
    final name = (await file.readAsString()).trim();
    return PlayerPalette.values.firstWhere(
      (palette) => palette.name == name,
      orElse: () => PlayerPalette.neon,
    );
  } on PathNotFoundException {
    return PlayerPalette.neon;
  } catch (error, stackTrace) {
    debugPrint('Не удалось прочитать тему плеера: $error\n$stackTrace');
    return PlayerPalette.neon;
  }
}

Future<void> savePlayerPalette(PlayerPalette palette) {
  _pendingSave = _pendingSave.then((_) async {
    try {
      final file = await _paletteFile();
      final temporary = File('${file.path}.$pid.tmp');
      await temporary.writeAsString(palette.name, flush: true);
      await temporary.rename(file.path);
    } catch (error, stackTrace) {
      debugPrint('Не удалось сохранить тему плеера: $error\n$stackTrace');
    }
  });
  return _pendingSave;
}

Future<File> _paletteFile() async {
  final directory = await getApplicationSupportDirectory();
  return File('${directory.path}${Platform.pathSeparator}player-palette.txt');
}
