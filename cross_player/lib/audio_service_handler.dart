import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import 'player_controller.dart';

class SoLoudAudioHandler extends BaseAudioHandler
    with QueueHandler, SeekHandler {
  SoLoudAudioHandler(this._player, this._session) {
    _player.addListener(_sync);
    _player.progress.addListener(_sync);
    _session.interruptionEventStream.listen(_onInterruption);
    _session.becomingNoisyEventStream.listen((_) {
      _interruptedType = null;
      unawaited(_player.pause());
    });
    _sync();
  }

  final PlayerController _player;
  final AudioSession _session;
  String? _activeMediaId;
  Duration? _activeDuration;
  ({String? title, String? artist})? _activeTags;
  int _queueRevision = -1;
  PlaybackState? _lastPlaybackState;
  DateTime? _lastPositionUpdate;
  Duration _lastReportedPosition = Duration.zero;
  AudioInterruptionType? _interruptedType;
  bool _interruptionPauseInProgress = false;
  bool _stopped = false;

  Future<bool> requestAudioFocus() async {
    if (_interruptedType != null) {
      // A retained Android focus request can report success during a loss.
      _interruptedType = null;
      await _session.setActive(false);
    }
    return _session.setActive(true);
  }

  Future<void> _onInterruption(AudioInterruptionEvent event) async {
    // Android may lower volume for a notification. Keep the voice running.
    if (event.type == AudioInterruptionType.duck) return;
    if (event.begin) {
      _interruptedType = null;
      if (_player.isPlaying) {
        if (event.type != AudioInterruptionType.unknown) {
          _interruptedType = event.type;
        }
        _interruptionPauseInProgress = true;
        try {
          await _player.pause(
            releaseFocus: event.type == AudioInterruptionType.unknown,
          );
        } finally {
          _interruptionPauseInProgress = false;
        }
      }
    } else if (_interruptedType == event.type) {
      _interruptedType = null;
      await _player.resume(requestFocus: false);
    }
  }

  @override
  Future<void> play() async {
    if (_player.currentTrack == null) return;
    _stopped = false;
    if (!_player.isPlaying) await _player.resume();
  }

  @override
  Future<void> pause() async {
    _interruptedType = null;
    await _player.pause();
  }

  @override
  Future<void> stop() async {
    _stopped = true;
    _interruptedType = null;
    await _player.stop();
    _activeMediaId = null;
    _activeDuration = null;
    mediaItem.add(null);
    playbackState.add(
      PlaybackState(
        controls: const [],
        processingState: AudioProcessingState.idle,
        playing: false,
        updatePosition: Duration.zero,
      ),
    );
    await super.stop();
  }

  @override
  Future<void> onTaskRemoved() async {
    if (!_player.isPlaying) await stop();
  }

  @override
  Future<void> seek(Duration position) => _player.seek(position);

  @override
  Future<void> skipToNext() => _player.next();

  @override
  Future<void> skipToPrevious() => _player.previous();

  @override
  Future<void> skipToQueueItem(int index) async {
    final indices = _player.queueIndices;
    if (index >= 0 && index < indices.length) {
      _stopped = false;
      await _player.playTrack(indices[index]);
    }
  }

  void _sync() {
    if (_player.isPlaying) {
      _stopped = false;
      _interruptedType = null;
    } else if (!_interruptionPauseInProgress) {
      _interruptedType = null;
    }

    final tracks = _player.tracks;
    final indices = _player.queueIndices;
    if (_queueRevision != _player.queueRevision) {
      final items = <MediaItem>[
        for (final index in indices)
          MediaItem(
            id: 'volna-${_player.libraryRevision}-$index',
            title: tracks[index].name,
            artist: 'Волна',
          ),
      ];
      _queueRevision = _player.queueRevision;
      queue.add(items);
    }

    final completed = _player.playbackCompleted && !_player.isPlaying;
    final track = _player.currentTrack;
    final currentId = track == null || _stopped || completed
        ? null
        : 'volna-${_player.libraryRevision}-${_player.currentIndex}';
    final tags = _player.trackTags;
    if (currentId != _activeMediaId ||
        _activeDuration != _player.duration ||
        tags != _activeTags) {
      _activeTags = tags;
      _activeMediaId = currentId;
      _activeDuration = _player.duration;
      mediaItem.add(
        currentId == null || track == null
            ? null
            : MediaItem(
                id: currentId,
                title: tags.title ?? p.basenameWithoutExtension(track.name),
                artist: tags.artist ?? 'Волна',
                duration: _player.duration,
              ),
      );
    }

    final processingState = track == null || _stopped || completed
        ? AudioProcessingState.idle
        : _player.error != null
        ? AudioProcessingState.error
        : AudioProcessingState.ready;
    final controls = <MediaControl>[
      if (_player.hasPrevious) MediaControl.skipToPrevious,
      _player.isPlaying ? MediaControl.pause : MediaControl.play,
      if (_player.hasNext) MediaControl.skipToNext,
    ];
    final state = PlaybackState(
      controls: controls,
      systemActions: track == null || _stopped || completed
          ? const {}
          : const {MediaAction.seek},
      androidCompactActionIndices: [
        for (var index = 0; index < controls.length && index < 3; index++)
          index,
      ],
      processingState: processingState,
      playing: _player.isPlaying,
      updatePosition: _player.position,
      bufferedPosition: _player.position,
      speed: 1,
      queueIndex: currentId == null
          ? null
          : _player.queuePosition(_player.currentIndex),
      repeatMode: switch (_player.repeatMode) {
        RepeatMode.off => AudioServiceRepeatMode.none,
        RepeatMode.queue => AudioServiceRepeatMode.all,
        RepeatMode.one => AudioServiceRepeatMode.one,
      },
      shuffleMode: _player.shuffleEnabled
          ? AudioServiceShuffleMode.all
          : AudioServiceShuffleMode.none,
    );
    final previousState = _lastPlaybackState;
    final now = DateTime.now();
    final positionJump = (state.updatePosition - _lastReportedPosition).abs();
    final positionDue = _player.isPlaying
        ? _lastPositionUpdate == null ||
              now.difference(_lastPositionUpdate!) >=
                  const Duration(seconds: 1) ||
              positionJump >= const Duration(seconds: 2)
        : previousState?.updatePosition != state.updatePosition;
    final changed =
        previousState == null ||
        previousState.playing != state.playing ||
        previousState.processingState != state.processingState ||
        previousState.queueIndex != state.queueIndex ||
        previousState.repeatMode != state.repeatMode ||
        previousState.shuffleMode != state.shuffleMode ||
        !listEquals(previousState.controls, state.controls) ||
        previousState.systemActions.length != state.systemActions.length ||
        positionDue;
    if (changed) {
      _lastPlaybackState = state;
      _lastReportedPosition = state.updatePosition;
      _lastPositionUpdate = now;
      playbackState.add(state);
    }
  }
}
