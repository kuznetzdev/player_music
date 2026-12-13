import 'dart:typed_data';

import 'package:cross_player/track_metadata.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('reads and normalizes metadata', () {
    final artwork = Uint8List.fromList([1, 2, 3]);
    final metadata = TrackMetadata.fromMap({
      'title': ' Title ',
      'artist': 'Artist',
      'album': 'Album',
      'artwork': artwork,
    });
    expect(metadata.title, 'Title');
    expect(metadata.artist, 'Artist');
    expect(metadata.album, 'Album');
    expect(metadata.artwork, artwork);
  });

  test('ignores malformed text and oversized artwork', () {
    final metadata = TrackMetadata.fromMap({
      'title': '  ',
      'artist': 123,
      'artwork': Uint8List(5 * 1024 * 1024 + 1),
    });
    expect(metadata.title, isNull);
    expect(metadata.artist, isNull);
    expect(metadata.album, isNull);
    expect(metadata.artwork, isNull);
  });
}
