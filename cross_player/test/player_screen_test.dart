import 'package:cross_player/main.dart';
import 'package:cross_player/signal_artwork.dart';
import 'package:cross_player/transport_controls.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('Narrow player allows changing the shape and turning pulse off', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 620));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(const WaveApp());

    SignalArtwork artwork() =>
        tester.widget<SignalArtwork>(find.byType(SignalArtwork));

    expect(artwork().shape, SignalShape.wave);
    await tester.tap(find.widgetWithText(TextButton, 'Визуализация'));
    await tester.pumpAndSettle();
    expect(find.byType(ChoiceChip), findsNWidgets(3));
    await tester.tap(find.widgetWithText(ChoiceChip, 'Призма'));
    await tester.pumpAndSettle();
    expect(artwork().shape, SignalShape.prism);
    await tester.tap(find.widgetWithText(ChoiceChip, 'Орбита'));
    await tester.pumpAndSettle();
    expect(artwork().shape, SignalShape.orbit);

    final pulse = find.byWidgetPredicate(
      (widget) => widget is Slider && widget.divisions == 20,
    );
    await tester.ensureVisible(pulse);
    await tester.drag(pulse, const Offset(-200, 0));
    await tester.pumpAndSettle();
    expect(artwork().intensity, 0);
    expect(find.text('0%'), findsOneWidget);
  });

  testWidgets('Narrow transport keeps shuffle and volume usable', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 620));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(const WaveApp());

    final shuffle = find.byTooltip('Перемешивание выключено');
    await tester.ensureVisible(shuffle);
    await tester.tap(shuffle);
    await tester.pumpAndSettle();
    expect(find.byTooltip('Перемешивание включено'), findsOneWidget);

    final volume = find.byKey(const ValueKey('volume-slider'));
    expect(volume, findsNothing);
    final volumeButton = find.byTooltip('Громкость');
    await tester.ensureVisible(volumeButton);
    await tester.tap(volumeButton);
    await tester.pumpAndSettle();
    expect(tester.getSize(volume).width, greaterThan(200));
    await tester.drag(volume, const Offset(-100, 0));
    await tester.pumpAndSettle();
    expect(volume, findsOneWidget);
    final transport = tester.widget<TransportControls>(
      find.byType(TransportControls),
    );
    expect(transport.volume, lessThan(1));
    expect(transport.shuffleEnabled, isTrue);
    await tester.tapAt(const Offset(8, 8));
    await tester.pumpAndSettle();
    expect(volume, findsNothing);
  });
}
