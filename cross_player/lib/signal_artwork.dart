import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

enum SignalShape { spectrum, spectrogram, ring }

enum SignalTint {
  theme,
  lagoon,
  sunset,
  lilac,
  frost,
  citrus;

  SignalTint get next => values[(index + 1) % values.length];
}

const _historySize = 101;

class SignalArtwork extends StatefulWidget {
  const SignalArtwork({
    super.key,
    required this.playing,
    this.spectrum,
    this.trackKey,
    this.shape = SignalShape.spectrum,
    this.intensity = 0.65,
    this.tint = SignalTint.theme,
  });

  final bool playing;
  final ValueListenable<List<double>>? spectrum;
  final Object? trackKey;
  final SignalShape shape;
  final double intensity;
  final SignalTint tint;

  @override
  State<SignalArtwork> createState() => _SignalArtworkState();
}

class _SignalArtworkState extends State<SignalArtwork>
    with SingleTickerProviderStateMixin {
  static const _bandCount = 24;
  static const _samplePeriod = Duration(milliseconds: 40);
  late final _motion = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 1),
  )..addListener(_advance);
  final _bands = List<double>.filled(_bandCount, 0);
  final _peaks = List<double>.filled(_bandCount, 0);
  final _history = <List<double>>[];
  bool _reduceMotion = false;
  bool _tickerEnabled = true;
  double _kick = 0;
  double _lastLevel = 0;
  Duration? _lastElapsed;
  Duration _historyClock = Duration.zero;
  double _historyOffset = 0;

  @override
  void initState() {
    super.initState();
    widget.spectrum?.addListener(_spectrumChanged);
    _inputChanged();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduced = MediaQuery.disableAnimationsOf(context);
    final tickerEnabled = TickerMode.valuesOf(context).enabled;
    final changed = reduced != _reduceMotion || tickerEnabled != _tickerEnabled;
    _reduceMotion = reduced;
    _tickerEnabled = tickerEnabled;
    if (changed) _inputChanged();
  }

  @override
  void didUpdateWidget(covariant SignalArtwork oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.spectrum != widget.spectrum) {
      oldWidget.spectrum?.removeListener(_spectrumChanged);
      widget.spectrum?.addListener(_spectrumChanged);
    }
    if (oldWidget.trackKey != widget.trackKey) {
      _bands.fillRange(0, _bands.length, 0);
      _peaks.fillRange(0, _peaks.length, 0);
      _history.clear();
      _kick = 0;
      _lastLevel = 0;
      _historyClock = Duration.zero;
      _historyOffset = 0;
    }
    if (oldWidget.spectrum != widget.spectrum ||
        oldWidget.trackKey != widget.trackKey ||
        oldWidget.playing != widget.playing ||
        oldWidget.intensity != widget.intensity) {
      _inputChanged();
    }
  }

  List<double> _readSpectrum() {
    if (!widget.playing || !_tickerEnabled || widget.intensity <= 0) {
      return List<double>.filled(_bandCount, 0);
    }
    final input = widget.spectrum?.value ?? const <double>[];
    return List<double>.generate(_bandCount, (index) {
      if (index >= input.length) return 0;
      final value = input[index];
      return value.isFinite ? value.clamp(0.0, 1.0) : 0;
    }, growable: false);
  }

  void _spectrumChanged() {
    _inputChanged();
    if (_reduceMotion && mounted) setState(() {});
  }

  void _inputChanged() {
    final values = _readSpectrum();
    if (!_tickerEnabled) {
      _bands.fillRange(0, _bands.length, 0);
      _peaks.fillRange(0, _peaks.length, 0);
      _history.clear();
      _kick = 0;
      _historyClock = Duration.zero;
      _historyOffset = 0;
      _motion.stop();
      _lastElapsed = null;
      return;
    }
    if (!widget.playing) {
      _lastLevel = 0;
      _motion.stop();
      _lastElapsed = null;
      return;
    }
    if (widget.intensity <= 0) {
      _lastLevel = 0;
      _bands.fillRange(0, _bands.length, 0);
      _peaks.fillRange(0, _peaks.length, 0);
      _history.clear();
      _kick = 0;
      _historyClock = Duration.zero;
      _historyOffset = 0;
      _motion.stop();
      _lastElapsed = null;
      return;
    }
    if (_reduceMotion) {
      final intensity = widget.intensity.clamp(0.0, 1.0);
      for (var i = 0; i < _bandCount; i++) {
        _bands[i] = values[i] * intensity;
        _peaks[i] = _bands[i];
      }
      _history.clear();
      _historyClock = Duration.zero;
      _historyOffset = 0;
      _kick = 0;
      _lastLevel = 0;
      _motion.stop();
      _lastElapsed = null;
      return;
    }
    final bass = values.take(5).fold<double>(0, math.max);
    if (bass > _lastLevel * 1.65 + .08) {
      _kick = widget.intensity.clamp(0.0, 1.0);
    }
    _lastLevel = bass;
    if (values.any((value) => value > .003) ||
        _bands.any((value) => value > .003) ||
        _kick > .003) {
      if (!_motion.isAnimating) {
        _lastElapsed = null;
        _motion.repeat();
      }
    } else {
      _motion.stop();
      _lastElapsed = null;
    }
  }

  void _advance() {
    final elapsed = _motion.lastElapsedDuration ?? Duration.zero;
    final dt =
        (_lastElapsed == null
                ? .016
                : (elapsed - _lastElapsed!).inMicroseconds / 1000000)
            .clamp(0.0, .1);
    _lastElapsed = elapsed;
    final targets = _readSpectrum();
    final intensity = widget.intensity.clamp(0.0, 1.0);
    var moving = false;
    for (var i = 0; i < _bandCount; i++) {
      final target = targets[i] * intensity;
      final coefficient = target > _bands[i]
          ? 1 - math.exp(-dt * 24)
          : 1 - math.exp(-dt * 6);
      _bands[i] += (target - _bands[i]) * coefficient;
      _peaks[i] = math.max(_bands[i], _peaks[i] * math.exp(-dt * 2.3));
      if (_bands[i] > .003 || target > .003) moving = true;
      if (_peaks[i] > .003) moving = true;
    }
    final historyActive =
        widget.playing &&
        (_history.any((frame) => frame.any((value) => value > .003)) ||
            targets.any((value) => value > .003));
    if (historyActive) {
      _historyClock += Duration(microseconds: (dt * 1000000).round());
      while (_historyClock >= _samplePeriod) {
        _historyClock -= _samplePeriod;
        _history.insert(
          0,
          targets.map((value) => value * intensity).toList(growable: false),
        );
        if (_history.length > _historySize) _history.removeLast();
      }
      _historyOffset =
          _historyClock.inMicroseconds / _samplePeriod.inMicroseconds;
      moving = true;
    } else {
      _historyClock = Duration.zero;
      _historyOffset = 0;
    }
    _kick *= math.exp(-dt * 6);
    if (_kick > .003) moving = true;
    if (!moving) {
      _motion.stop();
      _lastElapsed = null;
    }
  }

  @override
  void dispose() {
    widget.spectrum?.removeListener(_spectrumChanged);
    _motion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final (primary, secondary, accent) = switch (widget.tint) {
      SignalTint.theme => (colors.primary, colors.secondary, colors.tertiary),
      SignalTint.lagoon => (
        const Color(0xff61ffcc),
        const Color(0xff45b6ff),
        const Color(0xff8b8cff),
      ),
      SignalTint.sunset => (
        const Color(0xffffce77),
        const Color(0xffff7581),
        const Color(0xffff86dc),
      ),
      SignalTint.lilac => (
        const Color(0xffefbaff),
        const Color(0xffab80ff),
        const Color(0xff80caff),
      ),
      SignalTint.frost => (
        const Color(0xfff5fcff),
        const Color(0xffaad7fa),
        const Color(0xff91a8ee),
      ),
      SignalTint.citrus => (
        const Color(0xffe2ff81),
        const Color(0xff60ef9b),
        const Color(0xff54dec4),
      ),
    };
    final palette = SignalArtworkPalette(
      background: Color.lerp(
        colors.surface,
        colors.surfaceContainerHighest,
        .2,
      )!,
      primary: primary,
      secondary: secondary,
      accent: accent,
      foreground: colors.onSurface,
    );
    return ExcludeSemantics(
      child: RepaintBoundary(
        child: AnimatedBuilder(
          animation: _motion,
          builder: (context, _) => CustomPaint(
            painter: SignalArtworkPainter(
              shape: widget.shape,
              idle:
                  (!widget.playing || widget.intensity <= 0) &&
                  !_bands.any((value) => value > 0),
              bands: List<double>.unmodifiable(_bands),
              peaks: List<double>.unmodifiable(_peaks),
              history: List<List<double>>.unmodifiable(_history),
              historyOffset: _historyOffset,
              kick: _kick,
              palette: palette,
            ),
            child: const SizedBox.expand(),
          ),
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
    this.idle = false,
    required this.bands,
    required this.peaks,
    required this.history,
    required this.historyOffset,
    required this.kick,
    required this.palette,
  });

  final SignalShape shape;
  final bool idle;
  final List<double> bands;
  final List<double> peaks;
  final List<List<double>> history;
  final double historyOffset;
  final double kick;
  final SignalArtworkPalette palette;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color.lerp(const Color(0xff101623), palette.primary, .09)!,
            const Color(0xff090d19),
            Color.lerp(const Color(0xff171322), palette.secondary, .12)!,
          ],
        ).createShader(rect),
    );
    if (idle && !rect.isEmpty) {
      final w = size.width;
      final h = size.height;
      final ink = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.25
        ..shader = LinearGradient(
          colors: [
            palette.primary.withValues(alpha: 0),
            palette.primary,
            palette.secondary,
            palette.accent.withValues(alpha: 0),
          ],
        ).createShader(rect);
      for (var i = 0; i < 16; i++) {
        final t = i / 15;
        final wave = Path()
          ..moveTo(0, h * .54)
          ..cubicTo(
            w * .23,
            h * (.53 - .4 * t),
            w * .32,
            h * (1.33 - .58 * t),
            w * .51,
            h * .48,
          )
          ..cubicTo(
            w * .70,
            h * (-.32 + .67 * t),
            w * .78,
            h * (.52 + .32 * t),
            w,
            h * .48,
          );
        canvas.drawPath(wave, ink);
      }
      return;
    }
    final low = bands.take(6).fold<double>(0, math.max) * .3;
    if (shape != SignalShape.spectrogram && low > .001) {
      canvas.drawRect(
        rect,
        Paint()
          ..shader = RadialGradient(
            center: const Alignment(-.45, -.35),
            radius: 1.15,
            colors: [
              palette.primary.withValues(alpha: low),
              Colors.transparent,
            ],
          ).createShader(rect),
      );
    }
    final usable = Rect.fromLTWH(
      size.width * .035,
      0,
      size.width * .93,
      size.height,
    );

    switch (shape) {
      case SignalShape.spectrum:
        _drawSpectrum(canvas, usable);
      case SignalShape.spectrogram:
        _drawRelief(canvas, rect);
      case SignalShape.ring:
        _drawOrbit(canvas, usable);
    }
  }

  Color _bandColor(int index, double value) {
    final base = Color.lerp(palette.secondary, palette.primary, index / 23)!;
    return Color.lerp(base, palette.accent, (value * .32).clamp(0.0, .32))!;
  }

  void _drawSpectrum(Canvas canvas, Rect area) {
    if (area.isEmpty || bands.isEmpty) return;
    final pitch = area.width / bands.length;
    final radius = math.min(pitch * .31, area.height * .025);
    final floor = area.top + area.height * .79;
    final range = area.height * .68;
    final gradient = LinearGradient(
      colors: [
        palette.primary,
        Color.lerp(palette.primary, palette.secondary, .5)!,
        palette.secondary,
        palette.accent,
      ],
    ).createShader(area);
    final bars = Paint()..shader = gradient;
    final cap = Paint()..color = const Color(0xffecfaff);
    final reflection = Paint()
      ..shader = gradient
      ..color = const Color(0x38ffffff);
    for (var i = 0; i < bands.length; i++) {
      final x = area.left + pitch * (i + .5);
      final level = math.sqrt(bands[i].clamp(0.0, 1.0));
      final height = range * level;
      final top = floor - height;
      final corners = Radius.circular(radius);
      canvas.drawRRect(
        RRect.fromLTRBR(
          x - radius,
          top - radius,
          x + radius,
          floor + radius,
          corners,
        ),
        bars,
      );
      if (height < 1) continue;
      canvas.drawRRect(
        RRect.fromLTRBR(
          x - radius,
          floor + radius + 3,
          x + radius,
          floor + radius + 3 + height * .17,
          corners,
        ),
        reflection,
      );
      final peak = i < peaks.length
          ? math.sqrt(peaks[i].clamp(0.0, 1.0))
          : level;
      if ((peak - level) * range > radius + 3) {
        final y = floor - range * peak;
        canvas.drawRRect(
          RRect.fromLTRBR(
            x - radius,
            y - 1,
            x + radius,
            y + 1,
            const Radius.circular(1),
          ),
          cap,
        );
      }
    }
  }

  // The front ridge is live. Older spectra recede over four seconds.
  void _drawRelief(Canvas canvas, Rect area) {
    if (area.isEmpty || bands.isEmpty) return;
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeJoin = StrokeJoin.round;
    final fill = Paint();
    for (var layer = 20; layer >= 0; layer--) {
      final age = layer * 5 - historyOffset;
      if (layer > 0 && age >= history.length) continue;
      final depth = layer / 20;
      final width = area.width * (.94 - .34 * depth);
      final left = area.center.dx - width / 2;
      final base = area.height * (.83 - .49 * depth);
      final scale = area.height * (.56 - .28 * depth);
      final pitch = width / (bands.length + 1);
      final a = layer == 0 ? bands : history[age.floor()];
      final b = layer == 0
          ? bands
          : history[math.min(age.ceil(), history.length - 1)];
      final mix = age - age.floor();
      final curve = Path()..moveTo(left, base);
      var x = left;
      var y = base;
      for (var i = 0; i < bands.length; i++) {
        final nextX = left + (i + 1) * pitch;
        final level = a[i] + (b[i] - a[i]) * mix;
        final nextY = base - math.sqrt(level) * scale;
        curve.quadraticBezierTo(x, y, (x + nextX) / 2, (y + nextY) / 2);
        x = nextX;
        y = nextY;
      }
      curve.quadraticBezierTo(x, y, left + width, base);
      final color = Color.lerp(palette.primary, palette.secondary, depth)!;
      final crest = layer == 0 ? Color.lerp(color, Colors.white, .32)! : color;
      final bounds = Rect.fromLTWH(left, base - scale, width, scale);
      fill.shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          crest.withValues(alpha: .32 * (1 - depth)),
          const Color(0xff0c1121).withValues(alpha: .82),
        ],
      ).createShader(bounds);
      canvas.drawPath(curve, fill);
      line
        ..strokeWidth = layer == 0 ? 2.2 : 1.35 - .6 * depth
        ..shader = LinearGradient(
          colors: [
            crest.withValues(alpha: 0),
            crest.withValues(alpha: 1 - .89 * depth),
            crest.withValues(alpha: 1 - .89 * depth),
            crest.withValues(alpha: 0),
          ],
          stops: const [0, .12, .88, 1],
        ).createShader(bounds);
      canvas.drawPath(curve, line);
    }
  }

  void _drawOrbit(Canvas canvas, Rect area) {
    final center = area.center;
    final maxRadius = math.min(area.width * .34, area.height * .43);
    final scale = 1 + kick.clamp(0.0, 1.0) * .045;
    final radius = maxRadius * .62 * scale;
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = palette.foreground.withValues(alpha: .14)
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1, maxRadius * .025),
    );
    for (var i = 0; i < 24; i++) {
      final value = i < bands.length ? bands[i].clamp(0.0, 1.0) : 0.0;
      final angle = -math.pi / 2 + i * math.pi * 2 / 24;
      final direction = Offset(math.cos(angle), math.sin(angle));
      final point = center + direction * radius;
      final length = maxRadius * (.04 + value * .34);
      final end = point + direction * length;
      final color = _bandColor(i, value);
      canvas.drawLine(
        point,
        end,
        Paint()
          ..color = color.withValues(alpha: .35 + value * .65)
          ..strokeWidth = math.max(1.4, maxRadius * .035)
          ..strokeCap = StrokeCap.round,
      );
      if (value > .58) {
        canvas.drawCircle(
          end,
          math.max(1, maxRadius * .025),
          Paint()..color = palette.foreground.withValues(alpha: value * .8),
        );
      }
    }
    canvas.drawCircle(
      center,
      maxRadius * .2 * scale,
      Paint()
        ..color = palette.background
        ..style = PaintingStyle.fill,
    );
    canvas.drawCircle(
      center,
      maxRadius * .2 * scale,
      Paint()
        ..color = palette.foreground.withValues(alpha: .2 + kick * .28)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1,
    );
  }

  @override
  bool shouldRepaint(covariant SignalArtworkPainter oldDelegate) =>
      idle != oldDelegate.idle ||
      shape != oldDelegate.shape ||
      !listEquals(bands, oldDelegate.bands) ||
      !listEquals(peaks, oldDelegate.peaks) ||
      !listEquals(history, oldDelegate.history) ||
      historyOffset != oldDelegate.historyOffset ||
      kick != oldDelegate.kick ||
      palette != oldDelegate.palette;
}
