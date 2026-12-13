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
  void setSpectrumEnabled(bool enabled);
  List<double> get outputSpectrum;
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
  List<double> _spectrum = const [];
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
    _soloud.setFftDecibelRange(-76, -16);
    _soloud.setFftSmoothing(0.3);
    _visualization ??= _soloud.audioVisualizationEvents.listen((data) {
      if (!_analyzing) return;
      final fft = data.fftData;
      _spectrum = fft == null
          ? const []
          : audioSpectrumFromFft(
              fft,
              sampleRate: _soloud.sampleRate,
              windowSize: 4096,
            );
    });
  }

  bool _analyzing = false;

  @override
  void setSpectrumEnabled(bool enabled) {
    if (_analyzing == enabled || !_ownsEngine || !_soloud.isInitialized) return;
    _soloud.setVisualizationEnabled(
      enabled,
      windowSize: 4096,
      kind: VisualizationKind.fft,
    );
    _analyzing = enabled;
    if (!enabled) _spectrum = const [];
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
    _spectrum = const [];
    return _soloud.getLength(source);
  }

  @override
  Future<void> stop() async {
    final source = _source;
    if (source != null && _soloud.isInitialized) {
      _soloud.stopAudioSource(source);
    }
    _handle = null;
    _spectrum = const [];
  }

  @override
  Future<void> pause() async {
    _spectrum = const [];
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
    _spectrum = const [];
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
  List<double> get outputSpectrum => _spectrum;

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

const audioSpectrumBandCount = 24;

@visibleForTesting
List<double> audioSpectrumFromFft(
  Float32List fft, {
  required int sampleRate,
  required int windowSize,
}) {
  const minimumFrequency = 30.0;
  const maximumFrequency = 16000.0;
  if (fft.isEmpty || sampleRate <= 0 || windowSize <= 0) {
    return List<double>.filled(audioSpectrumBandCount, 0);
  }

  final nyquist = sampleRate / 2;
  final upperFrequency = math.min(maximumFrequency, nyquist);
  final result = List<double>.filled(audioSpectrumBandCount, 0);
  if (upperFrequency <= minimumFrequency) return result;

  final logRange = math.log(upperFrequency / minimumFrequency);
  var bin = 1;
  for (var band = 0; band < audioSpectrumBandCount; band++) {
    final low =
        minimumFrequency * math.exp(logRange * band / audioSpectrumBandCount);
    final high =
        minimumFrequency *
        math.exp(logRange * (band + 1) / audioSpectrumBandCount);
    var peak = 0.0;
    for (; bin < fft.length; bin++) {
      final frequency = bin * sampleRate / windowSize;
      if (frequency < low) continue;
      if (frequency >= high) break;
      final magnitude = fft[bin].toDouble();
      if (magnitude.isFinite) peak = math.max(peak, magnitude);
    }
    result[band] = peak.clamp(0.0, 1.0).toDouble();
  }
  return result;
}
