import 'package:cross_player/main.dart';
import 'package:cross_player/player_controller.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('queue search normalizes Cyrillic, ё, and separators', () {
    expect(normalizeQueueSearch('Ёлка—Рок_Хит'), 'елка рок хит');
  });

  test(
    'queue search matches words in any order and keeps original indices',
    () {
      final tracks = [
        const Track(name: 'Инструментал', path: '0'),
        const Track(name: 'Ёлка — Рок-хит', path: '1'),
        const Track(name: 'Роковый хит', path: '2'),
      ];

      expect(queueSearchIndices(tracks, normalizeQueueSearch('ХИТ ёлка')), [1]);
    },
  );
}
