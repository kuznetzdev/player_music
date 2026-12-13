import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import 'signal_artwork.dart';

class ViewOptions extends ChangeNotifier {
  SignalShape shape = SignalShape.spectrum;
  SignalTint tint = SignalTint.theme;
  double intensity = .65;
  bool motion = true;
  bool cover = true;
  Future<void> _pending = Future.value();
  bool _edited = false;

  Future<File> _file() async {
    final dir = await getApplicationSupportDirectory();
    return File('${dir.path}/visuals.json');
  }

  Future<void> load() async {
    try {
      final data = jsonDecode(await (await _file()).readAsString());
      if (_edited || data is! Map) return;
      tint = SignalTint.values.firstWhere(
        (v) => v.name == data['tint'],
        orElse: () => SignalTint.theme,
      );
      shape = SignalShape.values.firstWhere(
        (value) => value.name == data['shape'],
        orElse: () => SignalShape.spectrum,
      );
      if (data['intensity'] case final num value) {
        intensity = value.clamp(0, 1).toDouble();
      }
      motion = data['motion'] != false;
      cover = data['cover'] != false;
      notifyListeners();
    } on PathNotFoundException {
      return;
    } catch (error) {
      debugPrint('Не удалось прочитать параметры оформления: $error');
    }
  }

  void change(VoidCallback update, {bool save = true}) {
    _edited = true;
    update();
    notifyListeners();
    if (!save) return;
    _pending = _pending.then((_) async {
      try {
        final file = await _file();
        final temp = File('${file.path}.$pid.tmp');
        await temp.writeAsString(
          jsonEncode({
            'shape': shape.name,
            'tint': tint.name,
            'intensity': intensity,
            'motion': motion,
            'cover': cover,
          }),
          flush: true,
        );
        await temp.rename(file.path);
      } catch (error) {
        debugPrint('Не удалось сохранить оформление: $error');
      }
    });
  }
}
