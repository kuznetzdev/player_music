import 'dart:async';

import 'package:cross_player/seek_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _host({
  required Duration position,
  required Future<void> Function(Duration) onSeek,
}) => MaterialApp(
  home: Scaffold(
    body: Center(
      child: SizedBox(
        width: 250,
        child: SeekBar(
          position: position,
          duration: const Duration(minutes: 1),
          onSeek: onSeek,
        ),
      ),
    ),
  ),
);

void main() {
  testWidgets('seek increases from left to right even in RTL layouts', (
    tester,
  ) async {
    final requests = <Duration>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Directionality(
            textDirection: TextDirection.rtl,
            child: SeekBar(
              position: const Duration(seconds: 30),
              duration: const Duration(minutes: 1),
              onSeek: (time) async => requests.add(time),
            ),
          ),
        ),
      ),
    );
    final rect = tester.getRect(find.byType(Slider));
    await tester.tapAt(Offset(rect.left + 25, rect.center.dy));
    await tester.pumpAndSettle();
    await tester.tapAt(Offset(rect.right - 25, rect.center.dy));
    await tester.pumpAndSettle();
    expect(requests, hasLength(2));
    expect(requests.first, lessThan(requests.last));
    expect(requests.first, lessThan(const Duration(seconds: 30)));
  });

  testWidgets('drag previews, commits once, and holds until seek completes', (
    tester,
  ) async {
    const initialPosition = Duration(seconds: 10);
    final requests = <Duration>[];
    final pending = Completer<void>();
    Future<void> onSeek(Duration time) {
      requests.add(time);
      return pending.future;
    }

    await tester.pumpWidget(_host(position: initialPosition, onSeek: onSeek));
    final slider = find.byType(Slider);
    final rect = tester.getRect(slider);
    final gesture = await tester.startGesture(rect.center);
    await gesture.moveBy(const Offset(45, 0));
    await tester.pump();
    final preview = tester.widget<Slider>(slider).value;
    expect(preview, greaterThan(.5));
    expect(requests, isEmpty);

    await gesture.up();
    await tester.pump();
    expect(requests, hasLength(1));
    final target = requests.single;
    expect(tester.widget<Slider>(slider).value, closeTo(preview, .001));

    pending.complete();
    await tester.pumpWidget(_host(position: target, onSeek: onSeek));
    expect(tester.widget<Slider>(slider).value, closeTo(preview, .001));
    await tester.pumpAndSettle();
  });

  testWidgets('focused slider seeks from arrow keys', (tester) async {
    const initialPosition = Duration(seconds: 10);
    final requests = <Duration>[];
    await tester.pumpWidget(
      _host(
        position: initialPosition,
        onSeek: (time) async => requests.add(time),
      ),
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    expect(requests, hasLength(1));
    expect(requests.single, greaterThan(initialPosition));
    await tester.pumpAndSettle();
  });
}
