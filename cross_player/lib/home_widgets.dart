import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import 'player_controller.dart';

const _widgets = MethodChannel('dev.kuznetz.volna/widgets');

Future<void> connectWidgets(PlayerController player) async {
  await player.restoreLibrary();
  Future<void> control(String? command) async {
    switch (command) {
      case 'toggle':
        await player.togglePlayback();
      case 'rewind':
        await player.skipBy(const Duration(seconds: -15));
      case 'forward':
        await player.skipBy(const Duration(seconds: 15));
      case 'previous':
        await player.previous();
      case 'next':
        await player.next();
    }
  }

  _widgets.setMethodCallHandler((call) async {
    if (call.method == 'control') await control(call.arguments as String?);
  });
  ({String? title, String? artist, bool playing})? previous;
  Future<void> update() async {
    final track = player.currentTrack;
    final tags = player.trackTags;
    final state = (
      title: track == null
          ? null
          : tags.title ?? p.basenameWithoutExtension(track.name),
      artist: track == null ? null : tags.artist ?? 'Волна',
      playing: player.isPlaying,
    );
    if (previous == state) return;
    previous = state;
    try {
      await _widgets.invokeMethod<void>('update', {
        'title': state.title,
        'artist': state.artist,
        'playing': state.playing,
      });
    } on PlatformException {
      previous = null;
    }
  }

  player.addListener(update);
  await update();
  await control(await _widgets.invokeMethod<String>('ready'));
}
