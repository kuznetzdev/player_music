import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:cross_player/signal_artwork.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('Inspect motion at 40 ms intervals', (tester) async {
    final audio = ValueNotifier<List<double>>(List.filled(24, 0));
    addTearDown(audio.dispose);
    for (final shape in [SignalShape.spectrum, SignalShape.spectrogram]) {
      await tester.pumpWidget(MaterialApp(home: SignalArtwork(key: ValueKey(shape), playing:true, spectrum:audio, shape:shape)));
      for (var t=0;t<=120;t++) {
        audio.value = List.generate(24,(i) {
          final drum = math.exp(-(t % 12) / 3) * math.exp(-math.pow(i-3,2)/8);
          final pitch = 10+4*math.sin(t*.095);
          final voice = .75*math.exp(-math.pow(i-pitch,2)/3) + .52*math.exp(-math.pow(i-pitch-6,2)/2);
          return (drum+voice+.13*math.sin(t+i).abs()).clamp(0.0,1.0);
        });
        await tester.pump(const Duration(milliseconds:40));
        if (![108,113,118].contains(t)) continue;
        final painter = tester.widget<CustomPaint>(find.byWidgetPredicate((w)=>w is CustomPaint && w.painter is SignalArtworkPainter)).painter!;
        await tester.runAsync(() async {
          final recorder = ui.PictureRecorder();
          final canvas = Canvas(recorder)..scale(2);
          painter.paint(canvas,const Size(360,210));
          final picture = recorder.endRecording();
          final image = await picture.toImage(720,420);
          final data = await image.toByteData(format:ui.ImageByteFormat.png);
          await File('${shape.name}-$t.png').writeAsBytes(data!.buffer.asUint8List());
          image.dispose();
          picture.dispose();
        });
      }
    }
  });
}
