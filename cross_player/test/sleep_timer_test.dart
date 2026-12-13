import 'package:cross_player/library_storage.dart';
import 'package:cross_player/player_controller.dart';
import 'package:cross_player/sleep_timer.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'library_controller_test.dart' show MemoryLibraryStorage;
import 'player_controller_test.dart' show FakeAudioOutput;

void main() {
  for (final state in ['playing', 'paused', 'stopped']) {
    testWidgets('expiry while $state never starts audio', (tester) async {
      final audio = FakeAudioOutput();
      final player = PlayerController(
        audioOutput: audio,
        libraryStorage: MemoryLibraryStorage(
          const LibraryData(files: [(name: 'A', path: '/a')]),
        ),
      );
      addTearDown(player.dispose);
      await player.restoreLibrary();
      await player.resume();
      player.setSleepTimer(const Duration(seconds: 2));
      if (state == 'paused') await player.pause();
      if (state == 'stopped') await player.stop();
      await tester.pump(const Duration(seconds: 1));
      expect(player.sleepRemaining.value, const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      expect(player.sleepRemaining.value, isNull);
      expect(player.isPlaying, isFalse);
      expect(audio.pauses, state == 'stopped' ? 0 : 1);
      expect(audio.resumes, 0);
      expect(audio.sources, hasLength(1));
    });
  }
  testWidgets('edit and cancel a running timer', (tester) async {
    final player = PlayerController(audioOutput: FakeAudioOutput());
    addTearDown(player.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showSleepTimer(context, player),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    Future<void> tap(String label) async {
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }

    await tap('open');
    await tap('15');
    await tester.tap(find.byTooltip('Плюс минута'));
    await tester.pump();
    await tap('Запустить');
    expect(player.sleepRemaining.value, const Duration(minutes: 16));
    await tap('open');
    await tap('45');
    await tap('Запустить заново');
    expect(player.sleepRemaining.value, const Duration(minutes: 45));
    await tap('open');
    await tap('Отключить таймер');
    expect(player.sleepRemaining.value, isNull);
  });
}
