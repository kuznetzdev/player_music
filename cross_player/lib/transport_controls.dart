import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart' hide RepeatMode;

import 'player_controller.dart';

class TransportControls extends StatelessWidget {
  const TransportControls({
    super.key,
    required this.shortcuts,
    required this.playing,
    required this.onToggle,
    required this.onPrevious,
    required this.onNext,
    required this.repeat,
    required this.onRepeat,
    required this.shuffleEnabled,
    required this.onShuffle,
    required this.volume,
    required this.onVolumeChanged,
  });

  final bool shortcuts;
  final bool playing;
  final VoidCallback? onToggle;
  final VoidCallback? onPrevious;
  final VoidCallback? onNext;
  final RepeatMode repeat;
  final VoidCallback onRepeat;
  final bool shuffleEnabled;
  final VoidCallback onShuffle;
  final double volume;
  final ValueChanged<double> onVolumeChanged;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final keyStyle = IconButton.styleFrom(
      foregroundColor: colors.onSurfaceVariant,
      backgroundColor: Colors.transparent,
      disabledForegroundColor: colors.onSurfaceVariant.withValues(alpha: .48),
      disabledBackgroundColor: Colors.transparent,
      fixedSize: const Size.square(48),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      animationDuration: Duration.zero,
    ).copyWith(side: _focusOutline(colors.primary));
    final repeatStyle = keyStyle.copyWith(
      backgroundColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? colors.secondaryContainer
            : Colors.transparent,
      ),
      foregroundColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? colors.onSecondaryContainer
            : colors.onSurfaceVariant,
      ),
    );
    final shuffleStyle = repeatStyle;
    final repeatLabel = switch (repeat) {
      RepeatMode.off => 'Повтор выключен',
      RepeatMode.queue => 'Повтор очереди',
      RepeatMode.one => 'Повтор трека',
    };
    final playLabel = playing ? 'Пауза' : 'Воспроизвести';

    final normalizedVolume = volume.clamp(0.0, 1.0).toDouble();
    final volumePercent = (normalizedVolume * 100).round();
    final mediaWidth = MediaQuery.sizeOf(context).width;
    final popupWidth = mediaWidth - 28 < 320 ? mediaWidth - 28 : 320.0;

    final volumeButton = MenuAnchor(
      style: MenuStyle(
        backgroundColor: WidgetStatePropertyAll(colors.surfaceContainerHigh),
        padding: const WidgetStatePropertyAll(EdgeInsets.all(12)),
        shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        ),
      ),
      menuChildren: [
        SizedBox(
          width: popupWidth,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Громкость',
                      style: Theme.of(context).textTheme.labelLarge,
                    ),
                  ),
                  Text(
                    '$volumePercent%',
                    style: Theme.of(context).textTheme.labelLarge,
                  ),
                ],
              ),
              Semantics(
                label: 'Громкость',
                value: '$volumePercent%',
                child: Slider(
                  key: const ValueKey('volume-slider'),
                  value: normalizedVolume,
                  onChanged: onVolumeChanged,
                  semanticFormatterCallback: (value) =>
                      '${(value * 100).round()}%',
                  label: '$volumePercent%',
                ),
              ),
            ],
          ),
        ),
      ],
      builder: (context, controller, child) => IconButton(
        tooltip: 'Громкость',
        style: keyStyle,
        onPressed: () =>
            controller.isOpen ? controller.close() : controller.open(),
        icon: Icon(
          normalizedVolume == 0
              ? Icons.volume_off_rounded
              : normalizedVolume < .5
              ? Icons.volume_down_rounded
              : Icons.volume_up_rounded,
        ),
      ),
    );

    final playback = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          tooltip: shortcuts ? 'Предыдущий трек (Ctrl+←)' : 'Предыдущий трек',
          onPressed: onPrevious,
          style: keyStyle,
          icon: const Icon(Icons.skip_previous_rounded, size: 28),
        ),
        const SizedBox(width: 8),
        _PlayKey(
          label: shortcuts ? '$playLabel (Ctrl+Space)' : playLabel,
          playing: playing,
          onPressed: onToggle,
        ),
        const SizedBox(width: 8),
        IconButton(
          tooltip: shortcuts ? 'Следующий трек (Ctrl+→)' : 'Следующий трек',
          onPressed: onNext,
          style: keyStyle,
          icon: const Icon(Icons.skip_next_rounded, size: 28),
        ),
      ],
    );
    final secondary = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          tooltip: repeatLabel,
          isSelected: repeat != RepeatMode.off,
          style: repeatStyle,
          onPressed: onRepeat,
          icon: Icon(
            repeat == RepeatMode.one
                ? Icons.repeat_one_rounded
                : Icons.repeat_rounded,
          ),
        ),
        const SizedBox(width: 8),
        IconButton(
          tooltip: shuffleEnabled
              ? 'Перемешивание включено'
              : 'Перемешивание выключено',
          isSelected: shuffleEnabled,
          style: shuffleStyle,
          onPressed: onShuffle,
          icon: const Icon(Icons.shuffle_rounded),
        ),
        const SizedBox(width: 8),
        volumeButton,
      ],
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 520;
        final content = compact
            ? Column(
                mainAxisSize: MainAxisSize.min,
                children: [playback, const SizedBox(height: 8), secondary],
              )
            : Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [playback, const SizedBox(width: 24), secondary],
              );
        return DecoratedBox(
          decoration: ShapeDecoration(
            color: colors.surfaceContainerLow,
            shape: BeveledRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: BorderSide(color: colors.outlineVariant),
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 8),
            child: Center(child: content),
          ),
        );
      },
    );
  }
}

class _PlayKey extends StatefulWidget {
  const _PlayKey({
    required this.label,
    required this.playing,
    required this.onPressed,
  });

  final String label;
  final bool playing;
  final VoidCallback? onPressed;

  @override
  State<_PlayKey> createState() => _PlayKeyState();
}

class _PlayKeyState extends State<_PlayKey>
    with SingleTickerProviderStateMixin {
  static const _responseCurve = Cubic(.23, 1, .32, 1);

  late final _glyph = AnimationController(vsync: this, value: _glyphTarget);
  bool _reduceMotion = false;
  int? _pressedPointer;

  double get _glyphTarget => widget.playing ? 1 : 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = MediaQuery.disableAnimationsOf(context);
    if (_reduceMotion) _glyph.value = _glyphTarget;
  }

  @override
  void didUpdateWidget(_PlayKey oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.onPressed == null) _pressedPointer = null;
    if (widget.playing == oldWidget.playing) return;
    if (_reduceMotion) {
      _glyph.value = _glyphTarget;
    } else {
      _glyph.animateTo(
        _glyphTarget,
        duration: Duration(milliseconds: widget.playing ? 170 : 110),
        curve: _responseCurve,
      );
    }
  }

  @override
  void dispose() {
    _glyph.dispose();
    super.dispose();
  }

  void _press(PointerDownEvent event) {
    if (_pressedPointer != null || (event.buttons & kPrimaryButton) == 0) {
      return;
    }
    setState(() => _pressedPointer = event.pointer);
  }

  void _release(PointerEvent event) {
    if (event.pointer != _pressedPointer) return;
    setState(() => _pressedPointer = null);
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Listener(
      onPointerDown: _reduceMotion || widget.onPressed == null ? null : _press,
      onPointerUp: _release,
      onPointerCancel: _release,
      child: TweenAnimationBuilder<double>(
        tween: Tween(end: !_reduceMotion && _pressedPointer != null ? .97 : 1),
        duration: _reduceMotion
            ? Duration.zero
            : const Duration(milliseconds: 110),
        curve: _responseCurve,
        builder: (context, scale, child) => Transform.scale(
          scale: scale,
          transformHitTests: false,
          child: child,
        ),
        child: Tooltip(
          message: widget.label,
          child: SizedBox(
            width: 64,
            height: 64,
            child: FilledButton(
              onPressed: widget.onPressed,
              style: FilledButton.styleFrom(
                disabledBackgroundColor: colors.surfaceContainerHigh,
                disabledForegroundColor: colors.onSurfaceVariant,
                shape: BeveledRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
                padding: EdgeInsets.zero,
                animationDuration: Duration.zero,
              ).copyWith(side: _focusOutline(colors.onPrimary)),
              child: AnimatedIcon(
                icon: AnimatedIcons.play_pause,
                progress: _glyph,
                size: 32,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

WidgetStateProperty<BorderSide> _focusOutline(Color color) =>
    WidgetStateProperty.resolveWith(
      (states) => states.contains(WidgetState.focused)
          ? BorderSide(color: color, width: 2)
          : BorderSide.none,
    );
