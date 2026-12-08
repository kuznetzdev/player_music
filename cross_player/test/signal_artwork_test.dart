import 'package:cross_player/signal_artwork.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final shape in SignalShape.values) {
    testWidgets(
      '${shape.name} follows audio and stops when motion is disabled',
      (tester) async {
        final level = ValueNotifier(0.0);
        addTearDown(level.dispose);

        Future<void> show({
          bool playing = true,
          bool reduceMotion = false,
          double intensity = 1,
        }) => tester.pumpWidget(
          MediaQuery(
            data: MediaQueryData(disableAnimations: reduceMotion),
            child: Directionality(
              textDirection: TextDirection.ltr,
              child: SizedBox(
                width: 320,
                height: 150,
                child: SignalArtwork(
                  shape: shape,
                  playing: playing,
                  level: level,
                  intensity: intensity,
                ),
              ),
            ),
          ),
        );

        SignalArtworkPainter painter() =>
            tester.widget<CustomPaint>(find.byType(CustomPaint)).painter!
                as SignalArtworkPainter;

        await show();
        await tester.pump(const Duration(milliseconds: 450));
        expect(painter().phase, 0);
        expect(painter().audioLevel, 0);

        level.value = .2;
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 480));
        final phase = painter().phase;
        expect(painter().audioLevel, greaterThan(0));
        expect(painter().accentStrength, 0);
        await tester.pump(const Duration(milliseconds: 110));
        expect(painter().phase, isNot(phase));

        level.value = .85;
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 55));
        expect(painter().accentStrength, greaterThan(.25));
        final crestProgress = painter().accentProgress;
        expect(crestProgress, greaterThan(0));
        await tester.pump(const Duration(milliseconds: 90));
        expect(painter().accentProgress, greaterThan(crestProgress));

        await show(playing: false);
        final pausedPhase = painter().phase;
        await tester.pump(const Duration(milliseconds: 480));
        expect(painter().phase, pausedPhase);
        expect(painter().audioLevel, 0);
        expect(painter().accentStrength, 0);

        await show(intensity: 0);
        await tester.pump(const Duration(milliseconds: 250));
        expect(painter().phase, pausedPhase);
        expect(painter().audioLevel, 0);
        expect(painter().accentStrength, 0);

        await show(reduceMotion: true);
        await tester.pump(const Duration(milliseconds: 250));
        expect(painter().phase, pausedPhase);
        expect(painter().audioLevel, 0);
        expect(painter().accentStrength, 0);

        await show();
        await tester.pump(const Duration(milliseconds: 250));
        expect(painter().phase, isNot(pausedPhase));
        level.value = 0;
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 450));
        final silentPhase = painter().phase;
        await tester.pump(const Duration(milliseconds: 250));
        expect(painter().phase, silentPhase);
        expect(painter().audioLevel, 0);
      },
    );
  }
}
