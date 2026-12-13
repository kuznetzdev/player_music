import 'dart:async';
import 'dart:io';

import 'package:cross_player/audio_output.dart';
import 'package:cross_player/player_controller.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter_test/flutter_test.dart';

class FakeAudioOutput implements AudioOutput {
  final sources = <String>[];
  Duration currentPosition = Duration.zero;
  Duration trackLength = const Duration(seconds: 3);
  Completer<void>? stopGate;
  int pauses = 0;
  int resumes = 0;
  int initCalls = 0;
  bool active = false;
  bool failInit = false;
  bool failPlay = false;
  bool failStop = false;
  bool disposed = false;
  List<double> spectrum = const [];
  double volume = 1;
  List<double> gains = [];

  @override
  Future<void> init() async {
    initCalls++;
    if (failInit) throw StateError('init failed');
  }

  @override
  Future<Duration> play(String path) async {
    if (failPlay) throw StateError('play failed');
    sources.add(path);
    currentPosition = Duration.zero;
    active = true;
    return trackLength;
  }

  @override
  Future<void> stop() async {
    if (failStop) throw StateError('stop failed');
    await stopGate?.future;
    active = false;
  }

  @override
  Future<void> pause() async {
    pauses++;
  }

  @override
  Future<void> resume() async {
    resumes++;
  }

  @override
  Future<void> seek(Duration position) async {
    currentPosition = position;
  }

  @override
  Duration get position {
    positionReads++;
    return currentPosition;
  }

  int positionReads = 0;
  int spectrumReads = 0;
  bool visualizing = false;
  @override
  void setSpectrumEnabled(bool enabled) => visualizing = enabled;

  @override
  bool get hasActiveVoice => active;

  @override
  List<double> get outputSpectrum {
    spectrumReads++;
    return spectrum;
  }

  @override
  void setEqualizerGains(List<double> gains) => this.gains = [...gains];

  @override
  void setVolume(double volume) => this.volume = volume;

  @override
  Future<void> dispose() async {
    disposed = true;
  }
}

base class FakeFile extends PlatformFile {
  FakeFile(this.name, this.uri);

  @override
  final String name;
  @override
  final Uri uri;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class FakePicker extends FilePickerPlatform {
  List<PlatformFile> files = [];
  Uri? directory;
  bool fail = false;

  @override
  Future<List<PlatformFile>> pickFiles({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    int compressionQuality = 0,
    AndroidOptions androidOptions = const AndroidOptions(),
    DarwinOptions darwinOptions = const DarwinOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async {
    if (fail) throw StateError('picker failed');
    return files;
  }

  @override
  Future<Uri?> pickDirectory({
    String? dialogTitle,
    String? initialDirectory,
    AndroidOptions androidOptions = const AndroidOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async {
    if (fail) throw StateError('picker failed');
    return directory;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final picker = FakePicker();
  FilePickerPlatform.instance = picker;

  FakeFile file(String name, String path) => FakeFile(name, Uri.file(path));
  String nativePath(String path) => Uri.file(path).toFilePath();

  Future<void> loadTwo(FakePicker picker, PlayerController player) async {
    picker.files = [file('one.mp3', '/one.mp3'), file('two.mp3', '/two.mp3')];
    await player.pickFiles();
  }

  Future<void> finishTrack(FakeAudioOutput audio) async {
    audio.active = false;
    await Future<void>.delayed(const Duration(milliseconds: 60));
    await Future<void>.delayed(Duration.zero);
  }

  test('selected files form a queue and playback can be controlled', () async {
    final audio = FakeAudioOutput();
    final player = PlayerController(audioOutput: audio);
    picker.files = [file('one.mp3', '/one.mp3'), file('two.mp3', '/two.mp3')];
    await player.pickFiles();
    expect(player.tracks.map((track) => track.name), ['one.mp3', 'two.mp3']);
    expect(player.currentIndex, 0);
    expect(audio.sources, [nativePath('/one.mp3')]);
    expect(player.isPlaying, isTrue);
    await player.togglePlayback();
    expect(audio.pauses, 1);
    await player.togglePlayback();
    expect(audio.resumes, 1);
    await player.next();
    expect(player.currentTrack?.name, 'two.mp3');
    await player.previous();
    expect(player.currentTrack?.name, 'one.mp3');
    player.dispose();
    await Future<void>.delayed(Duration.zero);
    expect(audio.disposed, isTrue);
  });

  test(
    'audio focus is requested on resume and released once on pause',
    () async {
      final audio = FakeAudioOutput();
      var requests = 0;
      var releases = 0;
      final player = PlayerController(
        audioOutput: audio,
        requestAudioFocus: () async {
          requests++;
          return true;
        },
        releaseAudioFocus: () async => releases++,
      );
      await loadTwo(picker, player);
      expect(requests, 1);
      await player.pause();
      await player.pause();
      expect(releases, 1);
      await player.resume();
      await player.resume();
      expect(requests, 2);
      await player.stop();
      expect(releases, 2);
      player.dispose();
    },
  );

  test('denied audio focus prevents playback', () async {
    final audio = FakeAudioOutput();
    final player = PlayerController(
      audioOutput: audio,
      requestAudioFocus: () async => false,
    );
    await loadTwo(picker, player);
    expect(audio.sources, isEmpty);
    expect(player.error, isNotNull);
    player.dispose();
  });

  test(
    'completion stays ready through auto-advance and clears at queue end',
    () async {
      final audio = FakeAudioOutput();
      final player = PlayerController(audioOutput: audio);
      await loadTwo(picker, player);
      await finishTrack(audio);
      expect(player.currentTrack?.name, 'two.mp3');
      expect(player.isPlaying, isTrue);
      expect(player.playbackCompleted, isFalse);
      await finishTrack(audio);
      expect(player.isPlaying, isFalse);
      expect(player.playbackCompleted, isTrue);
      player.dispose();
    },
  );

  test('cancel keeps queue; picker errors can be dismissed', () async {
    final audio = FakeAudioOutput();
    final player = PlayerController(audioOutput: audio);
    picker.files = [];
    await player.pickFiles();
    expect(player.tracks, isEmpty);
    expect(player.error, isNull);
    picker.fail = true;
    await player.pickFiles();
    expect(player.error, isNotNull);
    player.clearError();
    expect(player.error, isNull);
    picker.fail = false;
    player.dispose();
  });

  test('failed stop keeps the current track and reports an error', () async {
    final audio = FakeAudioOutput();
    final player = PlayerController(audioOutput: audio);
    await loadTwo(picker, player);
    audio.failStop = true;
    await player.next();
    expect(player.currentTrack?.name, 'one.mp3');
    expect(player.error, isNotNull);
    player.dispose();
  });

  test('dispose during stop does not start the next track', () async {
    final audio = FakeAudioOutput();
    final player = PlayerController(audioOutput: audio);
    await loadTwo(picker, player);
    final before = audio.sources.length;
    final gate = audio.stopGate = Completer<void>();
    final next = player.next();
    await Future<void>.delayed(Duration.zero);
    player.dispose();
    gate.complete();
    await next;
    audio.stopGate = null;
    expect(audio.sources.length, before);
  });

  test(
    'rapid track selections expose and play only the latest request',
    () async {
      final audio = FakeAudioOutput();
      final player = PlayerController(audioOutput: audio);
      picker.files = [
        file('one.mp3', '/one.mp3'),
        file('two.mp3', '/two.mp3'),
        file('three.mp3', '/three.mp3'),
      ];
      await player.pickFiles();

      final before = audio.sources.length;
      final gate = audio.stopGate = Completer<void>();
      final second = player.playTrack(1);
      await Future<void>.delayed(Duration.zero);
      final third = player.playTrack(2);

      expect(player.currentIndex, 0);
      expect(player.requestedTrackIndex, 2);
      gate.complete();
      await Future.wait([second, third]);

      expect(audio.sources.skip(before), [nativePath('/three.mp3')]);
      expect(player.currentIndex, 2);
      expect(player.requestedTrackIndex, isNull);
      expect(player.isPlaying, isTrue);
      player.dispose();
    },
  );

  test(
    'superseded stop clears playback state and failed selection can retry',
    () async {
      final audio = FakeAudioOutput();
      final player = PlayerController(audioOutput: audio);
      picker.files = [
        file('one.mp3', '/one.mp3'),
        file('two.mp3', '/two.mp3'),
        file('three.mp3', '/three.mp3'),
      ];
      await player.pickFiles();

      final gate = audio.stopGate = Completer<void>();
      final second = player.playTrack(1);
      await Future<void>.delayed(Duration.zero);
      final third = player.playTrack(2);
      audio.failPlay = true;
      gate.complete();
      await Future.wait([second, third]);
      audio.stopGate = null;

      expect(player.currentIndex, 0);
      expect(player.requestedTrackIndex, isNull);
      expect(player.isPlaying, isFalse);
      expect(audio.active, isFalse);

      audio.failPlay = false;
      await player.playTrack(2);
      expect(player.currentIndex, 2);
      expect(player.isPlaying, isTrue);
      player.dispose();
    },
  );

  test('old completion does not advance a manually selected track', () async {
    final audio = FakeAudioOutput();
    final player = PlayerController(audioOutput: audio);
    picker.files = [
      file('one.mp3', '/one.mp3'),
      file('two.mp3', '/two.mp3'),
      file('three.mp3', '/three.mp3'),
    ];
    await player.pickFiles();
    final before = audio.sources.length;
    final gate = audio.stopGate = Completer<void>();
    final switching = player.playTrack(1);
    await Future<void>.delayed(Duration.zero);
    await finishTrack(audio);
    gate.complete();
    audio.stopGate = null;
    await switching;
    await Future<void>.delayed(const Duration(milliseconds: 60));
    expect(audio.sources.skip(before), [nativePath('/two.mp3')]);
    expect(player.currentTrack?.name, 'two.mp3');
    expect(player.isPlaying, isTrue);
    player.dispose();
  });

  test('repeat off advances once, then stops and can replay', () async {
    final audio = FakeAudioOutput();
    final player = PlayerController(audioOutput: audio);
    await loadTwo(picker, player);
    expect(player.repeatMode, RepeatMode.off);
    expect(player.hasPrevious, isFalse);
    expect(player.hasNext, isTrue);
    await finishTrack(audio);
    expect(player.currentIndex, 1);
    expect(player.isPlaying, isTrue);
    expect(player.hasNext, isFalse);
    final playCount = audio.sources.length;
    await finishTrack(audio);
    expect(player.currentIndex, 1);
    expect(player.isPlaying, isFalse);
    expect(player.position, audio.trackLength);
    expect(audio.sources.length, playCount);
    await player.togglePlayback();
    expect(audio.sources.length, playCount + 1);
    expect(player.isPlaying, isTrue);
    player.dispose();
  });

  test('repeat queue wraps and repeat one keeps the current track', () async {
    final audio = FakeAudioOutput();
    final player = PlayerController(audioOutput: audio);
    await loadTwo(picker, player);
    player.cycleRepeatMode();
    expect(player.repeatMode, RepeatMode.queue);
    expect(player.hasPrevious, isTrue);
    await player.previous();
    expect(player.currentIndex, 1);
    expect(player.hasNext, isTrue);
    await player.next();
    expect(player.currentIndex, 0);
    await finishTrack(audio);
    expect(player.currentIndex, 1);
    await finishTrack(audio);
    expect(player.currentIndex, 0);
    player.cycleRepeatMode();
    expect(player.repeatMode, RepeatMode.one);
    expect(player.hasPrevious, isFalse);
    await player.next();
    expect(player.currentIndex, 1);
    expect(player.hasNext, isFalse);
    final playCount = audio.sources.length;
    await finishTrack(audio);
    expect(audio.sources.length, playCount + 1);
    expect(player.currentIndex, 1);
    expect(player.isPlaying, isTrue);
    player.cycleRepeatMode();
    expect(player.repeatMode, RepeatMode.off);
    player.dispose();
  });

  test('repeat queue repeats a single track automatically', () async {
    final audio = FakeAudioOutput();
    final player = PlayerController(audioOutput: audio);
    picker.files = [file('one.mp3', '/one.mp3')];
    await player.pickFiles();
    player.cycleRepeatMode();
    final playCount = audio.sources.length;
    await finishTrack(audio);
    expect(audio.sources.length, playCount + 1);
    expect(player.currentIndex, 0);
    expect(player.isPlaying, isTrue);
    player.dispose();
  });

  test(
    'shuffle visits each queued track once and includes later imports',
    () async {
      final audio = FakeAudioOutput();
      final player = PlayerController(audioOutput: audio);
      picker.files = [
        file('one.mp3', '/one.mp3'),
        file('two.mp3', '/two.mp3'),
        file('three.mp3', '/three.mp3'),
      ];
      await player.pickFiles();
      player.toggleShuffle();
      expect(player.shuffleEnabled, isTrue);
      expect(player.currentIndex, 0);

      picker.files = [file('four.mp3', '/four.mp3')];
      await player.pickFiles();
      final visited = <int>{player.currentIndex};
      for (var i = 0; i < 3; i++) {
        expect(player.hasNext, isTrue);
        await player.next();
        expect(visited.add(player.currentIndex), isTrue);
      }
      expect(visited, {0, 1, 2, 3});
      expect(player.hasNext, isFalse);
      await player.next();
      expect(visited, {0, 1, 2, 3});
      player.dispose();
    },
  );

  test('shuffle previous follows play order and repeat queue wraps', () async {
    final audio = FakeAudioOutput();
    final player = PlayerController(audioOutput: audio);
    picker.files = [
      file('one.mp3', '/one.mp3'),
      file('two.mp3', '/two.mp3'),
      file('three.mp3', '/three.mp3'),
    ];
    await player.pickFiles();
    player.toggleShuffle();
    await player.next();
    final second = player.currentIndex;
    await player.previous();
    expect(player.currentIndex, 0);
    await player.next();
    expect(player.currentIndex, second);

    player.cycleRepeatMode();
    final start = player.currentIndex;
    final visited = <int>{player.currentIndex};
    for (var i = 0; i < 2; i++) {
      await finishTrack(audio);
      expect(visited.add(player.currentIndex), isTrue);
    }
    await finishTrack(audio);
    expect(player.currentIndex, start);
    expect(visited, {0, 1, 2});
    player.dispose();
  });

  test('repeat one with shuffle replays the current track', () async {
    final audio = FakeAudioOutput();
    final player = PlayerController(audioOutput: audio);
    await loadTwo(picker, player);
    player.toggleShuffle();
    player.cycleRepeatMode();
    player.cycleRepeatMode();
    final current = player.currentIndex;
    final playCount = audio.sources.length;
    await finishTrack(audio);
    expect(player.currentIndex, current);
    expect(audio.sources.length, playCount + 1);
    player.dispose();
  });

  test(
    'duplicate imports append nothing and preserve current playback',
    () async {
      final audio = FakeAudioOutput();
      final player = PlayerController(audioOutput: audio);
      picker.files = [file('one.mp3', '/one.mp3')];
      await player.pickFiles();
      picker.files = [
        file('one-copy.mp3', '/one.mp3'),
        file('two.mp3', '/two.mp3'),
      ];
      await player.pickFiles();
      expect(player.tracks.map((track) => track.path), [
        nativePath('/one.mp3'),
        nativePath('/two.mp3'),
      ]);
      expect(player.currentTrack?.name, 'one.mp3');
      expect(audio.sources, [nativePath('/one.mp3')]);
      player.dispose();
    },
  );

  test('content URI is retained for deferred materialization', () async {
    final audio = FakeAudioOutput();
    final player = PlayerController(audioOutput: audio);
    picker.files = [FakeFile('one.mp3', Uri.parse('content://media/one'))];
    await player.pickFiles();
    expect(player.tracks.single.path, 'content://media/one');
    expect(audio.sources, ['content://media/one']);
    player.dispose();
  });

  testWidgets(
    'only visible playback requests FFT and background stays responsive',
    (tester) async {
      final audio = FakeAudioOutput()..trackLength = const Duration(minutes: 4);
      final player = PlayerController(audioOutput: audio);
      addTearDown(player.dispose);
      void draw() {}
      player.audioSpectrum.addListener(draw);
      await loadTwo(picker, player);
      await tester.pump(const Duration(seconds: 1));
      expect(audio.visualizing, isTrue);
      expect(audio.spectrumReads, 25);
      player.setForeground(false);
      expect(audio.visualizing, isFalse);
      audio.spectrumReads = 0;
      audio.positionReads = 0;
      await tester.pump(const Duration(seconds: 2));
      expect(audio.spectrumReads, 0);
      expect(audio.positionReads, lessThanOrEqualTo(5));
      expect(player.isPlaying, isTrue);
      player.setForeground(true);
      expect(audio.visualizing, isTrue);
      player.audioSpectrum.removeListener(draw);
      expect(audio.visualizing, isFalse);
      player.audioSpectrum.addListener(draw);
      await player.pause();
      expect(audio.visualizing, isFalse);
      player.audioSpectrum.removeListener(draw);
    },
  );

  test(
    'equalizer bounds gains and spectrum follows output and pause',
    () async {
      final audio = FakeAudioOutput()..spectrum = [0.2, 0.7];
      final player = PlayerController(audioOutput: audio);
      picker.files = [file('one.mp3', '/one.mp3')];
      player.audioSpectrum.addListener(() {});
      await player.pickFiles();
      expect(audio.gains, [0, 0, 0, 0, 0]);
      player.setEqualizerGains([9, -9, 4, 0, 1]);
      await Future<void>.delayed(Duration.zero);
      expect(player.equalizerGains, [8, -8, 4, 0, 1]);
      expect(player.equalizerFrequencies, [60, 220, 1000, 4000, 12000]);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(player.audioSpectrum.value, [0.2, 0.7]);
      expect(() => player.audioSpectrum.value[0] = 0, throwsUnsupportedError);
      await player.togglePlayback();
      expect(player.audioSpectrum.value, isEmpty);
      player.dispose();
    },
  );

  test(
    'volume clamps, propagates before playback, and survives EQ changes',
    () async {
      final audio = FakeAudioOutput();
      final player = PlayerController(audioOutput: audio);
      player.setVolume(.7);
      expect(player.volume, .7);
      picker.files = [file('one.mp3', '/one.mp3')];
      await player.pickFiles();
      expect(audio.volume, .7);

      player.setEqualizerGains([8, 0, 0, 0, 0]);
      await Future<void>.delayed(Duration.zero);
      expect(audio.volume, .7);
      player.setVolume(0);
      await Future<void>.delayed(Duration.zero);
      expect(audio.volume, 0);
      player.setVolume(2);
      await Future<void>.delayed(Duration.zero);
      expect(player.volume, 1);
      expect(audio.volume, 1);
      player.dispose();
    },
  );

  test(
    'failed initialization can be retried by selecting a track again',
    () async {
      final audio = FakeAudioOutput()..failInit = true;
      final player = PlayerController(audioOutput: audio);
      picker.files = [file('one.mp3', '/one.mp3')];
      await player.pickFiles();
      expect(player.error, isNotNull);
      audio.failInit = false;
      await player.playTrack(0);
      expect(audio.initCalls, 2);
      expect(player.isPlaying, isTrue);
      player.dispose();
    },
  );

  test(
    'folder import selects without playing and preserves active playback',
    () async {
      final audio = FakeAudioOutput();
      final player = PlayerController(audioOutput: audio);
      final directory = await Directory.systemTemp.createTemp('cross-player-');
      addTearDown(() => directory.delete(recursive: true));
      picker.directory = Uri.directory(directory.path);
      await player.pickFolder();
      expect(player.error, 'В выбранной папке нет аудиофайлов.');
      await File('${directory.path}${Platform.pathSeparator}one.mp3')
          .writeAsBytes([1]);
      await player.pickFolder();
      expect(player.tracks.single.name, 'one.mp3');
      expect(player.currentIndex, 0);
      expect(player.isPlaying, isFalse);
      expect(audio.initCalls, 0);
      expect(audio.sources, isEmpty);
      await player.togglePlayback();
      expect(player.isPlaying, isTrue);
      await player.pickFolder();
      expect(audio.sources, hasLength(1));
      expect(player.currentTrack?.name, 'one.mp3');
      expect(player.isPlaying, isTrue);
      player.dispose();
    },
  );
}
