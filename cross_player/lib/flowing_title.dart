import 'dart:math' as math;

import 'package:flutter/material.dart';

class FlowingTitle extends StatelessWidget {
  const FlowingTitle({
    super.key,
    required this.text,
    required this.style,
    required this.playing,
  });
  final String text;
  final TextStyle style;
  final bool playing;

  @override
  Widget build(BuildContext context) {
    final active =
        playing &&
        !MediaQuery.disableAnimationsOf(context) &&
        TickerMode.valuesOf(context).enabled &&
        ModalRoute.isCurrentOf(context) != false;
    return LayoutBuilder(
      builder: (context, bounds) {
        final label = Text(
          text,
          style: style,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        );
        if (!bounds.hasBoundedWidth || bounds.maxWidth < 48) return label;
        if (!active) {
          return Row(
            children: [
              Icon(
                Icons.graphic_eq_rounded,
                size: 18,
                color: Theme.of(context).colorScheme.primary,
              ),
              const SizedBox(width: 6),
              Expanded(child: label),
            ],
          );
        }
        final painter = TextPainter(
          text: TextSpan(
            text: text,
            style: DefaultTextStyle.of(context).style.merge(style),
          ),
          textScaler: MediaQuery.textScalerOf(context),
          textDirection: Directionality.of(context),
        )..layout();
        final width = painter.width.ceilToDouble();
        final height = painter.height.ceilToDouble();
        painter.dispose();
        final scroll = width > bounds.maxWidth - 24;
        return _Loop(
          key: ValueKey((text, width, scroll)),
          width: scroll ? width : 0,
          height: height,
          label: Text(text, style: style, maxLines: 1, softWrap: false),
        );
      },
    );
  }
}

class _Loop extends StatefulWidget {
  const _Loop({
    super.key,
    required this.width,
    required this.height,
    required this.label,
  });
  final double width;
  final double height;
  final Text label;
  @override
  State<_Loop> createState() => _LoopState();
}

class _LoopState extends State<_Loop> with SingleTickerProviderStateMixin {
  late final double pitch = widget.width + 40;
  late final controller = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: (pitch * 1000 / 26).round()),
  )..repeat();

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.primary;
    return RepaintBoundary(
      child: SizedBox(
        height: widget.height,
        child: Row(
          children: [
            AnimatedBuilder(
              animation: controller,
              builder: (context, child) => Opacity(
                opacity:
                    .65 +
                    .35 *
                        math.cos(
                          controller.value * math.pi * 2 * (pitch / 52).round(),
                        ),
                child: child,
              ),
              child: Icon(Icons.graphic_eq_rounded, size: 18, color: color),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: widget.width == 0
                  ? widget.label
                  : ClipRect(
                      child: OverflowBox(
                        alignment: Alignment.centerLeft,
                        minWidth: 2 * pitch,
                        maxWidth: 2 * pitch,
                        child: AnimatedBuilder(
                          animation: controller,
                          builder: (context, child) => Transform.translate(
                            offset: Offset((controller.value - 1) * pitch, 0),
                            child: child,
                          ),
                          child: Row(
                            textDirection: TextDirection.ltr,
                            children: [
                              for (var i = 0; i < 2; i++)
                                SizedBox(
                                  width: pitch,
                                  child: Align(
                                    alignment: Alignment.centerLeft,
                                    child: ExcludeSemantics(
                                      excluding: i == 0,
                                      child: widget.label,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
