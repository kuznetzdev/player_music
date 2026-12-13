import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

enum SignalShape { spectrum, spectrogram, ring }

const _historySize = 18;

class SignalArtwork extends StatefulWidget {
  const SignalArtwork({
    super.key,
    required this.playing,
    this.spectrum,
    this.trackKey,
    this.shape = SignalShape.spectrum,
    this.intensity = 0.65,
  });

  final bool playing;
  final ValueListenable<List<double>>? spectrum;
  final Object? trackKey;
  final SignalShape shape;
  final double intensity;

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
          : 1 - math.exp(-dt * 3.2);
      _bands[i] += (target - _bands[i]) * coefficient;
      _peaks[i] = math.max(_bands[i], _peaks[i] * math.exp(-dt * 1.35));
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
        child: AnimatedBuilder(
          animation: _motion,
          builder: (context, _) => CustomPaint(
            painter: SignalArtworkPainter(
              shape: widget.shape,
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
    required this.bands,
    required this.peaks,
    required this.history,
    required this.historyOffset,
    required this.kick,
    required this.palette,
  });

  final SignalShape shape;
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
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xff111827), Color(0xff090d19), Color(0xff171322)],
        ).createShader(rect),
    );
    final low = bands.take(6).fold<double>(0, math.max) * .3;
    if (low > .001) {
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
        _drawWaterfall(canvas, usable);
      case SignalShape.ring:
        _drawOrbit(canvas, usable);
    }
  }

  Color _bandColor(int index, double value) {
    final base = Color.lerp(palette.secondary, palette.primary, index / 23)!;
    return Color.lerp(base, palette.accent, (value * .32).clamp(0.0, .32))!;
  }

  void _drawSpectrum(Canvas canvas, Rect area) {
    if (area.isEmpty) return;
    // The signed width turns the surface over itself at each fold. Frequency
    // bands displace the center line without changing the silhouette at rest.
    const segments = 48;
    const strips = 14;
    final points = List<List<Offset>>.generate(strips + 1, (_) => []);
    for (var i = 0; i <= segments; i++) {
      final t = i / segments;
      final band = math.min((t * 23).round(), bands.length - 1);
      final level = band < 0 ? 0.0 : bands[band].clamp(0.0, 1.0);
      final envelope = math.sin(math.pi * t);
      final x = area.left + area.width * t;
      final center =
          area.center.dy +
          area.height *
              (.20 * math.sin(t * math.pi * 2 - .55) -
                  .10 * (t - .5) -
                  level * .055 * envelope);
      final width =
          area.height *
          (.16 + .035 * envelope + kick * .012) *
          math.cos(t * math.pi * 2.15 - .45);
      for (var j = 0; j <= strips; j++) {
        final across = j / strips * 2 - 1;
        points[j].add(Offset(x, center + width * across));
      }
    }

    for (var j = 0; j < strips; j++) {
      final path = Path()..moveTo(points[j][0].dx, points[j][0].dy);
      for (var i = 1; i <= segments; i++) {
        path.lineTo(points[j][i].dx, points[j][i].dy);
      }
      for (var i = segments; i >= 0; i--) {
        path.lineTo(points[j + 1][i].dx, points[j + 1][i].dy);
      }
      path.close();
      final edge = (j / (strips - 1) - .5).abs() * 2;
      final shade = .28 + .72 * math.pow(1 - edge, .55).toDouble();
      Color shaded(Color color) =>
          Color.lerp(const Color(0xff171a30), color, shade)!;
      canvas.drawPath(
        path,
        Paint()
          ..shader = LinearGradient(
            colors: [
              shaded(const Color(0xff98e6d0)),
              shaded(const Color(0xff4e827f)),
              shaded(const Color(0xffe0d3ff)),
              shaded(const Color(0xff8c6b9d)),
              shaded(const Color(0xffffc6cb)),
              shaded(const Color(0xffaa8ab8)),
              shaded(const Color(0xffa0e6d5)),
            ],
            stops: const [0, .16, .32, .49, .65, .81, 1],
          ).createShader(area),
      );
    }

    // Fine, continuous specular lines give the folds a satin finish.
    for (final j in [2, 5, 9, 12]) {
      final path = Path()..moveTo(points[j][0].dx, points[j][0].dy);
      for (var i = 1; i <= segments; i++) {
        path.lineTo(points[j][i].dx, points[j][i].dy);
      }
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = j == 5 ? 1.1 : .55
          ..color = const Color(0xfff3fffa)
              .withValues(alpha: j == 5 ? .32 : .14),
      );
    }
  }

  void _drawWaterfall(Canvas canvas, Rect area) {
    final rows = history.isEmpty ? <List<double>>[bands] : history;
    final gap = (area.width * .008).clamp(1.5, 4.0);
    final cellWidth = (area.width - gap * 23) / 24;
    final rowPitch = area.height * .72 / _historySize;
    final rowGap = math.min(2.0, rowPitch * .22);
    final rowHeight = rowPitch - rowGap;
    final originY = area.top + area.height * .08;
    canvas.save();
    canvas.clipRect(area);
    for (var row = 0; row < rows.length; row++) {
      final values = rows[row];
      final ageAlpha = 1 - row / (rows.length + 1);
      for (var i = 0; i < 24; i++) {
        final value = i < values.length ? values[i].clamp(0.0, 1.0) : 0.0;
        final height = rowHeight * (.16 + value * .84);
        final x = area.left + i * (cellWidth + gap);
        final y =
            originY + (row + historyOffset) * rowPitch + (rowHeight - height);
        final color = _bandColor(
          i,
          value,
        ).withValues(alpha: (.14 + value * .78) * ageAlpha);
        canvas.drawRect(
          Rect.fromLTWH(x, y, cellWidth, height),
          Paint()..color = color,
        );
        if (row == 0 && value > .6) {
          canvas.drawLine(
            Offset(x, y),
            Offset(x + cellWidth, y),
            Paint()..color = palette.foreground.withValues(alpha: value * .55),
          );
        }
      }
    }
    canvas.restore();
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
      shape != oldDelegate.shape ||
      !listEquals(bands, oldDelegate.bands) ||
      !listEquals(peaks, oldDelegate.peaks) ||
      !listEquals(history, oldDelegate.history) ||
      historyOffset != oldDelegate.historyOffset ||
      kick != oldDelegate.kick ||
      palette != oldDelegate.palette;
}
