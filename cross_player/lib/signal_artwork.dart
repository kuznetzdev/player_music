import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

enum SignalShape { orbit, prism, wave }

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
  late final _accent = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 380),
  );
  late final _artworkMotion = Listenable.merge([
    _audioMotion,
    _travel,
    _accent,
  ]);
  bool _reduceMotion = false;
  double _onsetEnvelope = 0;
  double _accentPeak = 0;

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
      _accent.value = 0;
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
    final onset = active && raw > _onsetEnvelope * 1.28 + .018;
    _onsetEnvelope = active ? _onsetEnvelope + (raw - _onsetEnvelope) * .18 : 0;
    if (active && !_travel.isAnimating) {
      _travel.repeat();
    } else if (!active && _travel.isAnimating) {
      _travel.stop();
    }
    if (!active) {
      _accent.stop();
      _accent.value = 0;
    } else if (onset && !_accent.isAnimating) {
      _accentPeak = math.sqrt(raw) * intensity;
      _accent.forward(from: 0);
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
    _accent.dispose();
    _travel.dispose();
    _audioMotion.dispose();
    super.dispose();
  }

  double get _accentStrength {
    if (!_accent.isAnimating) return 0;
    final progress = _accent.value;
    final attack = (progress / .12).clamp(0.0, 1.0);
    final decay = ((1 - progress) / .88).clamp(0.0, 1.0);
    return _accentPeak * attack * decay * decay;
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
      case SignalShape.orbit:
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
    final breath = 1 + energy * .06 + accentStrength * .035;
    final rotation =
        (phase * math.pi * 2) + math.sin(phase * math.pi * 2) * .12;
    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(rotation);
    final outer = Path()
      ..addOval(
        Rect.fromCenter(
          center: Offset.zero,
          width: radius * 2.5 * breath,
          height: radius * .92 * breath,
        ),
      );
    final inner = Path()
      ..addOval(
        Rect.fromCenter(
          center: Offset.zero,
          width: radius * 1.82 * breath,
          height: radius * .66 * breath,
        ),
      );
    canvas.drawPath(
      outer,
      Paint()
        ..color = secondary.withValues(alpha: .52)
        ..strokeWidth = 1
        ..style = PaintingStyle.stroke,
    );
    canvas.save();
    canvas.rotate(-.48);
    canvas.drawPath(
      inner,
      Paint()
        ..color = primary.withValues(alpha: .66)
        ..strokeWidth = .85
        ..style = PaintingStyle.stroke,
    );
    _drawTravelingLight(
      canvas,
      inner,
      phase,
      energy + accentStrength * .5,
      accent,
    );
    canvas.restore();
    final recordRadius = radius * (.3 + energy * .025 + accentStrength * .03);
    canvas.drawCircle(
      Offset.zero,
      recordRadius,
      Paint()
        ..shader =
            RadialGradient(
              colors: [
                Color.lerp(
                  palette.foreground,
                  accent,
                  .28,
                )!.withValues(alpha: .82),
                primary.withValues(alpha: .46),
                palette.background.withValues(alpha: .94),
              ],
            ).createShader(
              Rect.fromCircle(center: Offset.zero, radius: recordRadius),
            ),
    );
    final grooves = Paint()
      ..color = accent.withValues(alpha: .42)
      ..strokeWidth = .75
      ..style = PaintingStyle.stroke;
    canvas.drawCircle(Offset.zero, recordRadius * .72, grooves);
    canvas.drawCircle(Offset.zero, recordRadius, grooves);
    canvas.save();
    canvas.rotate(phase * math.pi * 2.4);
    canvas.drawLine(
      Offset(recordRadius * .48, -recordRadius * .08),
      Offset(recordRadius * .82, -recordRadius * .2),
      Paint()
        ..color = palette.foreground.withValues(alpha: .76)
        ..strokeWidth = 1.1
        ..strokeCap = StrokeCap.round,
    );
    canvas.restore();
    canvas.drawCircle(
      Offset.zero,
      1.8 + accentStrength * 1.1,
      Paint()..color = palette.foreground.withValues(alpha: .75),
    );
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
    final beat = accentStrength.clamp(0.0, 1.0);
    final breath = 1 + energy * .06 + beat * .025;
    final drift = math.sin(phase * math.pi * 2);
    final separation = radius * (.035 + beat * .12);
    final plates = <(Offset, List<Offset>, Color)>[
      (
        Offset(-separation * .12, -separation * .35),
        [
          const Offset(0, -1),
          const Offset(.61, -.22),
          const Offset(.02, .12),
          const Offset(-.57, -.22),
        ],
        secondary,
      ),
      (
        Offset(-separation * .48 - radius * .035 * drift, separation * .16),
        [
          const Offset(-.57, -.22),
          const Offset(.02, .12),
          const Offset(.04, .96),
          const Offset(-.76, .4),
        ],
        primary,
      ),
      (
        Offset(separation * .5 + radius * .035 * drift, separation * .14),
        [
          const Offset(.61, -.22),
          const Offset(.02, .12),
          const Offset(.04, .96),
          const Offset(.77, .4),
        ],
        accent,
      ),
    ];
    final silhouettes = Path();
    for (final (offset, vertices, color) in plates) {
      final points = vertices
          .map(
            (p) =>
                center +
                Offset(p.dx * radius * breath, p.dy * radius * breath) +
                offset,
          )
          .toList();
      final face = Path()..moveTo(points.first.dx, points.first.dy);
      for (final point in points.skip(1)) {
        face.lineTo(point.dx, point.dy);
      }
      face.close();
      silhouettes.addPath(face, Offset.zero);
      final bounds = face.getBounds();
      canvas.drawPath(
        face,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              color.withValues(alpha: .34),
              color.withValues(alpha: .09),
              palette.foreground.withValues(alpha: .025),
            ],
            stops: const [0, .55, 1],
          ).createShader(bounds),
      );
      canvas.drawPath(
        face,
        Paint()
          ..color = palette.foreground.withValues(alpha: .44)
          ..strokeWidth = .8
          ..style = PaintingStyle.stroke,
      );
    }
    canvas.save();
    canvas.clipPath(silhouettes);
    final bounds = silhouettes.getBounds();
    final sweepX = bounds.left - bounds.width * .7 + phase * bounds.width * 2.4;
    final shimmer = Paint()
      ..shader =
          LinearGradient(
            colors: [
              Colors.transparent,
              accent.withValues(alpha: .24 + beat * .5),
              palette.foreground.withValues(alpha: .26 + beat * .4),
              Colors.transparent,
            ],
            stops: const [0, .42, .5, 1],
          ).createShader(
            Rect.fromLTWH(
              sweepX - radius * .28,
              bounds.top,
              radius * .56,
              bounds.height,
            ),
          );
    canvas.drawRect(bounds, shimmer);
    canvas.restore();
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
    final width = math.min(center.dx - 12, radius * 2.2);
    final amplitude =
        math.min(radius * .38, center.dy * .72) *
        (1 + energy * .22 + accentStrength * .14);
    final travel = phase * math.pi * 2;
    final crestX = -1 + (phase * 2 % 2);
    for (var band = 0; band < 3; band++) {
      final offsetY = (band - 1) * radius * .22;
      final path = Path();
      for (var i = 0; i <= 64; i++) {
        final x = -1 + 2 * i / 64;
        final envelope = .24 + .76 * math.pow(math.sin(math.pi * i / 64), .65);
        final y =
            math.sin(x * math.pi * 1.65 - travel + band * .72) *
            amplitude *
            envelope;
        final distance = (x - crestX).abs();
        final crest = accentStrength * math.exp(-distance * distance / .035);
        final point = Offset(
          center.dx + x * width,
          center.dy + offsetY + y * (1 + crest * .85),
        );
        if (i == 0) {
          path.moveTo(point.dx, point.dy);
        } else {
          path.lineTo(point.dx, point.dy);
        }
      }
      final color = [secondary, primary, accent][band];
      canvas.drawPath(
        path,
        Paint()
          ..color = color.withValues(alpha: .16)
          ..strokeWidth = 4.2
          ..strokeCap = StrokeCap.round
          ..style = PaintingStyle.stroke,
      );
      canvas.drawPath(
        path,
        Paint()
          ..color = color.withValues(alpha: band == 1 ? .88 : .64)
          ..strokeWidth =
              (band == 1 ? 1.35 : .95) + accentStrength * (band == 1 ? .8 : .25)
          ..strokeCap = StrokeCap.round
          ..style = PaintingStyle.stroke,
      );
    }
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
