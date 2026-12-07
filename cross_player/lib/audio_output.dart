import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter_soloud/flutter_soloud.dart';

abstract interface class AudioOutput {
  Future<void> init();
  Future<Duration> play(String path);
  Future<void> stop();
  Future<void> pause();
  Future<void> resume();
  Future<void> seek(Duration position);
  Duration get position;
  bool get hasActiveVoice;
  double get outputLevel;
  void setEqualizerGains(List<double> gains);
  void setVolume(double volume);
  Future<void> dispose();
}

class SoLoudAudioOutput implements AudioOutput {
  final SoLoud _soloud = SoLoud.instance;
  AudioSource? _source;
  String? _sourcePath;
  StreamSubscription<AudioVisualizationData>? _visualization;
  SoundHandle? _handle;
  Float32List? _wave;
  bool _ownsEngine = false;
  bool _eqActive = false;
  double _volume = 1;
  double _headroom = 1;

  @override
  Future<void> init() async {
    if (_soloud.isInitialized) {
      throw StateError('SoLoud is already initialized by another owner.');
    }
    await _soloud.init(automaticCleanup: false);
    _ownsEngine = true;
    _soloud.setVisualizationEnabled(
      true,
      windowSize: 512,
      kind: VisualizationKind.wave,
    );
    _visualization ??= _soloud.audioVisualizationEvents.listen((data) {
      _wave = data.waveData;
    });
  }

  @override
  Future<Duration> play(String path) async {
    if (_sourcePath != path) {
      final previous = _source;
      _source = null;
      _sourcePath = null;
      if (previous != null) await _soloud.disposeSource(previous);
      _source = await _soloud.loadFile(path, mode: LoadMode.disk);
      _sourcePath = path;
    }
    final source = _source;
    if (source == null) throw StateError('Audio source was not loaded.');
    _handle = _soloud.play(source);
    _wave = null;
    return _soloud.getLength(source);
  }

  @override
  Future<void> stop() async {
    final source = _source;
    if (source != null && _soloud.isInitialized) {
      _soloud.stopAudioSource(source);
    }
    _handle = null;
    _wave = null;
  }

  @override
  Future<void> pause() async {
    final handle = _handle;
    if (handle != null && _soloud.getIsValidVoiceHandle(handle)) {
      _soloud.setPause(handle, true);
    }
  }

  @override
  Future<void> resume() async {
    final handle = _handle;
    if (handle != null && _soloud.getIsValidVoiceHandle(handle)) {
      _soloud.setPause(handle, false);
    }
  }

  @override
  Future<void> seek(Duration position) async {
    final handle = _handle;
    if (handle == null || !_soloud.getIsValidVoiceHandle(handle)) return;
    _soloud.seek(handle, position);
  }

  @override
  Duration get position {
    final handle = _handle;
    if (handle == null || !_soloud.getIsValidVoiceHandle(handle)) {
      return Duration.zero;
    }
    return _soloud.getPosition(handle);
  }

  @override
  bool get hasActiveVoice {
    final handle = _handle;
    return handle != null && _soloud.getIsValidVoiceHandle(handle);
  }

  @override
  double get outputLevel {
    final wave = _wave;
    if (wave == null || wave.isEmpty) return 0;
    return audioOutputLevel(wave, sampleRate: _soloud.sampleRate);
  }

  @override
  void setEqualizerGains(List<double> gains) {
    final filter = _soloud.filters.parametricEqFilter;
    if (gains.every((gain) => gain == 0)) {
      if (_eqActive) filter.deactivate();
      _eqActive = false;
      _headroom = 1;
      _applyVolume();
      return;
    }
    if (!_eqActive) {
      filter.activate();
      _eqActive = true;
    }
    filter.numBands.value = gains.length.toDouble();
    filter.wet.value = 1;
    for (var i = 0; i < gains.length; i++) {
      filter.bandFreq(i).value = const [
        60,
        220,
        1000,
        4000,
        12000,
      ][i].toDouble();
      filter.bandQ(i).value = 1;
      filter.bandGain(i).value = math.pow(10, gains[i] / 20).toDouble();
    }
    final maximumBoost = gains.fold<double>(0, math.max);
    _headroom = math.pow(10, -maximumBoost / 20).toDouble();
    _applyVolume();
  }

  @override
  void setVolume(double volume) {
    if (!volume.isFinite) {
      throw ArgumentError.value(volume, 'volume', 'Must be finite.');
    }
    _volume = volume.clamp(0.0, 1.0).toDouble();
    _applyVolume();
  }

  void _applyVolume() {
    if (_soloud.isInitialized) {
      _soloud.setGlobalVolume(_volume * _headroom);
    }
  }

  @override
  Future<void> dispose() async {
    await _visualization?.cancel();
    _visualization = null;
    try {
      await stop();
      if (_ownsEngine && _soloud.isInitialized) {
        _soloud.setVisualizationEnabled(false);
        final source = _source;
        if (source != null) await _soloud.disposeSource(source);
      }
    } finally {
      _source = null;
      _sourcePath = null;
      if (_ownsEngine && _soloud.isInitialized) await _soloud.deinitAsync();
    }
  }
}

@visibleForTesting
double audioOutputLevel(Float32List wave, {required int sampleRate}) {
  if (wave.isEmpty) return 0;

  var sum = 0.0;
  var lowPass = wave.first.toDouble();
  var lowPassSum = 0.0;
  var lowPassSquaredSum = 0.0;
  final coefficient = sampleRate > 0
      ? 1 - math.exp(-2 * math.pi * 150 / sampleRate)
      : 0.0;

  for (final sample in wave) {
    final value = sample.toDouble();
    sum += value * value;
    lowPass += coefficient * (value - lowPass);
    lowPassSum += lowPass;
    lowPassSquaredSum += lowPass * lowPass;
  }

  final mean = lowPassSum / wave.length;
  final lowFrequencyRms = math.sqrt(
    math.max(0, lowPassSquaredSum / wave.length - mean * mean),
  );
  final rms = math.sqrt(sum / wave.length);
  return ((rms + lowFrequencyRms * 0.75) * 2).clamp(0.0, 1.0);
}
