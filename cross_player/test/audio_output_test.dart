import 'dart:math' as math;
import 'dart:typed_data';

import 'package:cross_player/audio_output.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('low frequencies contribute more than treble at equal amplitude', () {
    const sampleRate = 44100;
    final bass = _sineWave(frequency: 100, sampleRate: sampleRate);
    final treble = _sineWave(frequency: 4000, sampleRate: sampleRate);

    expect(
      audioOutputLevel(bass, sampleRate: sampleRate),
      greaterThan(audioOutputLevel(treble, sampleRate: sampleRate)),
    );
  });

  test('silence remains still and output is normalized', () {
    expect(audioOutputLevel(Float32List(512), sampleRate: 44100), 0);

    final loudBass = _sineWave(frequency: 60, sampleRate: 44100, amplitude: 1);
    expect(
      audioOutputLevel(loudBass, sampleRate: 44100),
      inInclusiveRange(0, 1),
    );
  });
}

Float32List _sineWave({
  required double frequency,
  required int sampleRate,
  double amplitude = 0.2,
}) => Float32List.fromList([
  for (var i = 0; i < 512; i++)
    amplitude * math.sin(2 * math.pi * frequency * i / sampleRate),
]);
