import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'vortex_artwork.dart';

enum SignalShape { vortex, fold, orbit, prism, wave }

class SignalArtwork extends StatefulWidget {
  const SignalArtwork({
    super.key,
    required this.playing,
    this.level,
    this.shape = SignalShape.orbit,
    this.intensity = 0.65,
  });

  final bool playing;
  final ValueListenable<double>? level;
  final SignalShape shape;
  final double intensity;

  @override
  State<SignalArtwork> createState() => _SignalArtworkState();
}

class _SignalArtworkState extends State<SignalArtwork>
    with TickerProviderStateMixin {
  late final _audioMotion = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 170),
  );
  late final _travel = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2600),
  );
  late final _pulse = AnimationController(
    vsync: this,
    value: 1,
    duration: const Duration(milliseconds: 340),
  );
  late final _artworkMotion = Listenable.merge([_audioMotion, _travel, _pulse]);
  bool _reduceMotion = false;
  double _onsetEnvelope = 0;
  double _pulsePeak = 0;

  @override
  void initState() {
    super.initState();
    widget.level?.addListener(_levelChanged);
    _levelChanged();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    if (reduceMotion != _reduceMotion) {
      _reduceMotion = reduceMotion;
      if (_reduceMotion) {
        _audioMotion.value = 0;
        _travel.stop();
      }
    }
    _levelChanged();
  }

  @override
  void didUpdateWidget(covariant SignalArtwork oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.level != widget.level) {
      oldWidget.level?.removeListener(_levelChanged);
      widget.level?.addListener(_levelChanged);
    }
    if (widget.intensity <= 0) {
      _audioMotion.value = 0;
      _travel.stop();
    }
    if (oldWidget.shape != widget.shape) {
      _travel.stop();
      _pulse.value = 1;
      _onsetEnvelope = 0;
    }
    if (oldWidget.shape != widget.shape ||
        oldWidget.playing != widget.playing ||
        oldWidget.intensity != widget.intensity ||
        oldWidget.level != widget.level) {
      _levelChanged();
    }
  }

  void _levelChanged() {
    final value = widget.level?.value ?? 0;
    final raw = value.isFinite ? value.clamp(0.0, 1.0) : 0.0;
    final intensity = widget.intensity.clamp(0.0, 1.0);
    final motionEnabled = !_reduceMotion && widget.playing && intensity > 0;
    final active = motionEnabled && raw > .004;
    final target = active
        ? math.sqrt(raw) * intensity * (.45 + .55 * intensity)
        : 0.0;
    final vortex = widget.shape == SignalShape.vortex;
    final onset = active && raw > _onsetEnvelope * 1.28 + .018;
    _onsetEnvelope = active ? _onsetEnvelope + (raw - _onsetEnvelope) * .18 : 0;
    if (widget.shape == SignalShape.fold) {
      if (!motionEnabled) {
        if (_travel.isAnimating) _travel.stop();
      } else if (onset && !_travel.isAnimating) {
        _travel.value = 0;
        _travel.animateTo(
          1,
          duration: const Duration(milliseconds: 500),
          curve: Curves.easeOutCubic,
        );
      }
    } else {
      final traveling = motionEnabled && (!vortex || active);
      if (traveling && !_travel.isAnimating) {
        _travel.repeat(
          period: vortex ? const Duration(milliseconds: 1840) : null,
        );
      } else if (!traveling && _travel.isAnimating) {
        _travel.stop();
      }
    }
    if (vortex) {
      if (!motionEnabled && _pulse.value != 1) {
        _pulse.value = 1;
      } else if (onset && !_pulse.isAnimating) {
        _pulsePeak = math.sqrt(raw);
        _pulse.forward(from: 0);
      }
    }
    if ((_audioMotion.value - target).abs() < .001 &&
        !_audioMotion.isAnimating) {
      return;
    }
    _audioMotion.animateTo(
      target,
      duration: Duration(milliseconds: target > _audioMotion.value ? 100 : 190),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  void dispose() {
    widget.level?.removeListener(_levelChanged);
    _pulse.dispose();
    _travel.dispose();
    _audioMotion.dispose();
    super.dispose();
  }

  double get _accentStrength {
    if (widget.shape != SignalShape.vortex || !_pulse.isAnimating) return 0;
    final progress = _pulse.value;
    final attack = (progress / .13).clamp(0.0, 1.0);
    final decay = ((1 - progress) / .87).clamp(0.0, 1.0);
    return attack *
        decay *
        decay *
        _pulsePeak *
        widget.intensity.clamp(0.0, 1.0);
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final palette = SignalArtworkPalette(
      background: Color.lerp(
        colors.surface,
        colors.surfaceContainerHighest,
        .2,
      )!,
      primary: colors.primary,
      secondary: colors.secondary,
      accent: colors.tertiary,
      foreground: colors.onSurface,
    );
    return ExcludeSemantics(
      child: RepaintBoundary(
        child: Stack(
          fit: StackFit.expand,
          clipBehavior: Clip.hardEdge,
          children: [
            AnimatedBuilder(
              animation: _artworkMotion,
              builder: (context, _) => CustomPaint(
                painter: SignalArtworkPainter(
                  shape: widget.shape,
                  audioLevel: _audioMotion.value,
                  phase: _travel.value,
                  accentStrength: _accentStrength,
                  palette: palette,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

@immutable
class SignalArtworkPalette {
  const SignalArtworkPalette({
    required this.background,
    required this.primary,
    required this.secondary,
    required this.accent,
    required this.foreground,
  });

  final Color background;
  final Color primary;
  final Color secondary;
  final Color accent;
  final Color foreground;
}

class SignalArtworkPainter extends CustomPainter {
  const SignalArtworkPainter({
    required this.shape,
    required this.audioLevel,
    required this.phase,
    required this.palette,
    this.accentStrength = 0,
  });

  final SignalShape shape;
  final double audioLevel;
  final double phase;
  final double accentStrength;
  final SignalArtworkPalette palette;

  double get foldDepth => .1 + audioLevel.clamp(0.0, 1.0).toDouble() * .42;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final center = rect.center;
    final radius = math.min(size.height * .36, size.width * .22);
    final energy = audioLevel.clamp(0.0, 1.0);
    final primary = palette.primary;
    final secondary = palette.secondary;
    final accent = palette.accent;

    canvas.drawRect(rect, Paint()..color = palette.background);
    switch (shape) {
      case SignalShape.vortex:
        paintVortex(
          canvas,
          size,
          phase: phase,
          energy: energy,
          accentStrength: accentStrength,
          background: palette.background,
          primary: primary,
          secondary: secondary,
          accent: accent,
          foreground: palette.foreground,
        );
      case SignalShape.fold:
        _drawFold(canvas, size, center, phase, primary, secondary);
      case SignalShape.orbit:
        _drawFrame(canvas, size, center, radius, primary);
        _drawAura(canvas, center, radius, energy, accent, secondary);
        _drawOrbit(
          canvas,
          center,
          radius,
          energy,
          phase,
          primary,
          secondary,
          accent,
        );
      case SignalShape.prism:
        _drawFrame(canvas, size, center, radius, primary);
        _drawAura(canvas, center, radius, energy, accent, secondary);
        _drawPrism(
          canvas,
          center,
          radius,
          energy,
          phase,
          primary,
          secondary,
          accent,
        );
      case SignalShape.wave:
        _drawFrame(canvas, size, center, radius, primary);
        _drawAura(canvas, center, radius, energy, accent, secondary);
        _drawWave(
          canvas,
          center,
          radius,
          energy,
          phase,
          primary,
          secondary,
          accent,
        );
    }
  }

  void _drawFold(
    Canvas canvas,
    Size size,
    Offset center,
    double phase,
    Color primary,
    Color secondary,
  ) {
    final height = math.min(size.height * .72, size.width * 1.18);
    final width = math.min(height * .39, size.width * .3);
    final depth = width * foldDepth;
    final top = center.dy - height * .5;
    final bottom = center.dy + height * .5;
    final foldY = center.dy + height * (.3 * phase.clamp(0.0, 1.0) - .15);
    final topLeft = Offset(center.dx - width * .42, top + height * .035);
    final topRight = Offset(center.dx + width * .42, top - height * .035);
    final leftCrease = Offset(center.dx - width * .5, foldY - depth * .12);
    final rightCrease = Offset(
      center.dx + width * .5 + depth,
      foldY + depth * .12,
    );
    final bottomLeft = Offset(
      center.dx - width * .42 - depth * .5,
      bottom - height * .035,
    );
    final bottomRight = Offset(
      center.dx + width * .42 + depth * .18,
      bottom + height * .035,
    );
    final silhouette = Path()
      ..moveTo(topLeft.dx, topLeft.dy)
      ..lineTo(topRight.dx, topRight.dy)
      ..lineTo(rightCrease.dx, rightCrease.dy)
      ..lineTo(bottomRight.dx, bottomRight.dy)
      ..lineTo(bottomLeft.dx, bottomLeft.dy)
      ..lineTo(leftCrease.dx, leftCrease.dy)
      ..close();
    final upper = Path()
      ..moveTo(topLeft.dx, topLeft.dy)
      ..lineTo(topRight.dx, topRight.dy)
      ..lineTo(rightCrease.dx, rightCrease.dy)
      ..lineTo(leftCrease.dx, leftCrease.dy)
      ..close();
    final lower = Path()
      ..moveTo(leftCrease.dx, leftCrease.dy)
      ..lineTo(rightCrease.dx, rightCrease.dy)
      ..lineTo(bottomRight.dx, bottomRight.dy)
      ..lineTo(bottomLeft.dx, bottomLeft.dy)
      ..close();

    canvas.save();
    canvas.clipRect(Offset.zero & size);
    canvas.clipPath(silhouette);
    canvas.drawPath(
      upper,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color.lerp(primary, palette.foreground, .3)!,
            Color.lerp(primary, palette.background, .28)!,
          ],
        ).createShader(upper.getBounds()),
    );
    canvas.drawPath(
      lower,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
          colors: [
            Color.lerp(secondary, palette.foreground, .24)!,
            Color.lerp(secondary, palette.background, .46)!,
          ],
        ).createShader(lower.getBounds()),
    );

    final edge = Paint()
      ..color = palette.foreground.withValues(alpha: .48)
      ..strokeWidth = 1
      ..strokeJoin = StrokeJoin.bevel
      ..style = PaintingStyle.stroke;
    canvas.drawPath(silhouette, edge);
    canvas.drawLine(
      leftCrease,
      rightCrease,
      Paint()
        ..color = palette.background.withValues(alpha: .68)
        ..strokeWidth = 2.4
        ..strokeCap = StrokeCap.square,
    );
    canvas.drawLine(
      leftCrease.translate(0, -1),
      rightCrease.translate(0, -1),
      Paint()
        ..color = palette.foreground.withValues(alpha: .64)
        ..strokeWidth = 1
        ..strokeCap = StrokeCap.square,
    );
    canvas.drawLine(
      topLeft.translate(1, 0),
      leftCrease.translate(1, 0),
      Paint()
        ..color = palette.foreground.withValues(alpha: .36)
        ..strokeWidth = .8,
    );
    canvas.restore();
  }

  void _drawFrame(
    Canvas canvas,
    Size size,
    Offset center,
    double radius,
    Color color,
  ) {
    final faint = Paint()
      ..color = color.withValues(alpha: .09)
      ..strokeWidth = .7
      ..style = PaintingStyle.stroke;
    final edge = Paint()
      ..color = color.withValues(alpha: .22)
      ..strokeWidth = 1
      ..style = PaintingStyle.stroke;
    canvas.drawRect(Offset.zero & size, edge);
    final inset = math.min(13.0, size.shortestSide * .08);
    final corner = math.min(16.0, radius * .35);
    for (final x in [inset, size.width - inset]) {
      for (final y in [inset, size.height - inset]) {
        final dx = x < center.dx ? 1.0 : -1.0;
        final dy = y < center.dy ? 1.0 : -1.0;
        final path = Path()
          ..moveTo(x, y + dy * corner)
          ..lineTo(x, y)
          ..lineTo(x + dx * corner, y);
        canvas.drawPath(path, edge);
      }
    }
    for (var i = -1; i <= 1; i++) {
      final y = center.dy + i * radius * .72;
      final path = Path()
        ..moveTo(inset + radius * 1.3, y)
        ..lineTo(size.width - inset - radius * 1.3, y);
      canvas.drawPath(path, faint);
    }
    canvas.drawCircle(center, radius * 1.52, faint);
  }

  void _drawAura(
    Canvas canvas,
    Offset center,
    double radius,
    double energy,
    Color a,
    Color b,
  ) {
    final aura = Paint()
      ..shader = RadialGradient(
        colors: [
          a.withValues(alpha: .035 + energy * .16),
          b.withValues(alpha: .025 + energy * .07),
          Colors.transparent,
        ],
        stops: const [0, .52, 1],
      ).createShader(Rect.fromCircle(center: center, radius: radius * 1.8));
    canvas.drawCircle(center, radius * 1.8, aura);
  }

  void _drawOrbit(
    Canvas canvas,
    Offset center,
    double radius,
    double energy,
    double phase,
    Color primary,
    Color secondary,
    Color accent,
  ) {
    final sphereRadius = radius * (0.69 + energy * .13);
    final sphere = Paint()
      ..shader = RadialGradient(
        center: const Alignment(-.32, -.38),
        colors: [
          Color.lerp(Colors.white, accent, .42)!.withValues(alpha: .85),
          primary.withValues(alpha: .55),
          palette.background.withValues(alpha: .95),
        ],
        stops: const [0, .23, 1],
      ).createShader(Rect.fromCircle(center: center, radius: sphereRadius));
    canvas.drawCircle(center, sphereRadius, sphere);
    final outline = Paint()
      ..color = accent.withValues(alpha: .84)
      ..strokeWidth = 1.1
      ..style = PaintingStyle.stroke;
    canvas.drawCircle(center, sphereRadius, outline);

    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(-.24);
    final orbit = Path()
      ..addOval(
        Rect.fromCenter(
          center: Offset.zero,
          width: radius * (2.72 + energy * .34),
          height: radius * .82,
        ),
      );
    final orbitPaint = Paint()
      ..color = secondary.withValues(alpha: .8)
      ..strokeWidth = 1.15
      ..style = PaintingStyle.stroke;
    canvas.drawPath(orbit, orbitPaint);
    _drawTravelingLight(canvas, orbit, phase, energy, accent);
    canvas.restore();
  }

  void _drawPrism(
    Canvas canvas,
    Offset center,
    double radius,
    double energy,
    double phase,
    Color primary,
    Color secondary,
    Color accent,
  ) {
    Offset point(double x, double y, double phase) {
      final swell = 1 + energy * (.035 + .09 * math.sin(phase));
      return center + Offset(x * radius * swell, y * radius * swell);
    }

    final top = point(0, -1, .1);
    final left = point(-.72, -.22, 1.5);
    final right = point(.72, -.22, 2.9);
    final bottom = point(0, .92, 4.2);
    final waist = point(0, .03, 5.6);
    final outline = Path()
      ..moveTo(top.dx, top.dy)
      ..lineTo(right.dx, right.dy)
      ..lineTo(bottom.dx, bottom.dy)
      ..lineTo(left.dx, left.dy)
      ..close();
    final facets = [
      (top, left, waist, secondary.withValues(alpha: .48)),
      (top, waist, right, primary.withValues(alpha: .45)),
      (left, bottom, waist, primary.withValues(alpha: .24)),
      (waist, bottom, right, accent.withValues(alpha: .34)),
    ];
    for (final (a, b, c, color) in facets) {
      final facet = Path()
        ..moveTo(a.dx, a.dy)
        ..lineTo(b.dx, b.dy)
        ..lineTo(c.dx, c.dy)
        ..close();
      canvas.drawPath(facet, Paint()..color = color);
    }
    final stroke = Paint()
      ..color = accent.withValues(alpha: .9)
      ..strokeWidth = 1.15
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;
    canvas.drawPath(outline, stroke);
    _drawTravelingLight(canvas, outline, phase, energy, accent);
    final facetsPath = Path()
      ..moveTo(top.dx, top.dy)
      ..lineTo(waist.dx, waist.dy)
      ..lineTo(bottom.dx, bottom.dy)
      ..moveTo(left.dx, left.dy)
      ..lineTo(waist.dx, waist.dy)
      ..lineTo(right.dx, right.dy);
    canvas.drawPath(
      facetsPath,
      stroke..color = secondary.withValues(alpha: .78),
    );
    final highlight = Paint()
      ..color = Colors.white.withValues(alpha: .66)
      ..strokeWidth = 1.3
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    canvas.drawLine(top, Offset.lerp(top, left, .6)!, highlight);
    canvas.drawLine(top, Offset.lerp(top, right, .42)!, highlight);
    canvas.drawCircle(waist, 2 + energy * 2, Paint()..color = accent);
  }

  void _drawWave(
    Canvas canvas,
    Offset center,
    double radius,
    double energy,
    double phase,
    Color primary,
    Color secondary,
    Color accent,
  ) {
    final width = radius * (1.42 + energy * .15);
    final amplitude = radius * (.27 + energy * .28);
    final paths = <Path>[];
    for (var band = -1; band <= 1; band++) {
      final offsetY = band * radius * .25;
      final path = Path()..moveTo(center.dx - width, center.dy + offsetY);
      for (var step = 1; step <= 28; step++) {
        final x = -1 + 2 * step / 28;
        final envelope = math.sqrt(math.max(0, 1 - x * x));
        final y =
            math.sin(x * math.pi * (1.45 + energy * .15) + band * .68) *
            amplitude *
            envelope;
        path.lineTo(center.dx + x * width, center.dy + offsetY + y);
      }
      paths.add(path);
    }
    for (var i = 0; i < paths.length; i++) {
      final color = [secondary, primary, accent][i];
      canvas.drawPath(
        paths[i],
        Paint()
          ..color = color.withValues(alpha: .14)
          ..strokeWidth = radius * .19
          ..strokeCap = StrokeCap.round
          ..style = PaintingStyle.stroke,
      );
      canvas.drawPath(
        paths[i],
        Paint()
          ..color = color.withValues(alpha: i == 1 ? .95 : .74)
          ..strokeWidth = i == 1 ? 1.8 : 1.15
          ..strokeCap = StrokeCap.round
          ..style = PaintingStyle.stroke,
      );
    }
    _drawTravelingLight(canvas, paths[1], phase, energy, accent);
    final core = Paint()
      ..shader =
          LinearGradient(
            colors: [
              secondary.withValues(alpha: .3),
              accent.withValues(alpha: .72),
            ],
          ).createShader(
            Rect.fromCenter(
              center: center,
              width: width * 1.65,
              height: amplitude * 2,
            ),
          );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: center,
          width: width * 1.65,
          height: amplitude * .9,
        ),
        Radius.circular(amplitude),
      ),
      core,
    );
    final glint = Paint()
      ..color = palette.foreground.withValues(alpha: .72)
      ..strokeWidth = 1.1
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(
      Offset(center.dx - width * .2, center.dy),
      Offset(center.dx + width * .19, center.dy),
      glint,
    );
  }

  void _drawTravelingLight(
    Canvas canvas,
    Path path,
    double phase,
    double energy,
    Color color,
  ) {
    if (energy <= .004) return;
    final metric = path.computeMetrics().firstOrNull;
    if (metric == null || metric.length == 0) return;

    final length = metric.length;
    final trailLength = length * (.12 + energy * .08);
    final head =
        phase.clamp(0.0, 1.0) *
        (metric.isClosed ? length : length + trailLength);
    final start = head - trailLength;
    final trailPaint = Paint()
      ..color = color.withValues(alpha: .1 + energy * .68)
      ..strokeWidth = 1.2 + energy * 1.6
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    if (metric.isClosed && start < 0) {
      canvas.drawPath(metric.extractPath(0, head), trailPaint);
      canvas.drawPath(metric.extractPath(length + start, length), trailPaint);
    } else {
      canvas.drawPath(
        metric.extractPath(math.max(0, start), math.min(head, length)),
        trailPaint,
      );
    }

    final headOpacity = metric.isClosed
        ? 1.0
        : (math.min(head, length - head) / (length * .08)).clamp(0.0, 1.0);
    if (headOpacity == 0) return;
    final tangent = metric.getTangentForOffset(head);
    if (tangent == null) return;
    final point = tangent.position;
    canvas.drawCircle(
      point,
      2.2 + energy * 2.4,
      Paint()
        ..color = color.withValues(alpha: (.08 + energy * .26) * headOpacity),
    );
    canvas.drawCircle(
      point,
      1.2 + energy * 1.1,
      Paint()
        ..color = Colors.white.withValues(
          alpha: (.12 + energy * .82) * headOpacity,
        ),
    );
  }

  @override
  bool shouldRepaint(covariant SignalArtworkPainter oldDelegate) =>
      shape != oldDelegate.shape ||
      audioLevel != oldDelegate.audioLevel ||
      phase != oldDelegate.phase ||
      accentStrength != oldDelegate.accentStrength ||
      palette != oldDelegate.palette;
}
