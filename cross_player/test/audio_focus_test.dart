import 'dart:async';

import 'package:audio_session/audio_session.dart';
import 'package:cross_player/audio_service_handler.dart';
import 'package:cross_player/library_storage.dart';
import 'package:cross_player/player_controller.dart';
import 'package:flutter_test/flutter_test.dart';

import 'library_controller_test.dart' show MemoryLibraryStorage;
import 'player_controller_test.dart' show FakeAudioOutput;

class _Session extends Fake implements AudioSession {
  final events = StreamController<AudioInterruptionEvent>.broadcast(sync: true);
  @override
  Stream<AudioInterruptionEvent> get interruptionEventStream => events.stream;
  @override
  Stream<void> get becomingNoisyEventStream => const Stream.empty();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('notifications leave playback alone and calls only resume previously playing music', () async {
    final session = _Session();
    addTearDown(session.events.close);
    final output = FakeAudioOutput();
    final player = PlayerController(
      audioOutput: output,
      libraryStorage: MemoryLibraryStorage(
        const LibraryData(files: [(name: 'Test', path: '/test')]),
      ),
    );
    addTearDown(player.dispose);
    final handler = SoLoudAudioHandler(player, session);
    await player.restoreLibrary();
    player.setTrackTags('/test', title: 'A full track title', artist: 'Chris');
    expect(handler.mediaItem.value?.title, 'A full track title');
    expect(handler.mediaItem.value?.artist, 'Chris');
    player.setTrackTags('/old', title: 'Late metadata');
    expect(handler.mediaItem.value?.title, 'A full track title');
    await player.resume();
    Future<void> focus(bool begin, AudioInterruptionType type) async {
      session.events.add(AudioInterruptionEvent(begin, type));
      await Future<void>.delayed(Duration.zero);
    }

    await focus(true, AudioInterruptionType.duck);
    await focus(false, AudioInterruptionType.duck);
    expect(output.pauses, 0);
    expect(output.volume, 1);
    expect(player.isPlaying, isTrue);
    await focus(true, AudioInterruptionType.pause);
    expect(player.isPlaying, isFalse);
    await focus(false, AudioInterruptionType.pause);
    expect(player.isPlaying, isTrue);
    await handler.pause();
    await focus(true, AudioInterruptionType.pause);
    await focus(false, AudioInterruptionType.pause);
    expect(player.isPlaying, isFalse);
    await player.resume();
    await focus(true, AudioInterruptionType.pause);
    await handler.pause();
    await focus(false, AudioInterruptionType.pause);
    expect(player.isPlaying, isFalse);
  });
}
