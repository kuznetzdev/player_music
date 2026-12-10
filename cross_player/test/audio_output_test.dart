import 'dart:typed_data';

import 'package:cross_player/audio_output.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('FFT bands separate bass and treble without filling other bands', () {
    const sampleRate = 44100;
    const windowSize = 4096;
    final bass = _fftPeak(
      frequency: 100,
      sampleRate: sampleRate,
      windowSize: windowSize,
    );
    final treble = _fftPeak(
      frequency: 4000,
      sampleRate: sampleRate,
      windowSize: windowSize,
    );
    final bassBands = audioSpectrumFromFft(
      bass,
      sampleRate: sampleRate,
      windowSize: windowSize,
    );
    final trebleBands = audioSpectrumFromFft(
      treble,
      sampleRate: sampleRate,
      windowSize: windowSize,
    );

    expect(bassBands, hasLength(audioSpectrumBandCount));
    expect(trebleBands, hasLength(audioSpectrumBandCount));
    expect(bassBands.indexOf(1), lessThan(trebleBands.indexOf(1)));
    expect(bassBands.where((band) => band > 0), hasLength(1));
    expect(trebleBands.where((band) => band > 0), hasLength(1));
    expect([
      ...bassBands,
      ...trebleBands,
    ], everyElement(inInclusiveRange(0, 1)));
  });

  test('FFT mapping excludes DC and clamps magnitudes', () {
    final fft = Float32List(2048)..[0] = 1;
    final bands = audioSpectrumFromFft(
      fft,
      sampleRate: 44100,
      windowSize: 4096,
    );
    expect(bands, everyElement(0));

    fft[8] = 3;
    final clamped = audioSpectrumFromFft(
      fft,
      sampleRate: 44100,
      windowSize: 4096,
    );
    expect(clamped, everyElement(inInclusiveRange(0, 1)));
    expect(clamped, contains(1));
  });
}

Float32List _fftPeak({
  required double frequency,
  required int sampleRate,
  required int windowSize,
}) {
  final fft = Float32List(windowSize ~/ 2);
  final bin = (frequency * windowSize / sampleRate).round();
  fft[bin] = 1;
  return fft;
}
