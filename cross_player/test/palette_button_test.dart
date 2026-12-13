import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cross_player/palette_button.dart';
import 'package:cross_player/player_themes.dart';

void main() {
  testWidgets('palette panel selects a theme', (tester) async {
    PlayerPalette? selected;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PaletteButton(
            palette: PlayerPalette.neon,
            onSelected: (value) => selected = value,
          ),
        ),
      ),
    );
    await tester.tap(find.byTooltip('Цветовая тема'));
    await tester.pumpAndSettle();
    expect(find.text('Неон'), findsOneWidget);
    await tester.tap(find.text('Слива'));
    await tester.pumpAndSettle();
    expect(selected, PlayerPalette.plum);
  });

  test('offers five light and five dark palettes plus system', () {
    final explicit = PlayerPalette.values.where(
      (p) => p != PlayerPalette.system,
    );
    expect(
      explicit.where((p) => p.theme.brightness == Brightness.light).length,
      5,
    );
    expect(
      explicit.where((p) => p.theme.brightness == Brightness.dark).length,
      5,
    );
  });
}
