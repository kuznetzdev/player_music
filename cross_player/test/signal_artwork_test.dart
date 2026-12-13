import 'package:cross_player/signal_artwork.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('tint blends from the displayed color, including rapid taps', (
    tester,
  ) async {
    Future<void> show(SignalTint tint, {bool reduced = false}) =>
        tester.pumpWidget(
          MaterialApp(
            home: MediaQuery(
              data: MediaQueryData(disableAnimations: reduced),
              child: SignalArtwork(playing: false, tint: tint),
            ),
          ),
        );
    Color primary() =>
        (tester
                    .widget<CustomPaint>(
                      find.byWidgetPredicate(
                        (w) =>
                            w is CustomPaint &&
                            w.painter is SignalArtworkPainter,
                      ),
                    )
                    .painter!
                as SignalArtworkPainter)
            .palette
            .primary;
    await show(SignalTint.lagoon);
    final original = primary();
    await show(SignalTint.sunset);
    expect(primary(), original);
    await tester.pump(const Duration(milliseconds: 190));
    final mid = primary();
    expect(mid, isNot(original));
    expect(mid, isNot(const Color(0xffffce77)));
    await show(SignalTint.frost);
    expect(primary(), mid);
    await tester.pumpAndSettle();
    expect(primary(), const Color(0xfff5fcff));
    await show(SignalTint.sunset, reduced: true);
    expect(primary(), const Color(0xffffce77));
  });

  testWidgets('records four seconds of spectrum with newest samples first', (
    tester,
  ) async {
    final spectrum = ValueNotifier<List<double>>(List<double>.filled(24, 0));
    addTearDown(spectrum.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: SizedBox(
          width: 340,
          height: 220,
          child: SignalArtwork(
            playing: true,
            shape: SignalShape.spectrogram,
            spectrum: spectrum,
            trackKey: 'one',
          ),
        ),
      ),
    );
    spectrum.value = [
      for (var i = 0; i < 24; i++) i == 2 || i == 17 ? .9 : .05,
    ];
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    SignalArtworkPainter painter() =>
        tester
                .widget<CustomPaint>(
                  find.byWidgetPredicate(
                    (widget) =>
                        widget is CustomPaint &&
                        widget.painter is SignalArtworkPainter,
                  ),
                )
                .painter!
            as SignalArtworkPainter;
    expect(painter().bands[2], greaterThan(painter().bands[3]));
    expect(painter().bands[17], greaterThan(painter().bands[16]));
    expect(painter().history, isNotEmpty);
    expect(painter().historyOffset, greaterThan(0));
    expect(painter().historyOffset, lessThan(1));
    spectrum.value = [for (var i = 0; i < 24; i++) i == 9 ? 1.0 : 0.0];
    for (var i = 0; i < 110; i++) {
      await tester.pump(const Duration(milliseconds: 40));
    }
    expect(painter().history, hasLength(101));
    expect(painter().history.last[9], greaterThan(0));
    spectrum.value = List<double>.filled(24, 0);
    await tester.pump(const Duration(milliseconds: 80));
    expect(painter().history.first[9], 0);
    expect(painter().history.last[9], greaterThan(0));
    expect(painter().peaks[9], greaterThan(painter().bands[9]));
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'clears track history and settles while paused or reduced motion',
    (tester) async {
      final spectrum = ValueNotifier<List<double>>(List<double>.filled(24, .8));
      addTearDown(spectrum.dispose);
      var playing = true;
      var reduceMotion = false;
      var tickerEnabled = true;
      var trackKey = 'first';
      Future<void> show() => tester.pumpWidget(
        MediaQuery(
          data: MediaQueryData(disableAnimations: reduceMotion),
          child: TickerMode(
            enabled: tickerEnabled,
            child: MaterialApp(
              home: SizedBox(
                width: 320,
                height: 160,
                child: SignalArtwork(
                  playing: playing,
                  spectrum: spectrum,
                  trackKey: trackKey,
                  shape: SignalShape.spectrum,
                  intensity: 1,
                ),
              ),
            ),
          ),
        ),
      );
      SignalArtworkPainter painter() =>
          tester
                  .widget<CustomPaint>(
                    find.byWidgetPredicate(
                      (widget) =>
                          widget is CustomPaint &&
                          widget.painter is SignalArtworkPainter,
                    ),
                  )
                  .painter!
              as SignalArtworkPainter;

      await show();
      await tester.pump(const Duration(milliseconds: 90));
      await tester.pump(const Duration(milliseconds: 90));
      expect(painter().bands.first, greaterThan(0));
      expect(painter().history, isNotEmpty);
      trackKey = 'second';
      await show();
      expect(painter().history, isEmpty);
      await tester.pump(const Duration(milliseconds: 90));
      final pausedBands = List<double>.of(painter().bands);
      final pausedHistory = painter().history;

      playing = false;
      await show();
      await tester.pump(const Duration(seconds: 2));
      expect(painter().bands, pausedBands);
      expect(painter().history, pausedHistory);

      playing = true;
      reduceMotion = true;
      await show();
      await tester.pump(const Duration(milliseconds: 300));
      expect(painter().bands.every((value) => value == .8), isTrue);
      expect(painter().peaks, painter().bands);
      expect(painter().history, isEmpty);
      expect(painter().kick, 0);
      spectrum.value = List<double>.filled(24, .45);
      await tester.pump();
      expect(painter().bands.every((value) => value == .45), isTrue);

      reduceMotion = false;
      await show();
      await tester.pump(const Duration(milliseconds: 90));
      tickerEnabled = false;
      await show();
      expect(painter().bands.every((value) => value == 0), isTrue);
      expect(painter().history, isEmpty);
      await tester.pump(const Duration(seconds: 1));
      expect(painter().bands.every((value) => value == 0), isTrue);
    },
  );

  for (final size in [
    const Size(320, 145),
    const Size(390, 220),
    const Size(900, 360),
  ]) {
    for (final brightness in Brightness.values) {
      testWidgets(
        'all shapes fit at ${size.width}x${size.height} in $brightness theme',
        (tester) async {
          final spectrum = ValueNotifier<List<double>>(
            List<double>.filled(24, .3),
          );
          addTearDown(spectrum.dispose);
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          for (final shape in SignalShape.values) {
            await tester.pumpWidget(
              MaterialApp(
                theme: ThemeData(
                  useMaterial3: true,
                  colorScheme: ColorScheme.fromSeed(
                    seedColor: Colors.cyan,
                    brightness: brightness,
                  ),
                ),
                home: SizedBox.expand(
                  child: SignalArtwork(
                    playing: true,
                    shape: shape,
                    spectrum: spectrum,
                  ),
                ),
              ),
            );
            await tester.pump(const Duration(milliseconds: 100));
            final painter =
                tester
                        .widget<CustomPaint>(
                          find.byWidgetPredicate(
                            (widget) =>
                                widget is CustomPaint &&
                                widget.painter is SignalArtworkPainter,
                          ),
                        )
                        .painter!
                    as SignalArtworkPainter;
            expect(painter.bands, hasLength(24));
            expect(tester.takeException(), isNull);
          }
        },
      );
    }
  }
}
