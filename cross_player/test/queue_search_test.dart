import 'package:cross_player/main.dart';
import 'package:cross_player/player_controller.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('search prioritizes exact names and word prefixes', () {
    final tracks = [
      const Track(name: 'Мегарок', path: '0'),
      const Track(name: 'Рок концерт', path: '1'),
      const Track(name: 'Рок', path: '2'),
      const Track(name: 'Лучший рок', path: '3'),
    ];
    expect(queueSearchIndices(tracks, normalizeQueueSearch('рок')), [
      2,
      1,
      3,
      0,
    ]);
    expect(queueSearchIndices(tracks, ''), [0, 1, 2, 3]);
  });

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
