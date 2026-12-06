import 'dart:io';

import 'package:cross_player/media_files.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Finds audio in nested folders in a predictable order', () async {
    final folder = await Directory.systemTemp.createTemp('volna_folder_test');
    addTearDown(() => folder.delete(recursive: true));

    final album = await Directory.fromUri(folder.uri.resolve('Album/'))
        .create();
    final nested = await File.fromUri(album.uri.resolve('Song.MP3')).create();
    final rootSong = await File.fromUri(folder.uri.resolve('z.wav')).create();
    await File.fromUri(folder.uri.resolve('readme.txt')).create();
    await File.fromUri(folder.uri.resolve('mp3')).create();

    expect((await scanMusicDirectory(folder)).map((file) => file.path), [
      nested.path,
      rootSong.path,
    ]);
  });
}
