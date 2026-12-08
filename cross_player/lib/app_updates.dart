import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:package_info_plus/package_info_plus.dart';

const _repository = String.fromEnvironment(
  'VOLNA_UPDATE_REPOSITORY',
  defaultValue: 'kuznetzdev/player_music',
);
const _releaseAuthority = 'api.github.com';
const _maxResponseBytes = 1024 * 1024;
const _maxPackageBytes = 128 * 1024 * 1024;
final _digestPattern = RegExp(r'^sha256:([0-9a-f]{64})$');

class AppUpdate {
  final String version;
  final Uri downloadUrl;
  final int size;
  final String sha256;

  const AppUpdate({
    required this.version,
    required this.downloadUrl,
    required this.size,
    required this.sha256,
  });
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
        asset['state'] != 'uploaded') {
      continue;
    }
    final size = asset['size'];
    final digest = asset['digest'];
    if (size is! int ||
        size <= 0 ||
        size > _maxPackageBytes ||
        digest is! String) {
      continue;
    }
    final checksum = _digestPattern.firstMatch(digest)?.group(1);
    final expectedUrl = Uri.https(
      'github.com',
      '/$repository/releases/download/v$candidateVersion/$expectedName',
    );
    if (checksum != null &&
        asset['browser_download_url'] == expectedUrl.toString()) {
      return AppUpdate(
        version: candidateVersion,
        downloadUrl: expectedUrl,
        size: size,
        sha256: checksum,
      );
    }
  }
  return null;
}

Future<void> downloadAppUpdate(
  AppUpdate update,
  File destination, {
  required void Function(double) onProgress,
}) async {
  await destination.parent.create(recursive: true);
  final partial = File('${destination.path}.$pid.part');
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 12);
  try {
    final response = await _openAsset(client, update.downloadUrl);
    if (response.contentLength >= 0 && response.contentLength != update.size) {
      throw const FormatException('Unexpected update package size');
    }
    var received = 0;
    final file = await partial.open(mode: FileMode.write);
    try {
      await for (final chunk in response.timeout(const Duration(seconds: 25))) {
        received += chunk.length;
        if (received > update.size || received > _maxPackageBytes) {
          throw const FormatException('Update exceeds expected package size');
        }
        await file.writeFrom(chunk);
        onProgress(received / update.size);
      }
    } finally {
      await file.close();
    }
    if (received != update.size ||
        (await sha256.bind(partial.openRead()).first).toString() !=
            update.sha256) {
      throw const FormatException('Update package integrity check failed');
    }
    await partial.rename(destination.path);
  } finally {
    client.close(force: true);
    if (await partial.exists()) await partial.delete();
  }
}

Future<HttpClientResponse> _openAsset(HttpClient client, Uri url) async {
  const hosts = {'github.com', 'release-assets.githubusercontent.com'};
  for (var redirects = 0; redirects < 4; redirects++) {
    if (url.scheme != 'https' ||
        url.port != 443 ||
        url.userInfo.isNotEmpty ||
        !hosts.contains(url.host)) {
      throw const FormatException('Unexpected update download host');
    }
    final request = await client
        .getUrl(url)
        .timeout(const Duration(seconds: 15));
    request.followRedirects = false;
    request.headers.set(HttpHeaders.acceptEncodingHeader, 'identity');
    final response = await request.close().timeout(const Duration(seconds: 15));
    if (response.statusCode == HttpStatus.ok) return response;
    final location = response.headers.value(HttpHeaders.locationHeader);
    if (response.statusCode < 300 ||
        response.statusCode >= 400 ||
        location == null) {
      throw HttpException('Update server returned ${response.statusCode}');
    }
    await response.drain<void>().timeout(const Duration(seconds: 10));
    url = url.resolve(location);
  }
  throw const HttpException('Too many update redirects');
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
