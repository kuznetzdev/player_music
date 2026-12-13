import 'dart:math' as math;
import 'dart:typed_data' as typed;
import 'dart:ui' as ui;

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
    with TickerProviderStateMixin {
  late final _tint = AnimationController(
    vsync: this,
    value: 1,
    duration: const Duration(milliseconds: 380),
  );
  late final _relief = _ReliefMesh();
  double _handoff = 1;
  SignalArtworkPalette? _startPalette;
  SignalArtworkPalette? _shownPalette;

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
    if (reduced && _tint.isAnimating) _tint.value = 1;
    if (reduced || !tickerEnabled) _handoff = 1;
    if (changed) _inputChanged();
  }

  @override
  void didUpdateWidget(covariant SignalArtwork oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.tint != widget.tint && !_reduceMotion && _tickerEnabled) {
      _startPalette = _shownPalette;
      _tint.forward(from: 0);
    }
    if (oldWidget.spectrum != widget.spectrum) {
      oldWidget.spectrum?.removeListener(_spectrumChanged);
      widget.spectrum?.addListener(_spectrumChanged);
    }
    if (oldWidget.trackKey != widget.trackKey) {
      final blend =
          oldWidget.trackKey != null &&
          widget.playing &&
          _tickerEnabled &&
          !_reduceMotion &&
          widget.intensity > 0;
      _handoff = 1;
      if (!blend) {
        _bands.fillRange(0, _bands.length, 0);
        _peaks.fillRange(0, _peaks.length, 0);
      } else if (widget.shape == SignalShape.spectrogram) {
        _relief.capture();
        _handoff = 0;
      }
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
    if (!widget.playing && widget.intensity > 0) {
      _lastLevel = 0;
      _motion.stop();
      _lastElapsed = null;
      return;
    }
    if (widget.intensity <= 0) {
      _handoff = 1;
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
    if (_handoff < 1 ||
        values.any((value) => value > .003) ||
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
    final attack = 1 - math.exp(-dt * 18);
    final release = 1 - math.exp(-dt * 5);
    final decay = math.exp(-dt * 2.3);
    _handoff = math.min(1, _handoff + dt / .34);
    var moving = _handoff < 1;
    for (var i = 0; i < _bandCount; i++) {
      final target = targets[i] * intensity;
      final coefficient = target > _bands[i] ? attack : release;
      _bands[i] += (target - _bands[i]) * coefficient;
      _peaks[i] = math.max(_bands[i], _peaks[i] * decay);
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
    _tint.dispose();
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
          animation: Listenable.merge([_motion, _tint]),
          builder: (context, _) {
            final start = _startPalette;
            final current = start == null || _tint.isCompleted
                ? palette
                : start.blend(
                    palette,
                    Curves.easeInOutCubic.transform(_tint.value),
                  );
            _shownPalette = current;
            return CustomPaint(
              painter: SignalArtworkPainter._(
                relief: widget.shape == SignalShape.spectrogram
                    ? _relief
                    : null,
                shape: widget.shape,
                handoff: Curves.easeInOutCubic.transform(_handoff),
                idle:
                    (!widget.playing || widget.intensity <= 0) &&
                    !_bands.any((value) => value > 0),
                bands: List<double>.unmodifiable(_bands),
                peaks: List<double>.unmodifiable(_peaks),
                history: List<List<double>>.unmodifiable(_history),
                historyOffset: _historyOffset,
                kick: _kick,
                palette: current,
              ),
              child: const SizedBox.expand(),
            );
          },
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

  SignalArtworkPalette blend(SignalArtworkPalette target, double t) =>
      SignalArtworkPalette(
        background: target.background,
        primary: Color.lerp(primary, target.primary, t)!,
        secondary: Color.lerp(secondary, target.secondary, t)!,
        accent: Color.lerp(accent, target.accent, t)!,
        foreground: target.foreground,
      );
}

class SignalArtworkPainter extends CustomPainter {
  const SignalArtworkPainter._({
    required this._relief,
    required this.handoff,
    required this.shape,
    required this.idle,
    required this.bands,
    required this.peaks,
    required this.history,
    required this.historyOffset,
    required this.kick,
    required this.palette,
  });

  final SignalShape shape;
  final _ReliefMesh? _relief;
  final double handoff;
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
    if (idle && shape != SignalShape.spectrogram && !rect.isEmpty) {
      for (var i = 0; i < 12; i++) {
        final t = i / 11;
        _ribbon(
          canvas,
          rect,
          Color.lerp(palette.primary, palette.secondary, t)!,
          1.2,
          (u) {
            final envelope = math.sin(math.pi * u);
            return size.height *
                (.5 +
                    envelope *
                        (.23 * math.sin(2 * math.pi * u + t * 1.5) +
                            .19 * (t - .5)));
          },
        );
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
        if (!size.isEmpty && bands.isNotEmpty) {
          _relief!.draw(canvas, size, palette, _ridgeLevels, handoff);
        }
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
    final bars = Paint();
    final cap = Paint()..color = const Color(0xffecfaff);
    final reflection = Paint();
    for (var i = 0; i < bands.length; i++) {
      final x = area.left + pitch * (i + .5);
      final level = math.sqrt(bands[i].clamp(0.0, 1.0));
      final color = _bandColor(i, level);
      bars.color = color;
      reflection.color = color.withValues(alpha: .22);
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

  // A bounded strip avoids tessellating many overlapping stroked paths.
  void _ribbon(
    Canvas canvas,
    Rect area,
    Color color,
    double thickness,
    double Function(double) height,
  ) {
    const steps = 120;
    final points = typed.Float32List((steps + 1) * 4);
    final colors = typed.Int32List((steps + 1) * 2);
    for (var i = 0; i <= steps; i++) {
      final u = i / steps;
      final y = height(u);
      points[4 * i] = points[4 * i + 2] = area.left + u * area.width;
      points[4 * i + 1] = y - thickness / 2;
      points[4 * i + 3] = y + thickness / 2;
      final fade = math.min(1.0, math.min(u, 1 - u) * 9);
      colors[2 * i] = colors[2 * i + 1] = color
          .withValues(alpha: color.a * fade)
          .toARGB32();
    }
    final strip = ui.Vertices.raw(
      ui.VertexMode.triangleStrip,
      points,
      colors: colors,
    );
    canvas.drawVertices(strip, BlendMode.dst, Paint());
    strip.dispose();
  }

  // Each ridge samples a wider time window as it moves into the distance.
  List<double> _ridgeLevels(int layer) {
    final levels = List<double>.filled(bands.length, 0);
    if (layer == 0) {
      levels.setAll(0, bands);
    } else {
      final age = layer * 15 - historyOffset;
      final radius = 2 + layer;
      var total = 0.0;
      for (var offset = -radius; offset <= radius; offset++) {
        final sample = age + offset;
        final index = sample.floor();
        final f = sample - index;
        final weight = (radius + 1 - offset.abs()).toDouble();
        total += weight;
        if (index >= history.length) continue;
        final a = history[index];
        final b = history[math.min(index + 1, history.length - 1)];
        for (var i = 0; i < levels.length; i++) {
          levels[i] += weight * (a[i] + (b[i] - a[i]) * f);
        }
      }
      for (var i = 0; i < levels.length; i++) {
        levels[i] /= total;
      }
    }
    // Mix nearby frequencies before interpolation so a single tone has shoulders.
    double sample(int i) => levels[i.clamp(0, levels.length - 1).toInt()];
    return List.generate(levels.length, (i) {
      final energy =
          (sample(i - 2) +
              4 * sample(i - 1) +
              6 * sample(i) +
              4 * sample(i + 1) +
              sample(i + 2)) /
          16;
      return math.sqrt(energy);
    }, growable: false);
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
      handoff != oldDelegate.handoff ||
      idle != oldDelegate.idle ||
      shape != oldDelegate.shape ||
      !listEquals(bands, oldDelegate.bands) ||
      !listEquals(peaks, oldDelegate.peaks) ||
      !listEquals(history, oldDelegate.history) ||
      historyOffset != oldDelegate.historyOffset ||
      kick != oldDelegate.kick ||
      palette != oldDelegate.palette;
}

// Each column has six vertices, from the top of the rim down to the base.
// Keep the geometry and gradients between frames. Only heights follow the FFT.
class _ReliefMesh {
  static const steps = 96;
  static const layers = 7;
  static const rows = 6;
  static const columns = (steps + 1) * layers;
  final points = typed.Float32List(columns * rows * 2);
  final colors = typed.Int32List(columns * rows);
  final indices = typed.Uint16List(layers * steps * (rows - 1) * 6);
  final baseline = typed.Float32List(columns);
  final amplitude = typed.Float32List(columns);
  (Color, Color, Color)? _colors;
  Size? _size;
  final _previous = typed.Float32List(columns);

  void capture() {
    final size = _size;
    if (size == null) return;
    for (var col = 0; col < columns; col++) {
      final k = col * rows * 2;
      _previous[col] = (points[k + 3] + points[k + 5]) / (2 * size.height);
    }
  }

  _ReliefMesh() {
    var cursor = 0;
    for (var col = 0; col < columns; col++) {
      if (col % (steps + 1) == steps) continue;
      for (var row = 0; row < rows - 1; row++) {
        final v = col * rows + row;
        indices[cursor++] = v;
        indices[cursor++] = v + rows;
        indices[cursor++] = v + 1;
        indices[cursor++] = v + 1;
        indices[cursor++] = v + rows;
        indices[cursor++] = v + rows + 1;
      }
    }
  }

  void prepare(Size size, SignalArtworkPalette palette) {
    final key = (palette.primary, palette.secondary, palette.accent);
    if (_colors == key && _size == size) return;
    _colors = key;
    _size = size;
    for (var plan = 0; plan < layers; plan++) {
      final layer = layers - 1 - plan;
      final depth = layer / (layers - 1);
      final color = Color.lerp(palette.primary, palette.secondary, depth)!;
      final far = Color.lerp(palette.secondary, palette.accent, depth)!;
      final floor = Color.lerp(const Color(0xff090d19), color, .035)!;
      for (var i = 0; i <= steps; i++) {
        final col = plan * (steps + 1) + i;
        final u = i / steps;
        final envelope = math.sin(math.pi * u);
        final slope = .075 * math.sin(math.pi * (2.7 * u - 1.45 * depth));
        baseline[col] = size.height * (.84 - .4 * depth - envelope * slope);
        amplitude[col] = size.height * (.45 - .18 * depth) * envelope;
        final ink = Color.lerp(color, far, u)!;
        final edge = layer == 0 ? Color.lerp(ink, Colors.white, .36)! : ink;
        final fade = math.min(1.0, math.min(u, 1 - u) * 6) * (1 - .65 * depth);
        final body = Color.lerp(floor, ink, (.36 - .19 * depth) * envelope)!;
        final k = col * rows;
        for (var j = 0; j < rows; j++) {
          points[2 * (k + j)] = size.width * u;
        }
        points[2 * (k + rows) - 1] = size.height;
        colors[k] = edge.withValues(alpha: 0).toARGB32();
        colors[k + 1] = colors[k + 2] = Color.lerp(
          body,
          edge,
          fade,
        )!.toARGB32();
        colors[k + 3] = Color.lerp(body, edge, .24 * fade)!.toARGB32();
        colors[k + 4] = body.toARGB32();
        colors[k + 5] = floor.toARGB32();
      }
    }
  }

  void draw(
    Canvas canvas,
    Size size,
    SignalArtworkPalette palette,
    List<double> Function(int) levelsAt,
    double handoff,
  ) {
    prepare(size, palette);
    for (var plan = 0; plan < layers; plan++) {
      final layer = layers - 1 - plan;
      final levels = levelsAt(layer);
      final half = layer == 0 ? .68 : .38 - .04 * layer;
      for (var i = 0; i <= steps; i++) {
        final x = i * (levels.length - 1) / steps;
        final j = x.floor();
        final f = x - j;
        final prev = levels[math.max(0, j - 1)];
        final next = levels[math.min(levels.length - 1, j + 1)];
        final energy =
            .5 * (1 - f) * (1 - f) * prev +
            (.5 + f - f * f) * levels[j] +
            .5 * f * f * next;
        final col = plan * (steps + 1) + i;
        final target = baseline[col] - amplitude[col] * energy;
        final y = handoff == 1
            ? target
            : target * handoff + _previous[col] * size.height * (1 - handoff);
        final k = col * rows * 2;
        points[k + 1] = y - half - .75;
        points[k + 3] = y - half;
        points[k + 5] = y + half;
        points[k + 7] = y + half + .75;
        points[k + 9] = y + size.height * .11;
      }
    }
    final mesh = ui.Vertices.raw(
      ui.VertexMode.triangles,
      points,
      colors: colors,
      indices: indices,
    );
    canvas.drawVertices(mesh, BlendMode.dst, Paint());
    mesh.dispose();
  }
}
