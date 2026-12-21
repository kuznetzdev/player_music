import 'package:flutter/material.dart';

class SeekBar extends StatefulWidget {
  const SeekBar({
    super.key,
    required this.position,
    required this.duration,
    required this.onSeek,
  });

  final Duration position;
  final Duration duration;
  final Future<void> Function(Duration) onSeek;

  @override
  State<SeekBar> createState() => _SeekBarState();
}

class _SeekBarState extends State<SeekBar> {
  static const _timeStyle = TextStyle(
    fontSize: 14,
    fontWeight: FontWeight.w500,
    fontFeatures: [FontFeature.tabularFigures()],
  );

  double? _preview;
  int _seekRevision = 0;

  Duration _timeAt(double value) =>
      Duration(milliseconds: (value * widget.duration.inMilliseconds).round());

  Future<void> _commit(double value) async {
    final revision = ++_seekRevision;
    setState(() => _preview = value);
    try {
      await widget.onSeek(_timeAt(value));
    } finally {
      if (mounted && revision == _seekRevision) {
        setState(() => _preview = null);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final timeStyle = _timeStyle.copyWith(color: colors.onSurfaceVariant);
    final durationMs = widget.duration.inMilliseconds;
    final enabled = durationMs > 0;
    final progress = enabled
        ? _preview ??
              widget.position.inMilliseconds.clamp(0, durationMs) / durationMs
        : 0.0;
    final elapsed = _format(_timeAt(progress));
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            label: 'Позиция воспроизведения',
            child: SliderTheme(
              data: SliderTheme.of(context).copyWith(
                trackHeight: 5,
                trackShape: const RoundedRectSliderTrackShape(),
                activeTrackColor: colors.primary,
                inactiveTrackColor: colors.surfaceContainerHighest,
                disabledActiveTrackColor: colors.outlineVariant,
                disabledInactiveTrackColor: colors.outlineVariant,
                thumbColor: colors.primary,
                disabledThumbColor: colors.outline,
                thumbShape: const RoundSliderThumbShape(
                  enabledThumbRadius: 7.5,
                  disabledThumbRadius: 5,
                ),
                overlayShape: const RoundSliderOverlayShape(overlayRadius: 18),
                valueIndicatorShape:
                    const RectangularSliderValueIndicatorShape(),
                valueIndicatorColor: colors.secondary,
                valueIndicatorTextStyle: timeStyle.copyWith(
                  color: colors.onSecondary,
                  fontWeight: FontWeight.w700,
                ),
              ),
              child: Slider(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                value: progress,
                label: elapsed,
                showValueIndicator: ShowValueIndicator.onDrag,
                overlayColor: WidgetStateProperty.resolveWith((states) {
                  return states.contains(WidgetState.focused)
                      ? colors.secondary.withValues(alpha: .80)
                      : colors.primary.withValues(alpha: .19);
                }),
                onChanged: enabled
                    ? (value) => setState(() => _preview = value)
                    : null,
                onChangeStart: enabled ? (_) => _seekRevision++ : null,
                onChangeEnd: enabled ? _commit : null,
                semanticFormatterCallback: (value) => _format(_timeAt(value)),
              ),
            ),
          ),
          const SizedBox(height: 2),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                elapsed,
                style: _preview == null
                    ? timeStyle
                    : timeStyle.copyWith(color: colors.primary),
              ),
              Text(_format(widget.duration), style: timeStyle),
            ],
          ),
        ],
      ),
    );
  }

  static String _format(Duration time) {
    final seconds = (time.inSeconds % 60).toString().padLeft(2, '0');
    if (time.inHours == 0) return '${time.inMinutes}:$seconds';
    final minutes = (time.inMinutes % 60).toString().padLeft(2, '0');
    return '${time.inHours}:$minutes:$seconds';
  }
}
