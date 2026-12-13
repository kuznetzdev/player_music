import 'dart:io';

import 'package:cross_player/library_storage.dart';
import 'package:cross_player/player_controller.dart';
import 'package:flutter_test/flutter_test.dart';

import 'player_controller_test.dart' show FakeAudioOutput;

class MemoryLibraryStorage extends LibraryStorage {
  MemoryLibraryStorage(this.data);
  LibraryData data;

  @override
  Future<LibraryData> load() async => data;

  @override
  Future<void> save(LibraryData value) async => data = value;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'restore, rescan and remove sources preserve files and playback indices',
    () async {
      final directory = await Directory.systemTemp.createTemp('volna-library-');
      addTearDown(() => directory.delete(recursive: true));
      final first = File('${directory.path}/first.mp3');
      final second = File('${directory.path}/second.mp3');
      await first.writeAsString('first');
      await second.writeAsString('second');
      final storage = MemoryLibraryStorage(
        LibraryData(
          folders: [directory.path],
          files: [(name: 'second.mp3', path: second.path)],
        ),
      );
      final audio = FakeAudioOutput();
      final player = PlayerController(
        audioOutput: audio,
        libraryStorage: storage,
      );
      addTearDown(player.dispose);

      await player.restoreLibrary();
      expect(player.isPlaying, isFalse);
      expect(player.tracks.length, 2);
      await player.playTrack(1);
      expect(File(player.currentTrack!.path).uri, first.uri);
      await player.removeTrack(0);
      expect(File(player.currentTrack!.path).uri, first.uri);
      expect(player.currentIndex, 0);
      expect(player.tracks.length, 2);
      expect(storage.data.files, isEmpty);
      expect(await second.exists(), isTrue);
      await player.removeFolder(directory.path);
      expect(player.tracks, isEmpty);
      expect(player.isPlaying, isFalse);
      expect(await first.exists(), isTrue);
      expect(storage.data.folders, isEmpty);
    },
  );

  test(
    'unavailable folder remains attached after restore and rescan',
    () async {
      final directory = await Directory.systemTemp.createTemp('volna-missing-');
      final missing = '${directory.path}/missing';
      addTearDown(() => directory.delete(recursive: true));
      final storage = MemoryLibraryStorage(LibraryData(folders: [missing]));
      final player = PlayerController(
        audioOutput: FakeAudioOutput(),
        libraryStorage: storage,
      );
      addTearDown(player.dispose);
      await player.restoreLibrary();
      await player.rescanLibrary();
      expect(player.libraryFolders, [missing]);
      expect(storage.data.folders, [missing]);
      expect(player.error, isNotNull);
    },
  );
}
