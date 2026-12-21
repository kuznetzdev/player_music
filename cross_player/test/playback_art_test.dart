import 'package:cross_player/library_storage.dart';
import 'package:cross_player/playback_art.dart';
import 'package:cross_player/player_controller.dart';
import 'package:cross_player/track_metadata.dart';
import 'package:cross_player/signal_artwork.dart';
import 'package:cross_player/view_options.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'library_controller_test.dart' show MemoryLibraryStorage;
import 'player_controller_test.dart' show FakeAudioOutput;

void main() {
  testWidgets('drag preview returns to center and reports one swipe', (
    tester,
  ) async {
    final swipes = <bool>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 300,
              height: 160,
              child: PlayerSwipe(
                previewDrag: true,
                onSwipe: swipes.add,
                child: const ColoredBox(color: Colors.blue),
              ),
            ),
          ),
        ),
      ),
    );
    final gesture = await tester.startGesture(
      tester.getCenter(find.byType(PlayerSwipe)),
    );
    await gesture.moveBy(const Offset(-30, 0));
    await gesture.moveBy(const Offset(-60, 0));
    await tester.pump();
    expect(swipes, isEmpty);
    await gesture.up();
    await tester.pumpAndSettle();
    expect(swipes, [true]);
    final preview = tester.widget<AnimatedContainer>(
      find.byType(AnimatedContainer),
    );
    expect(preview.transform!.storage[12], 0);
  });

  testWidgets('slow horizontal drags switch once, short drags do not', (
    tester,
  ) async {
    final audio = FakeAudioOutput();
    final player = PlayerController(
      audioOutput: audio,
      libraryStorage: MemoryLibraryStorage(
        const LibraryData(
          files: [
            (name: 'Ocean', path: '/ocean'),
            (name: 'River', path: '/river'),
          ],
        ),
      ),
    );
    addTearDown(player.dispose);
    final options = ViewOptions()..shape = SignalShape.spectrogram;
    addTearDown(options.dispose);
    await player.restoreLibrary();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListenableBuilder(
            listenable: player,
            builder: (context, _) => PlaybackArt(
              player: player,
              options: options,
              metadata: const TrackMetadata(),
              settings: () {},
            ),
          ),
        ),
      ),
    );
    Future<void> drag(double dx) async {
      await tester.timedDrag(
        find.byType(PlaybackArt),
        Offset(dx, 0),
        const Duration(seconds: 1),
      );
      await tester.pumpAndSettle();
    }

    final surface = tester.element(find.byType(SignalArtwork));
    await drag(-34);
    expect(audio.sources, isEmpty);
    await drag(-120);
    expect(player.currentTrack?.name, 'River');
    expect(tester.element(find.byType(SignalArtwork)), same(surface));
    await drag(120);
    expect(player.currentTrack?.name, 'Ocean');
    expect(audio.sources, hasLength(2));
    await player.pause();
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
