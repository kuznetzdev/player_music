import 'package:flutter/material.dart';

import 'player_controller.dart';
import 'signal_artwork.dart';
import 'track_metadata.dart';
import 'view_options.dart';

class PlaybackArt extends StatelessWidget {
  const PlaybackArt({
    super.key,
    required this.player,
    required this.options,
    required this.metadata,
    this.settings,
  });
  final PlayerController player;
  final ViewOptions options;
  final TrackMetadata metadata;
  final VoidCallback? settings;

  Future<void> _expand(BuildContext context) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (context) => Scaffold(
          backgroundColor: Colors.black,
          body: _DownSwipeDismiss(
            onDismiss: () => Navigator.pop(context),
            child: ListenableBuilder(
              listenable: Listenable.merge([player, options]),
              builder: (context, _) => PlaybackArt(
                player: player,
                options: options,
                metadata: const TrackMetadata(),
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final full = settings == null;
    final art = metadata.artwork;
    final colors = Theme.of(context).colorScheme;
    final reduced = MediaQuery.disableAnimationsOf(context);
    final active =
        TickerMode.valuesOf(context).enabled &&
        options.motion &&
        options.intensity > 0 &&
        !reduced;
    Widget signal() => SignalArtwork(
      playing: player.isPlaying,
      spectrum: active ? player.audioSpectrum : null,
      trackKey: player.currentTrack?.path,
      shape: options.shape,
      tint: options.tint,
      intensity: options.motion ? options.intensity : 0,
    );
    Widget control(String label, IconData icon, VoidCallback action) =>
        IconButton.filledTonal(
          tooltip: label,
          style: IconButton.styleFrom(
            backgroundColor: colors.surface.withValues(alpha: .87),
            foregroundColor: colors.onSurface,
            minimumSize: const Size.square(48),
          ),
          onPressed: action,
          icon: Icon(icon, size: 21),
        );
    final showCover = !full && options.cover && art != null;
    return Semantics(
      label: showCover ? null : 'Сменить цвет визуализации',
      child: PlayerSwipe.tracks(
        player: player,
        child: GestureDetector(
          onTap: showCover
              ? null
              : () => options.change(() => options.tint = options.tint.next),
          behavior: HitTestBehavior.opaque,
          child: Stack(
            fit: StackFit.expand,
            children: [
              AnimatedSwitcher(
                duration: reduced
                    ? Duration.zero
                    : const Duration(milliseconds: 340),
                switchInCurve: Curves.easeInOutCubic,
                switchOutCurve: Curves.easeInOutCubic,
                transitionBuilder: (child, animation) => FadeTransition(
                  opacity: animation,
                  child: ScaleTransition(
                    scale: Tween(begin: 1.025, end: 1.0).animate(animation),
                    child: child,
                  ),
                ),
                layoutBuilder: (current, old) => Stack(
                  fit: StackFit.expand,
                  children: [if (old.isNotEmpty) old.last, ?current],
                ),
                child: showCover
                    ? ColoredBox(
                        key: ObjectKey(art),
                        color: colors.surfaceContainerLow,
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            Opacity(
                              opacity: .22,
                              child: Image.memory(
                                art,
                                fit: BoxFit.cover,
                                cacheWidth: 24,
                                errorBuilder: (_, _, _) =>
                                    const SizedBox.shrink(),
                              ),
                            ),
                            Image.memory(
                              art,
                              fit: BoxFit.contain,
                              cacheWidth: 900,
                              errorBuilder: (_, _, _) => signal(),
                            ),
                          ],
                        ),
                      )
                    : signal(),
              ),
              if (full)
                SafeArea(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Stack(
                      children: [
                        Align(
                          alignment: Alignment.topRight,
                          child: control(
                            'Закрыть',
                            Icons.fullscreen_exit_rounded,
                            () => Navigator.pop(context),
                          ),
                        ),
                        if (player.currentTrack != null)
                          Align(
                            alignment: Alignment.bottomCenter,
                            child: control(
                              player.isPlaying ? 'Пауза' : 'Воспроизвести',
                              player.isPlaying
                                  ? Icons.pause_rounded
                                  : Icons.play_arrow_rounded,
                              player.togglePlayback,
                            ),
                          ),
                      ],
                    ),
                  ),
                )
              else ...[
                Positioned(
                  left: 10,
                  bottom: 10,
                  child: control(
                    'На весь экран',
                    Icons.fullscreen_rounded,
                    () => _expand(context),
                  ),
                ),
                Positioned(
                  right: 10,
                  bottom: 10,
                  child: control('Визуализация', Icons.tune_rounded, settings!),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _DownSwipeDismiss extends StatefulWidget {
  const _DownSwipeDismiss({required this.onDismiss, required this.child});
  final VoidCallback onDismiss;
  final Widget child;

  @override
  State<_DownSwipeDismiss> createState() => _DownSwipeDismissState();
}

class _DownSwipeDismissState extends State<_DownSwipeDismiss> {
  double _distance = 0;

  @override
  Widget build(BuildContext context) => GestureDetector(
    onVerticalDragStart: (_) => _distance = 0,
    onVerticalDragUpdate: (event) => _distance += event.delta.dy,
    onVerticalDragEnd: (event) {
      if (_distance >= 64 ||
          (_distance >= 16 && (event.primaryVelocity ?? 0) > 180)) {
        widget.onDismiss();
      }
    },
    child: widget.child,
  );
}

class PlayerSwipe extends StatefulWidget {
  const PlayerSwipe({
    super.key,
    required this.onSwipe,
    required this.child,
    this.previewDrag = false,
  });

  factory PlayerSwipe.tracks({
    required PlayerController player,
    required Widget child,
  }) {
    return PlayerSwipe(
      previewDrag: true,
      onSwipe: (left) {
        if (left && player.hasNext) player.next();
        if (!left && player.hasPrevious) player.previous();
      },
      child: child,
    );
  }

  final ValueChanged<bool> onSwipe;
  final Widget child;
  final bool previewDrag;

  @override
  State<PlayerSwipe> createState() => _PlayerSwipeState();
}

class _PlayerSwipeState extends State<PlayerSwipe> {
  double _distance = 0;
  bool _dragging = false;

  void _finish(DragEndDetails event) {
    final speed = event.primaryVelocity ?? 0;
    final distance = _distance;
    _reset();
    if (distance.abs() < 48 &&
        (distance.abs() < 16 || speed.abs() < 180 || distance * speed <= 0)) {
      return;
    }
    widget.onSwipe(distance < 0);
  }

  void _reset() {
    if (widget.previewDrag) setState(() => _dragging = false);
    _distance = 0;
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onHorizontalDragStart: (_) {
      _distance = 0;
      if (widget.previewDrag) setState(() => _dragging = true);
    },
    onHorizontalDragUpdate: (details) {
      if (widget.previewDrag) {
        setState(() => _distance += details.delta.dx);
      } else {
        _distance += details.delta.dx;
      }
    },
    onHorizontalDragEnd: _finish,
    onHorizontalDragCancel: _reset,
    child: widget.previewDrag
        ? ClipRect(
            child: AnimatedContainer(
              duration: _dragging || MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 180),
              curve: Curves.easeOutCubic,
              transform: Matrix4.translationValues(
                _dragging ? _distance.clamp(-64.0, 64.0) * .45 : 0,
                0,
                0,
              ),
              child: widget.child,
            ),
          )
        : widget.child,
  );
}
