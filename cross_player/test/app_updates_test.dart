import 'package:cross_player/app_updates.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const repository = 'owner/volna';
  const installedVersion = '1.5.0+10';

  Map<String, dynamic> release({
    String tag = 'v1.6.0',
    bool draft = false,
    bool prerelease = false,
    String state = 'uploaded',
    String? digest = 'sha256:0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef',
    String name = 'Volna-1.6.0-Windows-x64.zip',
    String? url = 'https://github.com/owner/volna/releases/download/v1.6.0/Volna-1.6.0-Windows-x64.zip',
  }) => {
    'tag_name': tag,
    'draft': draft,
    'prerelease': prerelease,
    'published_at': '2026-12-01T12:00:00Z',
    'assets': [
      {
        'name': name,
        'state': state,
        'size': 12,
        'digest': digest,
        'browser_download_url': url,
      },
    ],
  };

  AppUpdate? parse(
    Map<String, dynamic> data, {
    String platform = 'Windows-x64',
  }) => parseLatestRelease(
    data,
    repository: repository,
    installedVersion: installedVersion,
    platform: platform,
  );

  test('returns a newer stable release with its canonical asset URL', () {
    final update = parse(release());

    expect(update?.version, '1.6.0');
    expect(update?.size, 12);
    expect(
      update?.sha256,
      '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef',
    );
    expect(
      update?.downloadUrl.toString(),
      'https://github.com/owner/volna/releases/download/v1.6.0/Volna-1.6.0-Windows-x64.zip',
    );
  });

  test('ignores current and older versions, including build metadata', () {
    expect(parse(release(tag: 'v1.5.0')), isNull);
    expect(parse(release(tag: 'v1.4.9')), isNull);
  });

  test('requires the exact platform asset and skips unsupported platforms', () {
    expect(parse(release(name: 'Volna-1.6.0-Android-arm64.apk')), isNull);
    final android = parse(
      release(
        name: 'Volna-1.6.0-Android-arm64.apk',
        url: 'https://github.com/owner/volna/releases/download/v1.6.0/Volna-1.6.0-Android-arm64.apk',
      ),
      platform: 'Android-arm64',
    );
    expect(android?.version, '1.6.0');
    expect(parse(release(), platform: 'Linux-x64'), isNull);
  });

  test(
    'ignores missing or unuploaded assets, drafts, prereleases and unsafe URLs',
    () {
      expect(parse({...release(), 'assets': []}), isNull);
      expect(parse(release(draft: true)), isNull);
      expect(parse(release(prerelease: true)), isNull);
      expect(parse(release(state: 'starter')), isNull);
      expect(parse(release(digest: null)), isNull);
      expect(parse(release(digest: 'sha256:bad')), isNull);
      expect(parse(release(url: 'https://evil.example/download.zip')), isNull);
      expect(
        parse(
          release(
            url: 'https://github.com/owner/volna/releases/download/v1.6.0/other.zip',
          ),
        ),
        isNull,
      );
    },
  );
}
