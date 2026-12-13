import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';

const _channel = MethodChannel('dev.kuznetz.volna/metadata');
const _maxArtworkBytes = 5 * 1024 * 1024;

class TrackMetadata {
  const TrackMetadata({this.title, this.artist, this.album, this.artwork});

  factory TrackMetadata.fromMap(Map<Object?, Object?> data) {
    String? text(String key) {
      final value = data[key];
      if (value is! String || value.trim().isEmpty) return null;
      return value.trim();
    }

    final image = data['artwork'];
    return TrackMetadata(
      title: text('title'),
      artist: text('artist'),
      album: text('album'),
      artwork:
          image is Uint8List &&
              image.isNotEmpty &&
              image.length <= _maxArtworkBytes
          ? image
          : null,
    );
  }

  final String? title;
  final String? artist;
  final String? album;
  final Uint8List? artwork;
}

Future<TrackMetadata> readTrackMetadata(String path) async {
  if (!Platform.isAndroid || path.isEmpty) return const TrackMetadata();
  try {
    final data = await _channel.invokeMapMethod<Object?, Object?>('read', {
      'path': path,
    });
    return TrackMetadata.fromMap(data ?? const {});
  } on PlatformException {
    return const TrackMetadata();
  } on MissingPluginException {
    return const TrackMetadata();
  }
}
