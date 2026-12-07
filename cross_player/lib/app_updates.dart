import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:package_info_plus/package_info_plus.dart';

const _repository = String.fromEnvironment(
  'VOLNA_UPDATE_REPOSITORY',
  defaultValue: 'kuznetzdev/player_music',
);
const _releaseAuthority = 'api.github.com';
const _maxResponseBytes = 1024 * 1024;

class AppUpdate {
  final String version;
  final Uri downloadUrl;

  const AppUpdate({required this.version, required this.downloadUrl});
}

/// Checks the configured public GitHub Releases feed. Network and feed errors
/// are intentionally treated as no available update.
Future<AppUpdate?> checkForAppUpdate() async {
  final repository = _repository;
  if (!_isValidRepository(repository)) return null;

  final platform = switch (Abi.current()) {
    Abi.windowsX64 => 'Windows-x64',
    Abi.androidArm64 => 'Android-arm64',
    _ => null,
  };
  if (platform == null) return null;

  try {
    final installedVersion = (await PackageInfo.fromPlatform()).version;
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 5);
    try {
      return await () async {
        final request = await client.getUrl(
          Uri.https(_releaseAuthority, '/repos/$repository/releases/latest'),
        );
        request.followRedirects = false;
        request.headers.set(
          HttpHeaders.acceptHeader,
          'application/vnd.github+json',
        );
        request.headers.set(
          HttpHeaders.userAgentHeader,
          'Volna-App-Update-Check',
        );
        final response = await request.close();
        if (response.statusCode != HttpStatus.ok) return null;

        final bytes = <int>[];
        await for (final chunk in response) {
          if (bytes.length + chunk.length > _maxResponseBytes) return null;
          bytes.addAll(chunk);
        }
        final decoded = jsonDecode(utf8.decode(bytes));
        if (decoded is! Map<String, dynamic>) return null;
        return parseLatestRelease(
          decoded,
          repository: repository,
          installedVersion: installedVersion,
          platform: platform,
        );
      }().timeout(const Duration(seconds: 20));
    } finally {
      client.close(force: true);
    }
  } on Exception {
    return null;
  }
}

/// Parses a GitHub latest-release response for an explicitly supported target.
AppUpdate? parseLatestRelease(
  Map<String, dynamic> release, {
  required String repository,
  required String installedVersion,
  required String platform,
}) {
  if (!_isValidRepository(repository) ||
      (platform != 'Windows-x64' && platform != 'Android-arm64') ||
      release['draft'] != false ||
      release['prerelease'] != false ||
      release['published_at'] is! String ||
      DateTime.tryParse(release['published_at'] as String) == null) {
    return null;
  }

  final tag = release['tag_name'];
  if (tag is! String ||
      !RegExp(r'^v(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)$').hasMatch(tag)) {
    return null;
  }
  final candidateVersion = tag.substring(1);
  final installed = _parseVersion(installedVersion);
  final candidate = _parseVersion(candidateVersion);
  if (installed == null ||
      candidate == null ||
      _compareVersions(candidate, installed) <= 0) {
    return null;
  }

  final expectedName =
      'Volna-$candidateVersion-$platform.${platform == 'Windows-x64' ? 'zip' : 'apk'}';
  final assets = release['assets'];
  if (assets is! List) return null;
  for (final asset in assets) {
    if (asset is! Map<String, dynamic> ||
        asset['name'] != expectedName ||
        asset['state'] != 'uploaded' ||
        asset['size'] is! int ||
        (asset['size'] as int) <= 0) {
      continue;
    }
    final expectedUrl = Uri.https(
      'github.com',
      '/$repository/releases/download/v$candidateVersion/$expectedName',
    );
    if (asset['browser_download_url'] == expectedUrl.toString()) {
      return AppUpdate(version: candidateVersion, downloadUrl: expectedUrl);
    }
  }
  return null;
}

bool _isValidRepository(String repository) =>
    RegExp(r'^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$').hasMatch(repository);

List<int>? _parseVersion(String value) {
  final match = RegExp(
    r'^(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)(?:\+[0-9A-Za-z-]+(?:\.[0-9A-Za-z-]+)*)?$',
  ).firstMatch(value);
  if (match == null) return null;
  final parts = [for (var i = 1; i <= 3; i++) int.tryParse(match.group(i)!)];
  if (parts.any((part) => part == null)) return null;
  return parts.cast<int>();
}

int _compareVersions(List<int> left, List<int> right) {
  for (var i = 0; i < 3; i++) {
    final comparison = left[i].compareTo(right[i]);
    if (comparison != 0) return comparison;
  }
  return 0;
}
