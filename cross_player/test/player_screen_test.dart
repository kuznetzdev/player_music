import 'dart:async';

import 'package:cross_player/app_updates.dart';
import 'package:cross_player/main.dart';
import 'package:cross_player/signal_artwork.dart';
import 'package:cross_player/transport_controls.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
    'slow library swipes change tabs once, vertical scrolling keeps selection',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 720));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(const WaveApp());
      await tester.tap(find.byTooltip('Мои папки'));
      await tester.pumpAndSettle();
      Future<void> drag(String label, Offset delta) async {
        await tester.timedDrag(
          find.text(label),
          delta,
          const Duration(milliseconds: 900),
        );
        await tester.pumpAndSettle();
      }

      await drag('Треки · 0', const Offset(120, 2));
      expect(find.text('Добавить папку'), findsNothing);
      await drag('Папки · 0', const Offset(-120, 1));
      expect(find.text('Добавить папку'), findsOneWidget);
      await drag('Треки · 0', const Offset(5, 90));
      expect(find.text('Добавить папку'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Library shortcut opens folders on a narrow phone', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 620));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(const WaveApp());
    await tester.tap(find.byTooltip('Мои папки'));
    await tester.pumpAndSettle();
    expect(find.text('Добавить папку').hitTestable(), findsOneWidget);
    await tester.tap(find.text('Треки · 0'));
    await tester.pumpAndSettle();
    expect(find.text('Добавить папку'), findsNothing);
  });

  testWidgets('An available update appears after launch and can be dismissed', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 620));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final update = Completer<AppUpdate?>();
    await tester.pumpWidget(WaveApp(loadUpdate: () => update.future));

    expect(find.text('Доступно обновление'), findsNothing);
    expect(find.text('Волна'), findsOneWidget);

    update.complete(
      AppUpdate(
        version: '1.6.1',
        size: 12,
        sha256:
            '0000000000000000000000000000000000000000000000000000000000000000',
        downloadUrl: Uri.parse(
          'https://github.com/kuznetzdev/player_music/releases/download/v1.6.1/Volna-1.6.1-Android-arm64.apk',
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Доступно обновление'), findsOneWidget);
    expect(find.text('Версия 1.6.1'), findsOneWidget);
    expect(find.text('Обновить'), findsOneWidget);

    await tester.tap(find.byTooltip('Скрыть до следующего запуска'));
    await tester.pumpAndSettle();
    expect(find.text('Доступно обновление'), findsNothing);
  });

  testWidgets('An empty startup check leaves the player unchanged', (
    tester,
  ) async {
    await tester.pumpWidget(WaveApp(loadUpdate: () async => null));
    await tester.pumpAndSettle();
    expect(find.text('Доступно обновление'), findsNothing);
    expect(find.text('Волна'), findsOneWidget);
  });

  testWidgets('Narrow player allows switching modes and turning motion off', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 620));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(const WaveApp());

    SignalArtwork artwork() =>
        tester.widget<SignalArtwork>(find.byType(SignalArtwork));

    final controls = find.byType(TransportControls);
    final controlsPosition = tester.getTopLeft(controls);
    expect(artwork().shape, SignalShape.spectrum);
    await tester.tap(find.byType(SignalArtwork));
    await tester.pump();
    expect(artwork().tint, SignalTint.lagoon);
    await tester.tap(find.byTooltip('Визуализация'));
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsOneWidget);
    expect(tester.getTopLeft(controls), controlsPosition);
    expect(find.byType(ChoiceChip), findsNWidgets(3));
    await tester.tap(find.widgetWithText(ChoiceChip, 'Рельеф'));
    await tester.pumpAndSettle();
    expect(artwork().shape, SignalShape.spectrogram);
    await tester.tap(find.widgetWithText(ChoiceChip, 'Кольцо'));
    await tester.pumpAndSettle();
    expect(artwork().shape, SignalShape.ring);
    expect(
      tester
          .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Кольцо'))
          .selected,
      isTrue,
    );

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
    await tester.binding.setSurfaceSize(const Size(390, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(const WaveApp());

    final shuffle = find.byTooltip('Перемешивание выключено');
    expect(tester.getSize(shuffle).shortestSide, greaterThanOrEqualTo(48));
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
    expect(
      tester.widget<VolumeButton>(find.byType(VolumeButton)).volume,
      lessThan(1),
    );
    expect(transport.shuffleEnabled, isTrue);
    await tester.tapAt(const Offset(8, 8));
    await tester.pumpAndSettle();
    expect(volume, findsNothing);
  });
}
