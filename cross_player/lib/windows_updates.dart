import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';

import 'package:archive/archive.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';

const _maxArchiveBytes = 128 * 1024 * 1024;
const _maxExpandedBytes = 256 * 1024 * 1024;
const _maxEntries = 20000;
const _maxEntryBytes = 128 * 1024 * 1024;
final _versionPattern = RegExp(r'^(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)$');

Future<void> prepareWindowsUpdate(File archiveFile, String version) async {
  if (!Platform.isWindows || !_versionPattern.hasMatch(version)) return;
  final current = _parseVersion((await PackageInfo.fromPlatform()).version);
  final prepared = _parseVersion(version);
  if (current == null || prepared == null || _compare(prepared, current) <= 0) {
    return;
  }
  final cache = await getApplicationCacheDirectory();
  final updates = Directory(
    '${cache.path}${Platform.pathSeparator}installed-updates',
  );
  await updates.create(recursive: true);
  final random = Random.secure();
  final work = Directory(
    '${updates.path}${Platform.pathSeparator}.prepare-$pid-${random.nextInt(1 << 32)}',
  );
  try {
    await work.create();
    final archivePath = archiveFile.path;
    final outputPath = work.path;
    await Isolate.run(() => _extractArchive(archivePath, outputPath, version));

    final marker = File(
      '${updates.path}${Platform.pathSeparator}prepared.json',
    );
    if (await marker.exists()) {
      try {
        final currentMarker = jsonDecode(await marker.readAsString());
        final currentVersion = currentMarker is Map<String, dynamic>
            ? currentMarker['version']
            : null;
        final directoryName = currentMarker is Map<String, dynamic>
            ? currentMarker['directory']
            : null;
        final oldVersion = currentVersion is String
            ? _parseVersion(currentVersion)
            : null;
        if (oldVersion != null &&
            _compare(oldVersion, prepared) >= 0 &&
            currentVersion is String &&
            directoryName is String &&
            _stagedDirectoryNameMatches(directoryName, currentVersion)) {
          final existing =
              '${updates.path}${Platform.pathSeparator}$directoryName';
          final booted = await File('$existing${Platform.pathSeparator}.booted')
              .exists();
          final launchWasInterrupted =
              _compare(oldVersion, prepared) == 0 &&
              !booted &&
              await File('$existing${Platform.pathSeparator}.launching')
                  .exists();
          if (!launchWasInterrupted &&
              await File('$existing${Platform.pathSeparator}.validated')
                  .exists() &&
              await _hasRequiredFiles(existing)) {
            return;
          }
        }
      } on FormatException {
        // Replace an invalid pointer with the fully validated candidate.
      }
    }
    // Publish the version pointer only after every required file is present.
    final staged = Directory(
      '${updates.path}${Platform.pathSeparator}Volna-$version-$pid-${random.nextInt(1 << 32)}',
    );
    await work.rename(staged.path);
    await File('${marker.path}.$pid.tmp').writeAsString(
      jsonEncode({
        'version': version,
        'directory': staged.uri.pathSegments
            .where((part) => part.isNotEmpty)
            .last,
      }),
      flush: true,
    );
    await File('${marker.path}.$pid.tmp').rename(marker.path);
  } finally {
    if (await work.exists()) await work.delete(recursive: true);
  }
}

Future<bool> launchPreparedWindowsUpdate() async {
  if (!Platform.isWindows) return false;
  try {
    final cache = await getApplicationCacheDirectory();
    final updates = Directory(
      '${cache.path}${Platform.pathSeparator}installed-updates',
    );
    final marker = File(
      '${updates.path}${Platform.pathSeparator}prepared.json',
    );
    final value = jsonDecode(await marker.readAsString());
    if (value is! Map<String, dynamic> ||
        value['version'] is! String ||
        value['directory'] is! String) {
      return false;
    }
    final version = value['version'] as String;
    final directoryName = value['directory'] as String;
    if (!_versionPattern.hasMatch(version) ||
        !RegExp(
          '^Volna-${RegExp.escape(version)}-${r'\d+'}-${r'\d+'}\$',
          caseSensitive: false,
        ).hasMatch(directoryName)) {
      return false;
    }
    final directory = '${updates.path}${Platform.pathSeparator}$directoryName';
    final installed = _parseVersion((await PackageInfo.fromPlatform()).version);
    final prepared = _parseVersion(version);
    if (installed == null ||
        prepared == null ||
        _compare(prepared, installed) <= 0) {
      return false;
    }
    if (!await File('$directory${Platform.pathSeparator}.validated').exists() ||
        !await _hasRequiredFiles(directory)) {
      return false;
    }
    final launching = File('$directory${Platform.pathSeparator}.launching');
    final booted = File('$directory${Platform.pathSeparator}.booted');
    final alreadyBooted = await booted.exists();
    if (await launching.exists() && !alreadyBooted) return false;
    if (!alreadyBooted) await launching.writeAsString('starting', flush: true);
    final executable = File('$directory${Platform.pathSeparator}Volna.exe');
    if (!await executable.exists()) return false;
    late final Process child;
    try {
      child = await Process.start(
        executable.path,
        const [],
        workingDirectory: directory,
        mode: ProcessStartMode.detached,
      );
    } on ProcessException {
      if (!alreadyBooted && await launching.exists()) await launching.delete();
      return false;
    }
    await Future<void>.delayed(const Duration(seconds: 2));
    if (!await _isProcessRunning(child.pid)) {
      try {
        final latest = jsonDecode(await marker.readAsString());
        if (latest is Map<String, dynamic> &&
            latest['version'] == version &&
            latest['directory'] == directoryName) {
          await marker.delete();
        }
      } on FileSystemException {
        // Keep the existing app available when the update pointer is unavailable.
      } on FormatException {
        // Do not remove a pointer that changed while the candidate was starting.
      }
      return false;
    }
    return true;
  } on FileSystemException {
    return false;
  } on FormatException {
    return false;
  } on ProcessException {
    return false;
  }
}

Future<void> markRunningWindowsUpdateReady() async {
  if (!Platform.isWindows) return;
  final cache = await getApplicationCacheDirectory();
  final updates = Directory(
    '${cache.path}${Platform.pathSeparator}installed-updates',
  );
  final executable = File(Platform.resolvedExecutable).absolute;
  final staged = executable.parent;
  final directoryName = staged.uri.pathSegments
      .where((part) => part.isNotEmpty)
      .last;
  final match = RegExp(
    r'^Volna-(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)-\d+-\d+$',
    caseSensitive: false,
  ).firstMatch(directoryName);
  if (staged.parent.path.toLowerCase() != updates.absolute.path.toLowerCase() ||
      match == null ||
      executable.path.toLowerCase() !=
          File('${staged.path}${Platform.pathSeparator}Volna.exe').absolute.path
              .toLowerCase()) {
    return;
  }
  final version = '${match.group(1)}.${match.group(2)}.${match.group(3)}';
  if (!_versionPattern.hasMatch(version) ||
      !await File('${staged.path}${Platform.pathSeparator}.validated')
          .exists() ||
      !await _hasRequiredFiles(staged.path)) {
    return;
  }
  await File('${staged.path}${Platform.pathSeparator}.booted')
      .writeAsString('ready', flush: true);
}

bool _stagedDirectoryNameMatches(String directoryName, String version) =>
    RegExp(
      '^Volna-${RegExp.escape(version)}-${r'\d+'}-${r'\d+'}\$',
      caseSensitive: false,
    ).hasMatch(directoryName);

Future<bool> _isProcessRunning(int processId) async {
  final systemRoot = Platform.environment['SystemRoot'];
  if (systemRoot == null || processId <= 0) return false;
  try {
    final result = await Process.run(
      '$systemRoot${Platform.pathSeparator}System32${Platform.pathSeparator}tasklist.exe',
      ['/FI', 'PID eq $processId', '/FO', 'CSV', '/NH'],
    ).timeout(const Duration(seconds: 5));
    return result.exitCode == 0 &&
        RegExp(
          '^"[^"]+","$processId",',
          multiLine: true,
        ).hasMatch(result.stdout as String);
  } on ProcessException {
    return false;
  } on TimeoutException {
    return false;
  }
}

Future<bool> _hasRequiredFiles(String directory) async {
  for (final relative in [
    'Volna.exe',
    'flutter_windows.dll',
    'flutter_soloud_plugin.dll',
    'data/icudtl.dat',
    'data/app.so',
    'data/flutter_assets/FontManifest.json',
    'data/flutter_assets/AssetManifest.bin',
  ]) {
    if (!await File(
      '$directory${Platform.pathSeparator}${relative.replaceAll('/', Platform.pathSeparator)}',
    ).exists()) {
      return false;
    }
  }
  return true;
}

void _extractArchive(String archivePath, String outputPath, String version) {
  final archiveFile = File(archivePath);
  if (archiveFile.lengthSync() > _maxArchiveBytes) {
    throw const FormatException('Update archive exceeds size limit');
  }
  final archive = ZipDecoder().decodeBytes(
    archiveFile.readAsBytesSync(),
    verify: true,
  );
  final files = _validateArchive(archive, version);
  for (final file in files) {
    final relative = file.name.substring('Volna-$version-Windows-x64/'.length);
    final target = File(
      '$outputPath${Platform.pathSeparator}${relative.replaceAll('/', Platform.pathSeparator)}',
    );
    target.parent.createSync(recursive: true);
    target.writeAsBytesSync(file.content, flush: true);
  }
  File('$outputPath${Platform.pathSeparator}.validated')
      .writeAsStringSync('ok');
}

List<ArchiveFile> _validateArchive(Archive archive, String version) {
  if (archive.files.length > _maxEntries) {
    throw const FormatException('Too many archive entries');
  }
  final root = 'Volna-$version-Windows-x64/';
  final seen = <String>{};
  final files = <ArchiveFile>[];
  var totalBytes = 0;
  for (final file in archive.files) {
    final raw = file.name;
    if (raw.startsWith('/') ||
        raw.contains('\\') ||
        raw.contains(':') ||
        RegExp(r'^[A-Za-z]:').hasMatch(raw) ||
        (file.mode & 0xF000) == 0xA000) {
      throw const FormatException('Unsafe archive entry');
    }
    final normalized = raw.endsWith('/')
        ? raw.substring(0, raw.length - 1)
        : raw;
    final parts = normalized.split('/');
    if (parts.first != root.substring(0, root.length - 1) ||
        parts.any(
          (part) =>
              part.isEmpty ||
              part == '.' ||
              part == '..' ||
              part.codeUnits.any((unit) => unit < 32) ||
              part.endsWith('.') ||
              part.endsWith(' ') ||
              RegExp(r'[<>"|?*]').hasMatch(part) ||
              RegExp(
                r'^(CON|PRN|AUX|NUL|COM[1-9]|LPT[1-9])(?:\..*)?$',
                caseSensitive: false,
              ).hasMatch(part),
        )) {
      throw const FormatException('Unsafe archive path');
    }
    final key = normalized.toLowerCase();
    if (!seen.add(key)) throw const FormatException('Archive path collision');
    if (file.isSymbolicLink) {
      throw const FormatException('Symbolic links are not allowed');
    }
    if (file.isFile) {
      if (!raw.startsWith(root) || file.size > _maxEntryBytes) {
        throw const FormatException('Invalid archive file');
      }
      totalBytes += file.size;
      if (totalBytes > _maxExpandedBytes) {
        throw const FormatException('Expanded update exceeds size limit');
      }
      files.add(file);
    }
  }
  final paths = files
      .map((file) => file.name.substring(root.length).toLowerCase())
      .toSet();
  for (final required in [
    'Volna.exe',
    'flutter_windows.dll',
    'flutter_soloud_plugin.dll',
    'data/icudtl.dat',
    'data/app.so',
    'data/flutter_assets/FontManifest.json',
    'data/flutter_assets/AssetManifest.bin',
  ]) {
    if (!paths.contains(required.toLowerCase())) {
      throw FormatException('Missing required file: $required');
    }
  }
  return files;
}

List<int>? _parseVersion(String value) {
  final match = _versionPattern.firstMatch(value);
  if (match == null) return null;
  final parts = [for (var i = 1; i <= 3; i++) int.tryParse(match.group(i)!)];
  if (parts.any((part) => part == null)) return null;
  return parts.cast<int>();
}

int _compare(List<int> left, List<int> right) {
  for (var i = 0; i < 3; i++) {
    final result = left[i].compareTo(right[i]);
    if (result != 0) return result;
  }
  return 0;
}
