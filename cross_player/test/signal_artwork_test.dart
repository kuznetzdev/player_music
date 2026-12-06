import 'package:cross_player/signal_artwork.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('Vortex travels through sustained audio and opens on accents', (
    tester,
  ) async {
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
            width: 360,
            height: 180,
            child: SignalArtwork(
              playing: playing,
              level: level,
              shape: SignalShape.vortex,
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
    await tester.pump(const Duration(milliseconds: 300));
    expect(painter().phase, 0);

    for (var sample = 0; sample < 24; sample++) {
      level.value = sample.isEven ? .19 : .21;
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(painter().accentStrength, 0);
    final steadyPhase = painter().phase;
    await tester.pump(const Duration(milliseconds: 100));
    expect(painter().phase, greaterThan(steadyPhase));

    level.value = .8;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 48));
    expect(painter().accentStrength, greaterThan(.75));
    await show(playing: false);
    final pausedPhase = painter().phase;
    await tester.pump(const Duration(milliseconds: 400));
    expect(painter().phase, pausedPhase);
    expect(painter().accentStrength, 0);

    await show(reduceMotion: true);
    await tester.pump(const Duration(milliseconds: 100));
    expect(painter().phase, pausedPhase);
    expect(painter().audioLevel, 0);
    expect(painter().accentStrength, 0);

    await show(intensity: 0);
    await tester.pump(const Duration(milliseconds: 100));
    expect(painter().phase, pausedPhase);
    expect(painter().accentStrength, 0);
  });

  testWidgets('Audio level drives a moving contour light', (tester) async {
    final level = ValueNotifier(0.0);
    addTearDown(level.dispose);

    Future<void> show({
      required bool playing,
      bool reduceMotion = false,
      double intensity = 0.65,
      SignalShape shape = SignalShape.orbit,
    }) => tester.pumpWidget(
      MediaQuery(
        data: MediaQueryData(disableAnimations: reduceMotion),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: SizedBox(
            width: 360,
            height: 180,
            child: SignalArtwork(
              playing: playing,
              level: level,
              intensity: intensity,
              shape: shape,
            ),
          ),
        ),
      ),
    );

    SignalArtworkPainter painter() =>
        tester
                .widget<CustomPaint>(
                  find
                      .descendant(
                        of: find.byType(SignalArtwork),
                        matching: find.byType(CustomPaint),
                      )
                      .first,
                )
                .painter!
            as SignalArtworkPainter;

    await show(playing: true);
    expect(painter().audioLevel, 0);
    expect(painter().phase, 0);

    level.value = 1;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(painter().audioLevel, greaterThan(.5));
    expect(painter().audioLevel, lessThan(.6));
    final defaultIntensityEnergy = painter().audioLevel;
    final movingPhase = painter().phase;
    expect(movingPhase, greaterThan(0));

    await show(playing: true, intensity: 1);
    await tester.pump(const Duration(milliseconds: 200));
    expect(painter().audioLevel, greaterThan(defaultIntensityEnergy));

    level.value = 0;
    await tester.pump();
    final silentPhase = painter().phase;
    await tester.pump(const Duration(milliseconds: 300));
    expect(painter().audioLevel, 0);
    expect(painter().phase, greaterThan(silentPhase));

    level.value = 1;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    final resumedPhase = painter().phase;
    expect(resumedPhase, greaterThan(silentPhase));
    await show(playing: false);
    final pausedPhase = painter().phase;
    expect(pausedPhase, closeTo(resumedPhase, .001));
    await tester.pump(const Duration(milliseconds: 300));
    expect(painter().phase, closeTo(pausedPhase, .001));
    expect(painter().audioLevel, 0);

    await show(playing: true);
    level.value = 1;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    await show(playing: true, intensity: 0);
    final zeroIntensityPhase = painter().phase;
    expect(painter().audioLevel, 0);
    await tester.pump(const Duration(milliseconds: 300));
    expect(painter().phase, closeTo(zeroIntensityPhase, .001));

    await show(playing: true);
    await tester.pump(const Duration(milliseconds: 250));
    final activePhase = painter().phase;
    expect(activePhase, greaterThan(0));
    await show(playing: true, reduceMotion: true);
    final reducedPhase = painter().phase;
    expect(painter().audioLevel, 0);
    await tester.pump(const Duration(milliseconds: 300));
    expect(painter().phase, closeTo(reducedPhase, .001));

    expect(movingPhase, greaterThan(0));
  });

  testWidgets('Fold stays still in silence and deepens with audio', (
    tester,
  ) async {
    final level = ValueNotifier(0.0);
    addTearDown(level.dispose);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: SizedBox(
          width: 140,
          height: 160,
          child: SignalArtwork(
            playing: true,
            level: level,
            shape: SignalShape.fold,
          ),
        ),
      ),
    );

    SignalArtworkPainter painter() =>
        tester.widget<CustomPaint>(find.byType(CustomPaint).first).painter!
            as SignalArtworkPainter;

    expect(painter().shape, SignalShape.fold);
    expect(painter().audioLevel, 0);
    final quietDepth = painter().foldDepth;
    final stillPhase = painter().phase;
    await tester.pump(const Duration(milliseconds: 300));
    expect(painter().phase, closeTo(stillPhase, .001));

    level.value = 1;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    expect(painter().audioLevel, greaterThan(.45));
    expect(painter().foldDepth, greaterThan(quietDepth));
    expect(painter().phase, greaterThan(stillPhase));

    await tester.pump(const Duration(milliseconds: 3000));
    expect(painter().phase, closeTo(1, .001));
    await tester.pump(const Duration(milliseconds: 300));
    expect(painter().phase, closeTo(1, .001));

    level.value = 0;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    expect(painter().foldDepth, closeTo(quietDepth, .001));
  });

  testWidgets('All signal shapes are selectable', (tester) async {
    for (final shape in SignalShape.values) {
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(),
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: SizedBox(
              width: 360,
              height: 180,
              child: SignalArtwork(playing: false, shape: shape),
            ),
          ),
        ),
      );
      final painter =
          tester.widget<CustomPaint>(find.byType(CustomPaint).first).painter!
              as SignalArtworkPainter;
      expect(painter.shape, shape);
    }
  });

  testWidgets('Fold relaunches on a rising accent over audible audio', (
    tester,
  ) async {
    final level = ValueNotifier(.2);
    addTearDown(level.dispose);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: SizedBox(
          width: 140,
          height: 160,
          child: SignalArtwork(
            playing: true,
            level: level,
            shape: SignalShape.fold,
          ),
        ),
      ),
    );

    SignalArtworkPainter painter() =>
        tester.widget<CustomPaint>(find.byType(CustomPaint).first).painter!
            as SignalArtworkPainter;

    for (var sample = 0; sample < 30; sample++) {
      level.value = sample.isEven ? .19 : .21;
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(painter().phase, closeTo(1, .001));

    level.value = .6;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    final secondAccentPhase = painter().phase;
    expect(secondAccentPhase, greaterThan(0));
    expect(secondAccentPhase, lessThan(1));

    level.value = .7;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(painter().phase, greaterThan(secondAccentPhase));
  });

  testWidgets(
    'Fold honors pause, intensity, reduced motion, and shape changes',
    (tester) async {
      final level = ValueNotifier(1.0);
      addTearDown(level.dispose);

      Future<void> show({
        bool playing = true,
        double intensity = .65,
        bool reduceMotion = false,
        SignalShape shape = SignalShape.fold,
      }) => tester.pumpWidget(
        MediaQuery(
          data: MediaQueryData(disableAnimations: reduceMotion),
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: SizedBox(
              width: 140,
              height: 160,
              child: SignalArtwork(
                playing: playing,
                level: level,
                intensity: intensity,
                shape: shape,
              ),
            ),
          ),
        ),
      );

      SignalArtworkPainter painter() =>
          tester.widget<CustomPaint>(find.byType(CustomPaint).first).painter!
              as SignalArtworkPainter;

      await show();
      await tester.pump(const Duration(milliseconds: 120));
      expect(painter().audioLevel, greaterThan(.4));
      expect(painter().phase, greaterThan(0));

      await show(playing: false);
      final pausedPhase = painter().phase;
      await tester.pump(const Duration(milliseconds: 250));
      expect(painter().phase, closeTo(pausedPhase, .001));
      expect(painter().audioLevel, 0);

      await show(intensity: 0);
      final zeroIntensityPhase = painter().phase;
      await tester.pump(const Duration(milliseconds: 250));
      expect(painter().phase, closeTo(zeroIntensityPhase, .001));
      expect(painter().audioLevel, 0);

      await show(reduceMotion: true);
      final reducedPhase = painter().phase;
      await tester.pump(const Duration(milliseconds: 250));
      expect(painter().phase, closeTo(reducedPhase, .001));
      expect(painter().audioLevel, 0);

      await show(shape: SignalShape.wave);
      await tester.pump(const Duration(milliseconds: 120));
      expect(painter().phase, greaterThan(0));

      await show(shape: SignalShape.fold);
      await tester.pump(const Duration(milliseconds: 120));
      expect(painter().phase, greaterThan(0));
      expect(painter().phase, lessThan(1));
    },
  );

  testWidgets('Wave light keeps moving in one direction', (tester) async {
    final level = ValueNotifier(1.0);
    addTearDown(level.dispose);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: SizedBox(
          width: 360,
          height: 180,
          child: SignalArtwork(
            playing: true,
            level: level,
            shape: SignalShape.wave,
          ),
        ),
      ),
    );

    await tester.pump(const Duration(milliseconds: 2000));
    final painter =
        tester.widget<CustomPaint>(find.byType(CustomPaint).first).painter!
            as SignalArtworkPainter;
    expect(painter.phase, greaterThan(.5));
  });
}
