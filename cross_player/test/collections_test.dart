import 'dart:io';

import 'package:cross_player/collections.dart';
import 'package:cross_player/library_storage.dart';
import 'package:cross_player/player_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'library_controller_test.dart' show MemoryLibraryStorage;
import 'player_controller_test.dart' show FakeAudioOutput;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('collections persist CRUD and reject conflicting names', () async {
    final directory = await Directory.systemTemp.createTemp('collections-');
    addTearDown(() => directory.delete(recursive: true));
    final collections = MusicCollections(directory: directory);
    addTearDown(collections.dispose);
    await collections.create('First');
    await collections.setPlaylist('First', ['/missing', '/a', '/a']);
    await collections.create('Second');
    expect(() => collections.create('First'), throwsArgumentError);
    expect(() => collections.rename('First', 'Second'), throwsArgumentError);
    expect(collections.playlist('First'), ['/missing', '/a']);
    await collections.rename('First', 'Renamed');
    await Future.wait([
      collections.toggleFavorite('/a'),
      collections.toggleFavorite('/b'),
    ]);
    await collections.delete('Second');
    final restored = MusicCollections(directory: directory);
    addTearDown(restored.dispose);
    await restored.load();
    expect(restored.playlistNames, ['Renamed']);
    expect(restored.playlist('Renamed'), ['/missing', '/a']);
    expect(restored.favorites, ['/a', '/b']);
    await restored.toggleFavorite('/a');
    await restored.setPlaylist('Renamed', ['/a', '/missing']);
    final again = MusicCollections(directory: directory);
    addTearDown(again.dispose);
    await again.load();
    expect(again.favorites, ['/b']);
    expect(again.playlist('Renamed'), ['/a', '/missing']);
  });

  testWidgets('plays selected available track after missing entries', (
    tester,
  ) async {
    final directory = Directory.systemTemp.createTempSync(
      'collections-widget-',
    );
    addTearDown(() => directory.delete(recursive: true));
    final collections = MusicCollections(directory: directory);
    addTearDown(collections.dispose);
    await tester.runAsync(() async {
      await collections.toggleFavorite('/missing');
      await collections.toggleFavorite('/a');
      await collections.toggleFavorite('/b');
    });
    final player = PlayerController(
      audioOutput: FakeAudioOutput(),
      libraryStorage: MemoryLibraryStorage(
        const LibraryData(
          files: [(name: 'A', path: '/a'), (name: 'B', path: '/b')],
        ),
      ),
    );
    addTearDown(player.dispose);
    await player.restoreLibrary();
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showCollections(context, player, collections),
            child: const Text('Open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.text('Недоступен в библиотеке'), findsOneWidget);
    await tester.tap(find.text('B'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(player.currentTrack?.path, '/b');
    expect(player.queueIndices.map((i) => player.tracks[i].path), ['/a', '/b']);
    await player.pause();
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
