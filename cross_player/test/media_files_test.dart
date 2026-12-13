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

  test('Reopens a folder and finds added and removed tracks', () async {
    final folder = await Directory.systemTemp.createTemp('volna_refresh_test');
    addTearDown(() => folder.delete(recursive: true));
    final first = await File.fromUri(folder.uri.resolve('first.mp3')).create();
    expect((await listMusicFolder(folder.path)).map((item) => item.name), [
      'first.mp3',
    ]);
    await first.delete();
    await File.fromUri(folder.uri.resolve('second.flac')).create();
    expect((await listMusicFolder(folder.path)).map((item) => item.name), [
      'second.flac',
    ]);
  });
}
