import 'dart:math' as math;

import 'package:flutter/material.dart';

const double _tau = math.pi * 2;

void paintVortex(
  Canvas canvas,
  Size size, {
  required double phase,
  required double energy,
  required double accentStrength,
  required Color background,
  required Color primary,
  required Color secondary,
  required Color accent,
  required Color foreground,
}) {
  if (size.width <= 0 || size.height <= 0) return;

  final time = (phase.isFinite ? phase : 0.0).clamp(0.0, 1.0) * _tau;
  final pulse = (energy.isFinite ? energy : 0.0).clamp(0.0, 1.0);
  final onset = (accentStrength.isFinite ? accentStrength : 0.0).clamp(
    0.0,
    1.0,
  );
  final shortestSide = math.min(size.width, size.height);
  final center = Offset(size.width * .51, size.height * .46);
  final radiusX = math.min(size.width * .44, size.height * 1.0);
  final radiusY = math.min(size.height * .50, size.width * .22);
  final thickness = shortestSide * (.105 + onset * .04 + pulse * .014);
  final lightBackground = background.computeLuminance() > .48;

  canvas.save();
  canvas.clipRect(Offset.zero & size);

  final coreWash = Rect.fromCenter(
    center: center,
    width: radiusX * 1.75,
    height: radiusY * 1.8,
  );
  canvas.drawOval(
    coreWash,
    Paint()
      ..shader = RadialGradient(
        colors: [
          Color.lerp(
            background,
            lightBackground ? primary : const Color(0xFF050811),
            lightBackground ? .14 : .64,
          )!,
          Color.lerp(
            background,
            lightBackground ? secondary : const Color(0xFF080D18),
            lightBackground ? .08 : .4,
          )!,
          background.withAlpha(0),
        ],
        stops: const [0, .56, 1],
      ).createShader(coreWash),
  );

  final ribbons = [
    (
      turn: -.18,
      sweep: 5.18,
      radius: .68,
      width: 1.08,
      lightness: .08,
      color: primary,
    ),
    (
      turn: 2.08,
      sweep: 5.42,
      radius: .9,
      width: .9,
      lightness: .2,
      color: secondary,
    ),
    (
      turn: 4.22,
      sweep: 4.92,
      radius: .77,
      width: 1.0,
      lightness: .14,
      color: accent,
    ),
  ];

  for (final ribbon in ribbons) {
    final path = _ribbonPath(
      center: center,
      size: size,
      radiusX: radiusX * ribbon.radius,
      radiusY: radiusY * ribbon.radius,
      thickness: thickness * ribbon.width,
      turn: ribbon.turn,
      sweep: ribbon.sweep,
      time: time,
      onset: onset,
    );
    final bounds = path.getBounds();
    final base = ribbon.color;
    final bright = Color.lerp(
      base,
      foreground,
      (lightBackground ? .34 : .2) + ribbon.lightness + onset * .08,
    )!;
    final deep = Color.lerp(
      base,
      background,
      lightBackground ? .12 : .38 - ribbon.lightness * .4,
    )!;

    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = thickness * .075
        ..strokeJoin = StrokeJoin.round
        ..color = background.withAlpha(70),
    );
    canvas.drawPath(
      path,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [bright, base, deep, base, bright],
          stops: const [0, .22, .5, .77, 1],
        ).createShader(bounds),
    );
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1, shortestSide * .005)
        ..strokeJoin = StrokeJoin.round
        ..color = Color.lerp(bright, accent, onset * .25)!.withAlpha(90),
    );
  }

  canvas.restore();
}

Path _ribbonPath({
  required Offset center,
  required Size size,
  required double radiusX,
  required double radiusY,
  required double thickness,
  required double turn,
  required double sweep,
  required double time,
  required double onset,
}) {
  const steps = 112;
  final spine = <Offset>[];
  final outer = <Offset>[];
  final inner = <Offset>[];

  for (var i = 0; i < steps; i++) {
    final t = i / (steps - 1);
    final angle = turn + sweep * t + time;
    final radial =
        .94 +
        .11 * math.sin(_tau * t + time + turn) +
        .07 * math.cos(_tau * 2 * t - time * 2 + turn) +
        onset * .1 * math.sin(_tau * t + time * 2);
    final twist = onset * .22 * math.sin(_tau * t + time * 2 + turn);
    final x = math.cos(angle + twist) + math.sin(angle) * .16;
    final y = math.sin(angle + twist) - math.cos(angle) * .12;
    spine.add(
      Offset(
        center.dx + radiusX * radial * x,
        center.dy + radiusY * radial * y + size.height * (.1 * (t - .5)),
      ),
    );
  }

  for (var i = 0; i < steps; i++) {
    final previous = spine[i == 0 ? 0 : i - 1];
    final next = spine[i == steps - 1 ? steps - 1 : i + 1];
    final tangent = next - previous;
    final tangentLength = math.sqrt(
      tangent.dx * tangent.dx + tangent.dy * tangent.dy,
    );
    final normalX = -tangent.dy / tangentLength;
    final normalY = tangent.dx / tangentLength;
    final t = i / (steps - 1);
    final taper = math.pow(math.sin(math.pi * t), .72).toDouble();
    final angle = turn + sweep * t + time;
    final width =
        thickness *
        (.025 + .975 * taper) *
        (.8 + .2 * math.sin(angle * 2 - time + turn));
    final point = spine[i];
    outer.add(Offset(point.dx + normalX * width, point.dy + normalY * width));
    inner.add(Offset(point.dx - normalX * width, point.dy - normalY * width));
  }

  final path = Path()..moveTo(outer.first.dx, outer.first.dy);
  for (final point in outer.skip(1)) {
    path.lineTo(point.dx, point.dy);
  }
  for (final point in inner.reversed) {
    path.lineTo(point.dx, point.dy);
  }
  return path..close();
}
