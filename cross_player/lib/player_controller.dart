import 'dart:async';
import 'dart:collection';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import 'audio_output.dart';
import 'media_files.dart';
import 'library_storage.dart';

const _equalizerBands = <int>[60, 220, 1000, 4000, 12000];
const equalizerFrequencies = _equalizerBands;

enum RepeatMode { off, queue, one }

class Track {
  const Track({required this.name, required this.path});

  final String name;
  final String path;
}

class PlayerController extends ChangeNotifier {
  PlayerController({
    AudioOutput? audioOutput,
    this.requestAudioFocus,
    this.releaseAudioFocus,
    LibraryStorage? libraryStorage,
  }) : _audio = audioOutput ?? SoLoudAudioOutput(),
       _libraryStorage = libraryStorage;

  final AudioOutput _audio;
  final LibraryStorage? _libraryStorage;
  final Map<String, List<Track>> _folders = {};
  final List<Track> _individual = [];
  bool libraryBusy = false;
  int libraryRevision = 0;
  final Map<String, List<int>> _folderIndices = {};
  List<int> _individualIndices = const [];
  List<String> get libraryFolders => List.unmodifiable(_folders.keys);
  List<int> folderIndices(String path) => _folderIndices[path] ?? const [];
  List<int> get individualIndices => _individualIndices;
  String folderName(String path) {
    final uri = Uri.tryParse(path);
    if (uri != null && uri.scheme == 'content') {
      final part = uri.pathSegments.isEmpty ? path : uri.pathSegments.last;
      return part.split('/').last.split(':').last;
    }
    return p.basename(p.normalize(path));
  }

  final Future<bool> Function()? requestAudioFocus;
  final Future<void> Function()? releaseAudioFocus;
  final List<Track> _tracks = [];
  final ValueNotifier<List<double>> _audioSpectrum = ValueNotifier(const []);
  Future<void> _pending = Future.value();
  Future<void>? _initializing;
  Timer? _pollTimer;
  Timer? _positionTimer;
  int _playbackRevision = 0;
  int _selectionRevision = 0;
  int? _requestedTrackIndex;
  bool _polling = false;
  bool _initialized = false;
  bool _completionScheduled = false;
  bool _disposed = false;
  RepeatMode _repeatMode = RepeatMode.off;
  bool _shuffleEnabled = false;
  final List<int> _shuffleOrder = [];
  int _shuffleCursor = -1;
  double _volume = 1;
  List<double> _equalizerGains = List.filled(_equalizerBands.length, 0);

  late final List<Track> tracks = UnmodifiableListView(_tracks);
  int currentIndex = -1;
  int? get requestedTrackIndex => _requestedTrackIndex;
  Track? get currentTrack => currentIndex >= 0 && currentIndex < _tracks.length
      ? _tracks[currentIndex]
      : null;
  RepeatMode get repeatMode => _repeatMode;
  bool get shuffleEnabled => _shuffleEnabled;
  double get volume => _volume;
  List<int> get equalizerFrequencies => _equalizerBands;
  bool get hasPrevious => _neighbor(-1) != null;
  bool get hasNext => _neighbor(1) != null;
  ValueListenable<List<double>> get audioSpectrum => _audioSpectrum;
  List<double> get equalizerGains => List.unmodifiable(_equalizerGains);
  Duration position = Duration.zero;
  Duration duration = Duration.zero;
  bool isPlaying = false;
  bool playbackCompleted = false;
  String? error;

  Future<void> pickFiles() => _libraryOperation(() async {
    final files = await pickMusicFiles();
    if (_disposed || files == null || files.isEmpty) return;
    final known = _individual.map((track) => _pathKey(track.path)).toSet();
    for (final file in files) {
      if (known.add(_pathKey(file.path))) {
        _individual.add(Track(name: file.name, path: file.path));
      }
    }
    await _rebuildLibrary();
    await _saveLibrary();
    if (currentIndex < 0 && _tracks.isNotEmpty) await _playTrack(0);
  });

  Future<void> pickFolder() => _libraryOperation(() async {
    final folder = await pickMusicFolderPath();
    if (_disposed || folder == null) return;
    final items = await listMusicFolder(folder);
    _folders[folder] = [
      for (final item in items) Track(name: item.name, path: item.path),
    ];
    await _rebuildLibrary();
    await _saveLibrary();
    if (items.isEmpty) error = 'В выбранной папке нет аудиофайлов.';
    if (currentIndex < 0 && _tracks.isNotEmpty) await _playTrack(0);
  });

  Future<void> restoreLibrary() => _libraryOperation(() async {
    final storage = _libraryStorage;
    if (storage == null) return;
    final data = await storage.load();
    _individual
      ..clear()
      ..addAll([
        for (final item in data.files) Track(name: item.name, path: item.path),
      ]);
    _folders.clear();
    var failed = false;
    for (final folder in data.folders) {
      try {
        final items = await listMusicFolder(folder);
        _folders[folder] = [
          for (final item in items) Track(name: item.name, path: item.path),
        ];
      } catch (_) {
        _folders[folder] = [];
        failed = true;
      }
    }
    await _rebuildLibrary();
    if (currentIndex < 0 && _tracks.isNotEmpty) currentIndex = 0;
    if (failed) {
      error =
          'Некоторые папки недоступны. Проверьте доступ и обновите библиотеку.';
    }
  });

  Future<void> rescanLibrary() => _libraryOperation(() async {
    var failed = false;
    for (final folder in _folders.keys.toList()) {
      try {
        final items = await listMusicFolder(folder);
        _folders[folder] = [
          for (final item in items) Track(name: item.name, path: item.path),
        ];
      } catch (_) {
        failed = true;
      }
    }
    await _rebuildLibrary();
    if (failed) {
      error =
          'Некоторые папки недоступны. Проверьте доступ и обновите библиотеку.';
    }
  });

  Future<void> removeFolder(String path) => _libraryOperation(() async {
    if (!_folders.containsKey(path)) return;
    _folders.remove(path);
    await _rebuildLibrary();
    await _saveLibrary();
  });

  Future<void> removeTrack(int index) {
    if (index < 0 || index >= _tracks.length) return Future.value();
    final key = _pathKey(_tracks[index].path);
    return _libraryOperation(() async {
      _individual.removeWhere((track) => _pathKey(track.path) == key);
      await _rebuildLibrary();
      await _saveLibrary();
    });
  }

  Future<void> _libraryOperation(Future<void> Function() operation) =>
      _run(() async {
        libraryBusy = true;
        _notify();
        try {
          await operation();
        } finally {
          libraryBusy = false;
          _notify();
        }
      });

  Future<void> _saveLibrary() async {
    try {
      await _libraryStorage?.save(
        LibraryData(
          folders: _folders.keys.toList(),
          files: [
            for (final track in _individual)
              (name: track.name, path: track.path),
          ],
        ),
      );
    } catch (exception, stack) {
      debugPrint('Не удалось сохранить библиотеку: $exception\n$stack');
      error = 'Не удалось сохранить библиотеку.';
    }
  }

  Future<void> _rebuildLibrary() async {
    final oldPath = currentTrack?.path;
    final next = <Track>[];
    final keys = <String>{};
    for (final track in [
      ..._individual,
      ..._folders.values.expand((items) => items),
    ]) {
      if (keys.add(_pathKey(track.path))) next.add(track);
    }
    final nextIndex = oldPath == null
        ? -1
        : next.indexWhere((track) => _pathKey(track.path) == _pathKey(oldPath));
    if (oldPath != null && nextIndex < 0) {
      ++_selectionRevision;
      _requestedTrackIndex = null;
      if (_initialized) await _audio.stop();
      ++_playbackRevision;
      _stopPolling();
      _setAudioSpectrum(const []);
      isPlaying = false;
      playbackCompleted = false;
      position = duration = Duration.zero;
      await _releaseFocus();
    }
    _tracks
      ..clear()
      ..addAll(next);
    libraryRevision++;
    final positions = {
      for (final (i, track) in next.indexed) _pathKey(track.path): i,
    };
    List<int> indices(List<Track> source) => List.unmodifiable(
      source.map((track) => positions[_pathKey(track.path)]!).toSet(),
    );
    _folderIndices.clear();
    for (final entry in _folders.entries) {
      _folderIndices[entry.key] = indices(entry.value);
    }
    _individualIndices = indices(_individual);
    currentIndex = nextIndex < 0 && oldPath != null && next.isNotEmpty
        ? 0
        : nextIndex;
    if (_requestedTrackIndex != null) _requestedTrackIndex = null;
    if (_shuffleEnabled) {
      _shuffleOrder.clear();
      if (currentIndex >= 0) _shuffleOrder.add(currentIndex);
      final remaining = [
        for (var i = 0; i < _tracks.length; i++)
          if (i != currentIndex) i,
      ]..shuffle(math.Random());
      _shuffleOrder.addAll(remaining);
      _shuffleCursor = currentIndex >= 0 ? 0 : -1;
    }
    _notify();
  }

  String _pathKey(String path) {
    if (Platform.isAndroid && path.startsWith('content://')) {
      final uri = Uri.parse(path);
      final parts = uri.pathSegments;
      if (parts.length >= 2 && parts[parts.length - 2] == 'document') {
        return '${uri.authority}/${parts.last}';
      }
    }
    return Platform.isWindows && !path.startsWith('content://')
        ? p.normalize(path).toLowerCase()
        : path;
  }

  Future<void> playTrack(int index) {
    if (index < 0 || index >= _tracks.length) return Future.value();
    final path = _tracks[index].path;
    final revision = ++_selectionRevision;
    _requestedTrackIndex = index;
    _notify();
    return _run(() async {
      try {
        final actualIndex = _tracks.indexWhere(
          (track) => _pathKey(track.path) == _pathKey(path),
        );
        if (actualIndex >= 0) {
          await _playTrack(actualIndex, selectionRevision: revision);
        }
      } finally {
        if (revision == _selectionRevision) {
          _requestedTrackIndex = null;
          _notify();
        }
      }
    });
  }

  void cycleRepeatMode() {
    _repeatMode = switch (_repeatMode) {
      RepeatMode.off => RepeatMode.queue,
      RepeatMode.queue => RepeatMode.one,
      RepeatMode.one => RepeatMode.off,
    };
    _notify();
  }

  void toggleShuffle() {
    _shuffleEnabled = !_shuffleEnabled;
    _shuffleOrder.clear();
    if (_shuffleEnabled && _tracks.isNotEmpty) {
      if (currentIndex >= 0) _shuffleOrder.add(currentIndex);
      final remaining = [
        for (var index = 0; index < _tracks.length; index++)
          if (index != currentIndex) index,
      ]..shuffle(math.Random());
      _shuffleOrder.addAll(remaining);
      _shuffleCursor = currentIndex >= 0 ? 0 : -1;
    } else {
      _shuffleCursor = -1;
    }
    _notify();
  }

  void setVolume(double volume) {
    if (!volume.isFinite) {
      throw ArgumentError.value(volume, 'volume', 'Must be finite.');
    }
    _volume = volume.clamp(0.0, 1.0).toDouble();
    _notify();
    if (_initializing != null) {
      unawaited(_run(() async => _audio.setVolume(_volume)));
    }
  }

  void setEqualizerGains(List<double> gains) {
    if (gains.length != _equalizerBands.length ||
        gains.any((gain) => !gain.isFinite)) {
      throw ArgumentError.value(
        gains,
        'gains',
        'Ожидается пять конечных значений dB.',
      );
    }
    _equalizerGains = [for (final gain in gains) gain.clamp(-8, 8).toDouble()];
    _notify();
    if (_initializing != null) {
      unawaited(_run(() async => _audio.setEqualizerGains(_equalizerGains)));
    }
  }

  Future<void> _ensureAudio() {
    if (_initialized) return Future.value();
    if (_initializing case final existing?) return existing;
    final initialization = _audio.init().then((_) {
      _audio.setEqualizerGains(_equalizerGains);
      _audio.setVolume(_volume);
      _initialized = true;
    });
    _initializing = initialization;
    return initialization.catchError((Object error, StackTrace stack) {
      if (identical(_initializing, initialization)) _initializing = null;
      Error.throwWithStackTrace(error, stack);
    });
  }

  Future<void> _playTrack(int index, {int? selectionRevision}) async {
    if (index < 0 || index >= _tracks.length) return;
    final revision = selectionRevision ?? _selectionRevision;
    if (revision != _selectionRevision) return;
    final requestFocus = requestAudioFocus;
    if (requestFocus != null && !await requestFocus()) {
      throw StateError('Audio focus was denied.');
    }
    await _ensureAudio();
    if (_disposed || revision != _selectionRevision) return;
    await _audio.stop();
    if (_disposed) return;
    _playbackRevision++;
    _completionScheduled = false;
    playbackCompleted = false;
    _stopPolling();
    _setAudioSpectrum(const []);
    isPlaying = false;
    position = Duration.zero;
    duration = Duration.zero;
    _notify();
    if (_disposed || revision != _selectionRevision) return;
    final track = _tracks[index];
    final path = await resolveMusicPath(track.path, track.name);
    if (_disposed || revision != _selectionRevision) return;
    final newDuration = await _audio.play(path);
    if (_disposed || revision != _selectionRevision) {
      await _audio.stop();
      return;
    }
    currentIndex = index;
    if (_shuffleEnabled) {
      var cursor = _shuffleOrder.indexOf(index);
      if (_shuffleCursor < 0 || cursor < 0) {
        _shuffleOrder
          ..remove(index)
          ..shuffle(math.Random())
          ..insert(0, index);
        cursor = 0;
      }
      _shuffleCursor = cursor;
    }
    duration = newDuration;
    position = Duration.zero;
    isPlaying = true;
    _startPolling();
    _notify();
  }

  Future<void> togglePlayback() => _run(() async {
    if (currentTrack == null) return;
    if (isPlaying) {
      await _pausePlayback();
    } else if (!_audio.hasActiveVoice ||
        (duration > Duration.zero && position >= duration)) {
      await _playTrack(currentIndex);
    } else {
      await _resumePlayback();
    }
  });

  Future<void> pause({bool releaseFocus = true}) =>
      _run(() => _pausePlayback(releaseFocus: releaseFocus));

  Future<void> resume({bool requestFocus = true}) =>
      _run(() => _resumePlayback(requestFocus: requestFocus));

  Future<void> _pausePlayback({bool releaseFocus = true}) async {
    if (!isPlaying) return;
    await _audio.pause();
    isPlaying = false;
    _stopPolling();
    _setAudioSpectrum(const []);
    _notify();
    if (releaseFocus) await _releaseFocus();
  }

  Future<void> _resumePlayback({bool requestFocus = true}) async {
    if (currentTrack == null || isPlaying) return;
    if (!_audio.hasActiveVoice ||
        (duration > Duration.zero && position >= duration)) {
      await _playTrack(currentIndex);
      return;
    }
    final activateFocus = requestAudioFocus;
    if (requestFocus && activateFocus != null && !await activateFocus()) {
      throw StateError('Audio focus was denied.');
    }
    await _audio.resume();
    isPlaying = true;
    _startPolling();
    _notify();
  }

  Future<void> previous() => _move(-1);

  Future<void> next() => _move(1);

  Future<void> stop() {
    ++_selectionRevision;
    _requestedTrackIndex = null;
    return _run(() async {
      await _audio.stop();
      ++_playbackRevision;
      _completionScheduled = true;
      playbackCompleted = false;
      isPlaying = false;
      position = Duration.zero;
      _stopPolling();
      _setAudioSpectrum(const []);
      _notify();
      await _releaseFocus();
    });
  }

  Future<void> _move(int offset) {
    final revision = _selectionRevision;
    return _run(() async {
      if (revision != _selectionRevision) return;
      final index = _neighbor(offset);
      if (index != null) {
        await _playTrack(index, selectionRevision: revision);
      }
    });
  }

  int? _neighbor(int offset) {
    if (currentIndex < 0) return null;
    if (_shuffleEnabled) {
      if (_shuffleCursor < 0) return null;
      final cursor = _shuffleCursor + offset;
      if (cursor >= 0 && cursor < _shuffleOrder.length) {
        return _shuffleOrder[cursor];
      }
      if (_repeatMode == RepeatMode.queue && _shuffleOrder.length > 1) {
        final wrapped =
            (cursor % _shuffleOrder.length + _shuffleOrder.length) %
            _shuffleOrder.length;
        return _shuffleOrder[wrapped];
      }
      return null;
    }
    final index = currentIndex + offset;
    if (index >= 0 && index < _tracks.length) return index;
    if (_repeatMode == RepeatMode.queue && _tracks.length > 1) {
      return index % _tracks.length;
    }
    return null;
  }

  Future<void> seek(Duration value) => _run(() async {
    if (currentTrack == null) return;
    final bounded = value < Duration.zero
        ? Duration.zero
        : value > duration
        ? duration
        : value;
    await _audio.seek(bounded);
    position = bounded;
    _setAudioSpectrum(const []);
    _notify();
  });

  void _startPolling() {
    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(const Duration(milliseconds: 40), (_) {
      unawaited(_poll());
    });
    _positionTimer?.cancel();
    _positionTimer = Timer.periodic(const Duration(milliseconds: 200), (_) {
      if (isPlaying) _notify();
    });
  }

  void _stopPolling() {
    _pollTimer?.cancel();
    _pollTimer = null;
    _positionTimer?.cancel();
    _positionTimer = null;
  }

  Future<void> _poll() async {
    if (_polling || _disposed || !isPlaying) return;
    _polling = true;
    try {
      if (!_audio.hasActiveVoice) {
        final revision = _playbackRevision;
        _stopPolling();
        isPlaying = false;
        position = duration;
        _setAudioSpectrum(const []);
        _notify();
        if (!_completionScheduled) {
          _completionScheduled = true;
          unawaited(_run(() => _completeTrack(revision)));
        }
        return;
      }
      position = _audio.position;
      _setAudioSpectrum(_audio.outputSpectrum);
    } catch (exception, stack) {
      _streamError(exception, stack);
    } finally {
      _polling = false;
    }
  }

  Future<void> _completeTrack(int revision) async {
    if (revision != _playbackRevision ||
        _requestedTrackIndex != null ||
        _audio.hasActiveVoice ||
        currentTrack == null) {
      return;
    }
    final nextIndex = switch (_repeatMode) {
      RepeatMode.off => _neighbor(1),
      RepeatMode.queue =>
        _shuffleEnabled
            ? _shuffleOrder[(_shuffleCursor + 1) % _shuffleOrder.length]
            : (currentIndex + 1) % _tracks.length,
      RepeatMode.one => currentIndex,
    };
    if (nextIndex != null) {
      await _playTrack(nextIndex);
    } else {
      position = duration;
      playbackCompleted = true;
      _notify();
      await _releaseFocus();
    }
  }

  void clearError() {
    error = null;
    _notify();
  }

  Future<void> _run(Future<void> Function() action) {
    final operation = _pending.then((_) async {
      if (_disposed) return;
      error = null;
      try {
        await action();
      } catch (exception, stack) {
        debugPrint('Ошибка плеера: $exception\n$stack');
        error = 'Не удалось открыть файл или управлять воспроизведением.';
        await _releaseFocus();
        _notify();
      }
    });
    _pending = operation;
    return operation;
  }

  void _streamError(Object exception, StackTrace stack) {
    debugPrint('Ошибка аудиопотока: $exception\n$stack');
    error = 'Ошибка воспроизведения аудиофайла.';
    isPlaying = false;
    _stopPolling();
    _setAudioSpectrum(const []);
    unawaited(_releaseFocus());
    _notify();
  }

  void _setAudioSpectrum(List<double> value) {
    if (listEquals(_audioSpectrum.value, value)) return;
    _audioSpectrum.value = List.unmodifiable(value);
  }

  Future<void> _releaseFocus() async {
    final releaseFocus = releaseAudioFocus;
    if (releaseFocus == null) return;
    try {
      await releaseFocus();
    } catch (exception, stack) {
      debugPrint('Не удалось освободить аудиофокус: $exception\n$stack');
    }
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _stopPolling();
    _setAudioSpectrum(const []);
    unawaited(
      _pending.whenComplete(_audio.dispose).catchError((
        Object error,
        StackTrace stack,
      ) {
        debugPrint('Ошибка освобождения плеера: $error\n$stack');
      }),
    );
    _audioSpectrum.dispose();
    super.dispose();
  }
}
