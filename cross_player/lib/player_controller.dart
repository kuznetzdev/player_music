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

class _Spectrum extends ValueNotifier<List<double>> {
  _Spectrum(this.onDemandChanged) : super(const []);
  final VoidCallback onDemandChanged;
  bool get visible => hasListeners;

  @override
  void addListener(VoidCallback listener) {
    final first = !hasListeners;
    super.addListener(listener);
    if (first) onDemandChanged();
  }

  @override
  void removeListener(VoidCallback listener) {
    super.removeListener(listener);
    if (!hasListeners) onDemandChanged();
  }
}

class PlayerController extends ChangeNotifier {
  PlayerController({
    AudioOutput? audioOutput,
    this.requestAudioFocus,
    this.releaseAudioFocus,
    this.libraryStorage,
  }) : _audio = audioOutput ?? SoLoudAudioOutput();

  final AudioOutput _audio;
  final LibraryStorage? libraryStorage;
  final Map<String, List<Track>> _folders = {};
  final List<Track> _individual = [];
  bool libraryBusy = false;
  int libraryRevision = 0;
  int queueRevision = 0;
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
  late final _audioSpectrum = _Spectrum(_syncSpectrum);
  final _progress = ValueNotifier(Duration.zero);
  ValueListenable<Duration> get progress => _progress;
  bool _foreground = true;
  bool _analyzing = false;
  Future<void> _pending = Future.value();
  Future<void>? _initializing;
  Timer? _pollTimer;

  Timer? _sessionTimer;
  Timer? _sessionDebounce;
  Future<void> _sessionWrites = Future.value();
  int _scanRevision = 0;
  final _watcher = FolderWatcher();
  Timer? _refreshTimer;

  bool _scanAgain = false;

  void _watchFolders() {
    _refreshTimer?.cancel();
    _watcher.update(
      _foreground && !_disposed ? _folders.keys : const [],
      _scheduleRefresh,
    );
  }

  void _scheduleRefresh() {
    if (_disposed || !_foreground || _folders.isEmpty) return;
    _refreshTimer?.cancel();
    _refreshTimer = Timer(const Duration(milliseconds: 900), rescanLibrary);
  }

  Timer? _sleepTimer;
  final sleepRemaining = ValueNotifier<Duration?>(null);
  final List<String> _history = [];
  List<String> get history => List.unmodifiable(_history);
  List<String>? _collection;
  List<int> _cachedQueueIndices = const [];
  int _cachedQueueRevision = -1;
  Map<int, int> _queuePositions = const {};
  List<int> get queueIndices {
    if (_cachedQueueRevision != queueRevision) {
      final collection = _collection;
      if (collection == null) {
        _cachedQueueIndices = List.unmodifiable(
          List.generate(_tracks.length, (index) => index),
        );
      } else {
        final positions = {
          for (final (i, track) in _tracks.indexed) _pathKey(track.path): i,
        };
        _cachedQueueIndices = List.unmodifiable([
          for (final path in collection)
            if (positions[_pathKey(path)] case final int index) index,
        ]);
      }
      _queuePositions = {
        for (final (position, index) in _cachedQueueIndices.indexed)
          index: position,
      };
      _cachedQueueRevision = queueRevision;
    }
    return _cachedQueueIndices;
  }

  bool get customQueue => _collection != null;
  int? queuePosition(int libraryIndex) {
    return queueIndices.isEmpty ? null : _queuePositions[libraryIndex];
  }

  Duration? _restoredPosition;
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
  ({String path, String? title, String? artist})? _tags;
  ({String? title, String? artist}) get trackTags {
    final tags = _tags;
    if (tags == null || tags.path != currentTrack?.path) {
      return (title: null, artist: null);
    }
    return (title: tags.title, artist: tags.artist);
  }

  void setTrackTags(String path, {String? title, String? artist}) {
    if (currentTrack?.path != path) return;
    _tags = (path: path, title: title, artist: artist);
    _notify();
  }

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
    _scanRevision++;
    _folders[folder] = [
      for (final item in items) Track(name: item.name, path: item.path),
    ];
    await _rebuildLibrary();
    await _saveLibrary();
    _watchFolders();
    if (items.isEmpty) error = 'В выбранной папке нет аудиофайлов.';
    if (currentIndex < 0 && _tracks.isNotEmpty) currentIndex = 0;
  });

  Future<void> restoreLibrary() => _libraryOperation(() async {
    final storage = libraryStorage;
    if (storage == null) return;
    final data = await storage.load();
    final session = await storage.loadSession();
    _individual
      ..clear()
      ..addAll([
        for (final item in data.files) Track(name: item.name, path: item.path),
      ]);
    _folders.clear();
    for (final folder in data.folders) {
      _folders[folder] = [
        for (final item in data.folderCache[folder] ?? const [])
          Track(name: item.name, path: item.path),
      ];
    }
    _volume = session.volume;
    _equalizerGains = List.of(session.equalizer);
    _history
      ..clear()
      ..addAll(session.history);
    await _rebuildLibrary();
    final selected = session.currentPath == null
        ? -1
        : _tracks.indexWhere(
            (track) => _pathKey(track.path) == _pathKey(session.currentPath!),
          );
    currentIndex = selected >= 0 ? selected : (_tracks.isNotEmpty ? 0 : -1);
    if (selected >= 0) {
      position = Duration(milliseconds: session.positionMs);
      duration = Duration(milliseconds: session.durationMs);
      _restoredPosition = position;
    }
    _notify();
    _watchFolders();
    if (data.folders.isNotEmpty) unawaited(rescanLibrary());
  });

  Future<void> rescanLibrary() async {
    _refreshTimer?.cancel();
    if (_scanDone != null) {
      _scanAgain = true;
      return _scanDone!.future;
    }

    final done = _scanDone = Completer<void>();
    try {
      do {
        _scanAgain = false;
        await _scanFolders();
      } while (_scanAgain && !_disposed && _foreground);
    } finally {
      _scanDone = null;
      done.complete();
    }
  }

  Completer<void>? _scanDone;

  Future<void> _scanFolders() async {
    final revision = _scanRevision;
    final folders = _folders.keys.toList();
    final results = <String, List<Track>>{};
    var failed = false;
    for (final folder in folders) {
      if (_disposed || revision != _scanRevision || !_foreground) return;
      try {
        final items = await listMusicFolder(folder);
        final old = _folders[folder];
        if (old != null &&
            old.length == items.length &&
            items.indexed.every(
              (entry) =>
                  old[entry.$1].path == entry.$2.path &&
                  old[entry.$1].name == entry.$2.name,
            )) {
          continue;
        }
        results[folder] = [
          for (final item in items) Track(name: item.name, path: item.path),
        ];
      } catch (_) {
        failed = true;
      }
    }
    if (results.isEmpty && !failed) return;
    await _libraryOperation(() async {
      if (revision != _scanRevision) return;
      for (final entry in results.entries) {
        if (_folders.containsKey(entry.key)) _folders[entry.key] = entry.value;
      }
      if (results.isNotEmpty) {
        await _rebuildLibrary();
        if (currentIndex < 0 && _tracks.isNotEmpty) currentIndex = 0;
        await _saveLibrary();
      }
      if (failed) {
        error = 'Некоторые папки недоступны. Проверьте доступ и обновите библиотеку.';
      }
    });
  }

  Future<void> removeFolder(String path) => _libraryOperation(() async {
    if (!_folders.containsKey(path)) return;
    _scanRevision++;
    _folders.remove(path);
    _watchFolders();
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
      await libraryStorage?.save(
        LibraryData(
          folders: _folders.keys.toList(),
          folderCache: {
            for (final entry in _folders.entries)
              entry.key: [
                for (final track in entry.value)
                  (name: track.name, path: track.path),
              ],
          },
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

  Future<void> saveSession() {
    _sessionDebounce?.cancel();
    final storage = libraryStorage;
    if (storage == null) return Future.value();
    final snapshot = SessionData(
      currentPath: currentTrack?.path,
      positionMs: position.inMilliseconds,
      durationMs: duration.inMilliseconds,
      volume: _volume,
      equalizer: List.of(_equalizerGains),
      history: List.of(_history),
    );
    _sessionWrites = _sessionWrites.then((_) async {
      try {
        await storage.saveSession(snapshot);
      } catch (exception, stack) {
        debugPrint('Не удалось сохранить сеанс: $exception\n$stack');
        error = 'Не удалось сохранить сеанс.';
        _notify();
      }
    });
    return _sessionWrites;
  }

  void setSleepTimer(Duration? value) {
    _sleepTimer?.cancel();
    _sleepTimer = null;
    sleepRemaining.value = null;
    if (value != null && value > Duration.zero) {
      sleepRemaining.value = value;
      _sleepTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
        final left = value - Duration(seconds: timer.tick);
        if (left > Duration.zero) {
          sleepRemaining.value = left;
          return;
        }
        timer.cancel();
        _sleepTimer = null;
        sleepRemaining.value = null;
        if (isPlaying) unawaited(pause());
        _notify();
      });
    }
    _notify();
  }

  void setQueue(List<String> paths) {
    final allowed = _tracks.map((track) => _pathKey(track.path)).toSet();
    final seen = <String>{};
    queueRevision++;
    _collection = [
      for (final path in paths)
        if (allowed.contains(_pathKey(path)) && seen.add(_pathKey(path))) path,
    ];
    _resetShuffle();
    _notify();
  }

  void clearCollection() {
    _collection = null;
    queueRevision++;
    _resetShuffle();
    _notify();
  }

  Future<void> playCollection(List<String> paths, {int start = 0}) async {
    setQueue(paths);
    final queue = queueIndices;
    if (start >= 0 && start < queue.length) await playTrack(queue[start]);
  }

  void _resetShuffle() {
    _shuffleOrder.clear();
    if (_shuffleEnabled) {
      final remaining =
          queueIndices.where((index) => index != currentIndex).toList()
            ..shuffle(math.Random());
      if (queueIndices.contains(currentIndex)) _shuffleOrder.add(currentIndex);
      _shuffleOrder.addAll(remaining);
      _shuffleCursor = queueIndices.contains(currentIndex) ? 0 : -1;
    } else {
      _shuffleCursor = -1;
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
      _restoredPosition = null;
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
    queueRevision++;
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
    if (_collection != null) {
      final present = _tracks.map((track) => _pathKey(track.path)).toSet();
      _collection!.removeWhere((path) => !present.contains(_pathKey(path)));
    }
    _resetShuffle();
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
    _resetShuffle();
    _notify();
  }

  void setVolume(double volume) {
    if (!volume.isFinite) {
      throw ArgumentError.value(volume, 'volume', 'Must be finite.');
    }
    _volume = volume.clamp(0.0, 1.0).toDouble();
    _scheduleSessionSave();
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
    _scheduleSessionSave();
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

  Future<void> _playTrack(
    int index, {
    int? selectionRevision,
    Duration? resumePosition,
  }) async {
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
    _restoredPosition = null;
    if (resumePosition != null && resumePosition > Duration.zero) {
      final target = resumePosition > newDuration
          ? newDuration
          : resumePosition;
      await _audio.seek(target);
      position = target;
    }
    _history.removeWhere((path) => _pathKey(path) == _pathKey(track.path));
    _history.insert(0, track.path);
    if (_history.length > 100) _history.removeRange(100, _history.length);
    _scheduleSessionSave();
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
    if (resumePosition == null) position = Duration.zero;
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
      await _playTrack(currentIndex, resumePosition: _restoredPosition);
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
    await saveSession();
    if (releaseFocus) await _releaseFocus();
  }

  Future<void> _resumePlayback({bool requestFocus = true}) async {
    if (currentTrack == null || isPlaying) return;
    if (!_audio.hasActiveVoice ||
        (duration > Duration.zero && position >= duration)) {
      await _playTrack(currentIndex, resumePosition: _restoredPosition);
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
      _restoredPosition = null;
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
    final queue = queueIndices;
    final cursor = queuePosition(currentIndex);
    if (cursor == null) return null;
    final next = cursor + offset;
    if (next >= 0 && next < queue.length) return queue[next];
    if (_repeatMode == RepeatMode.queue && queue.isNotEmpty) {
      return queue[(next % queue.length + queue.length) % queue.length];
    }
    return null;
  }

  Future<void> seek(Duration value) => _run(() => _seek(value));

  Future<void> skipBy(Duration delta) => _run(() => _seek(position + delta));

  Future<void> _seek(Duration value) async {
    if (currentTrack == null) return;
    final bounded = value < Duration.zero
        ? Duration.zero
        : value > duration
        ? duration
        : value;
    if (_audio.hasActiveVoice) {
      await _audio.seek(bounded);
    } else {
      _restoredPosition = bounded;
    }
    position = bounded;
    _scheduleSessionSave();
    _setAudioSpectrum(const []);
    _notify();
  }

  void setForeground(bool foreground) {
    if (_foreground == foreground) return;
    _foreground = foreground;
    if (_folders.isNotEmpty) {
      _watchFolders();
      if (foreground) _scheduleRefresh();
    }
    if (isPlaying) {
      _syncSpectrum();
      _schedulePoll();
    }
  }

  void _syncSpectrum() {
    if (_disposed || !_initialized) return;
    final enabled =
        _foreground &&
        isPlaying &&
        _pollTimer != null &&
        _audioSpectrum.visible;
    if (_analyzing == enabled) return;
    try {
      _audio.setSpectrumEnabled(enabled);
      _analyzing = enabled;
    } on Exception catch (error) {
      // A failed visualizer must not stop audio or suppress track completion.
      debugPrint('Не удалось переключить анализ спектра: ${error.runtimeType}');
    }
  }

  void _schedulePoll() {
    _pollTimer?.cancel();
    // Retain tight end-of-track detection near the next transition.
    final fast =
        _foreground || duration - position <= const Duration(seconds: 1);
    final interval = Duration(milliseconds: fast ? 40 : 500);
    _pollTimer = Timer.periodic(interval, (timer) {
      _poll();
      if (!isPlaying) return;
      if (!fast || timer.tick % 5 == 0) _progress.value = position;
      if (!fast && duration - position <= const Duration(seconds: 1)) {
        _schedulePoll();
      }
    });
  }

  void _startPolling() {
    _schedulePoll();
    _syncSpectrum();
    _sessionTimer?.cancel();
    _sessionTimer = Timer.periodic(
      const Duration(seconds: 5),
      (_) => unawaited(saveSession()),
    );
  }

  void _stopPolling() {
    _pollTimer?.cancel();
    _pollTimer = null;
    _syncSpectrum();
    _sessionTimer?.cancel();
    _sessionTimer = null;
  }

  void _poll() {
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
      if (_analyzing) _setAudioSpectrum(_audio.outputSpectrum);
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
    final nextIndex = _repeatMode == RepeatMode.one
        ? currentIndex
        : _neighbor(1);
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

  void _scheduleSessionSave() {
    if (libraryStorage == null) return;
    _sessionDebounce?.cancel();
    _sessionDebounce = Timer(
      const Duration(milliseconds: 500),
      () => unawaited(saveSession()),
    );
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
    _watchFolders();
    sleepRemaining.dispose();
    _sleepTimer?.cancel();
    _sessionDebounce?.cancel();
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
    _progress.dispose();
    super.dispose();
  }
}
