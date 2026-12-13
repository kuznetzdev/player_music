import 'package:cross_player/flowing_title.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('only a long playing title scrolls right and pulses', (
    tester,
  ) async {
    const long = 'A long title that cannot fit on one line';
    Future<void> show(
      String text, {
      bool playing = true,
      bool reduced = false,
    }) => tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(disableAnimations: reduced),
          child: Center(
            child: SizedBox(
              width: 175,
              child: FlowingTitle(
                text: text,
                style: const TextStyle(fontSize: 22),
                playing: playing,
              ),
            ),
          ),
        ),
      ),
    );
    final pulse = find.byIcon(Icons.graphic_eq_rounded);
    await show('Short');
    expect(pulse, findsNothing);
    await show(long);
    expect(pulse, findsOneWidget);
    final label = find.text(long).last;
    final x = tester.getTopLeft(label).dx;
    await tester.pump(const Duration(seconds: 1));
    expect(tester.getTopLeft(label).dx - x, closeTo(26, .1));
    await show(long, playing: false);
    expect(pulse, findsNothing);
    await show(long, reduced: true);
    expect(pulse, findsNothing);
    await tester.pumpAndSettle();
  });
}
