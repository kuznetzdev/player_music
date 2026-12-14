import 'dart:io';

import 'package:cross_player/library_storage.dart';
import 'package:cross_player/player_controller.dart';
import 'package:flutter_test/flutter_test.dart';

import 'player_controller_test.dart' show FakeAudioOutput;

class MemoryLibraryStorage extends LibraryStorage {
  MemoryLibraryStorage(this.data, [this.session = const SessionData()]);
  LibraryData data;
  SessionData session;

  @override
  Future<SessionData> loadSession() async => session;

  @override
  Future<void> saveSession(SessionData value) async => session = value;

  @override
  Future<LibraryData> load() async => data;

  @override
  Future<void> save(LibraryData value) async => data = value;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('rapid widget jumps accumulate, clamp and preserve pause', () async {
    final player = PlayerController(
      audioOutput: FakeAudioOutput(),
      libraryStorage: MemoryLibraryStorage(
        const LibraryData(files: [(name: 'Talk', path: '/talk')]),
        const SessionData(currentPath: '/talk', durationMs: 35000),
      ),
    );
    addTearDown(player.dispose);
    await player.restoreLibrary();
    const step = Duration(seconds: 15);
    await Future.wait([player.skipBy(step), player.skipBy(step)]);
    expect(player.position.inSeconds, 30);
    await player.skipBy(step);
    expect(player.position.inSeconds, 35);
    await player.skipBy(const Duration(seconds: -45));
    expect(player.position, Duration.zero);
    expect(player.isPlaying, isFalse);
  });

  test('resume reconciles nested additions and deletions without autoplay or idle writes', () async {
    final root = await Directory.systemTemp.createTemp('volna-watch-');
    addTearDown(() => root.delete(recursive: true));
    final first = await File('${root.path}/first.mp3').create();
    final storage = MemoryLibraryStorage(LibraryData(folders: [root.path]));
    final player = PlayerController(
      audioOutput: FakeAudioOutput(),
      libraryStorage: storage,
    );
    addTearDown(player.dispose);
    await player.restoreLibrary();
    await player.rescanLibrary();
    final cached = storage.data;
    final revision = player.libraryRevision;
    await player.rescanLibrary();
    expect(storage.data, same(cached));
    expect(player.libraryRevision, revision);
    player.setForeground(false);
    await first.delete();
    await File('${root.path}/album/new.mp3').create(recursive: true);
    await Future<void>.delayed(const Duration(milliseconds: 1100));
    expect(player.currentTrack?.name, 'first.mp3');
    player.setForeground(true);
    for (var i = 0; i < 40 && storage.data == cached; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    expect(player.tracks.single.name, 'new.mp3');
    expect(player.isPlaying, isFalse);
    expect(storage.data.folderCache[root.path]!.single.name, 'new.mp3');
  });

  test('removing the restored file clears its resume point', () async {
    final storage = MemoryLibraryStorage(
      const LibraryData(
        files: [(name: 'a', path: '/a'), (name: 'b', path: '/b')],
      ),
      const SessionData(currentPath: '/a', positionMs: 1000, durationMs: 3000),
    );
    final audio = FakeAudioOutput();
    final player = PlayerController(
      audioOutput: audio,
      libraryStorage: storage,
    );
    addTearDown(player.dispose);
    await player.restoreLibrary();
    await player.removeTrack(0);
    expect(player.currentTrack?.path, '/b');
    await player.resume();
    expect(audio.currentPosition, Duration.zero);
  });

  test(
    'folder without a cache selects a paused track after scanning',
    () async {
      final dir = await Directory.systemTemp.createTemp('volna-legacy-');
      addTearDown(() => dir.delete(recursive: true));
      await File('${dir.path}/song.mp3').writeAsString('music');
      final player = PlayerController(
        audioOutput: FakeAudioOutput(),
        libraryStorage: MemoryLibraryStorage(LibraryData(folders: [dir.path])),
      );
      addTearDown(player.dispose);
      await player.restoreLibrary();
      await player.rescanLibrary();
      expect(player.currentTrack?.name, 'song.mp3');
      expect(player.isPlaying, isFalse);
    },
  );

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
          folderCache: {
            directory.path: [
              (name: 'first.mp3', path: first.path),
              (name: 'second.mp3', path: second.path),
            ],
          },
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
  test(
    'restores paused position and sound settings, then resumes at position',
    () async {
      final storage = MemoryLibraryStorage(
        const LibraryData(files: [(name: 'a.mp3', path: '/a.mp3')]),
        const SessionData(
          currentPath: '/a.mp3',
          positionMs: 1000,
          durationMs: 3000,
          volume: 0.4,
          equalizer: [1, 2, 3, 4, 5],
          history: ['/a.mp3'],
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
      expect(player.position, const Duration(seconds: 1));
      expect(player.volume, 0.4);
      expect(player.equalizerGains, [1, 2, 3, 4, 5]);
      expect(player.history, ['/a.mp3']);
      expect(audio.sources, isEmpty);
      await player.resume();
      expect(audio.currentPosition, const Duration(seconds: 1));
      await player.pause();
      expect(storage.session.positionMs, 1000);
    },
  );

  test(
    'collection navigation uses its order and clear restores library queue',
    () async {
      final storage = MemoryLibraryStorage(
        const LibraryData(
          files: [
            (name: 'a', path: '/a'),
            (name: 'b', path: '/b'),
            (name: 'c', path: '/c'),
          ],
        ),
      );
      final player = PlayerController(
        audioOutput: FakeAudioOutput(),
        libraryStorage: storage,
      );
      addTearDown(player.dispose);
      await player.restoreLibrary();
      await player.playCollection(['/c', '/a']);
      expect(player.queueIndices, [2, 0]);
      await player.next();
      expect(player.currentIndex, 0);
      expect(player.hasNext, isFalse);
      player.setQueue(['/a', '/c']);
      expect(player.currentIndex, 0);
      expect(player.queueIndices, [0, 2]);
      player.clearCollection();
      expect(player.queueIndices, [0, 1, 2]);
    },
  );
}
