import 'package:cross_player/equalizer_panel.dart';
import 'package:cross_player/player_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('Presets update the five controls and allow manual tuning', (
    tester,
  ) async {
    final player = PlayerController();
    addTearDown(player.dispose);
    await tester.binding.setSurfaceSize(const Size(360, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: EqualizerPanel(player: player)),
      ),
    );

    final techno = find.widgetWithText(ChoiceChip, 'Техно');
    final house = find.widgetWithText(ChoiceChip, 'Хаус');
    await tester.tap(techno);
    await tester.pumpAndSettle();
    expect(tester.widget<ChoiceChip>(techno).selected, isTrue);
    expect(tester.widgetList<Slider>(find.byType(Slider)).map((s) => s.value), [
      5,
      3,
      0,
      2,
      4,
    ]);

    await tester.tap(house);
    await tester.pumpAndSettle();
    expect(tester.widget<ChoiceChip>(house).selected, isTrue);
    expect(player.equalizerGains, [4, 2, -1, 2, 3]);

    await tester.drag(find.byType(Slider).first, const Offset(-60, 0));
    await tester.pumpAndSettle();
    expect(tester.widget<ChoiceChip>(house).selected, isFalse);
    expect(player.equalizerGains.first, lessThan(4));
    expect(player.equalizerGains.skip(1), [2, -1, 2, 3]);
  });
}
