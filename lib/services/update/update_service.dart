import 'dart:convert';
import 'dart:io';

import '../../core/constants/app_constants.dart';

/// A newer version published on GitHub Releases.
class AppUpdate {
  final String version; // e.g. 2.4.2
  final String notes;
  final String downloadUrl; // installer for this computer, or the release page
  final String pageUrl;

  const AppUpdate({
    required this.version,
    required this.notes,
    required this.downloadUrl,
    required this.pageUrl,
  });
}

/// Checks GitHub Releases for a version newer than this app.
class UpdateService {
  static const repo = 'thelllmike/computer_Care_pos';
  static const _latestUrl = 'https://api.github.com/repos/$repo/releases/latest';

  /// [current] defaults to this app's version. Returns null when up to date
  /// or when the check fails (offline etc.) — never throws.
  static Future<AppUpdate?> check({String current = AppConstants.appVersion}) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final req = await client.getUrl(Uri.parse(_latestUrl));
      req.headers.set(HttpHeaders.acceptHeader, 'application/vnd.github+json');
      req.headers.set(HttpHeaders.userAgentHeader, 'cp-pos-update-check');
      final res = await req.close().timeout(const Duration(seconds: 10));
      if (res.statusCode != 200) return null;
      final body = await res.transform(utf8.decoder).join();
      return fromRelease(jsonDecode(body) as Map<String, dynamic>,
          current: current, platform: Platform.operatingSystem);
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  /// Picks the update out of a GitHub release JSON. Visible for tests.
  static AppUpdate? fromRelease(Map<String, dynamic> release,
      {required String current, required String platform}) {
    if (release['draft'] == true || release['prerelease'] == true) return null;
    final version = ((release['tag_name'] as String?) ?? '').replaceFirst(RegExp(r'^[vV]'), '');
    if (!isNewer(version, current)) return null;

    final assets = (release['assets'] as List? ?? []).cast<Map<String, dynamic>>();
    String? pick(bool Function(String name) test) {
      for (final a in assets) {
        final name = (a['name'] as String? ?? '').toLowerCase();
        if (test(name)) return a['browser_download_url'] as String?;
      }
      return null;
    }

    final page = (release['html_url'] as String?) ??
        'https://github.com/$repo/releases/latest';
    final download = switch (platform) {
      'windows' => pick((n) => n.endsWith('.exe')) ?? pick((n) => n.endsWith('.zip')),
      'macos' => pick((n) => n.endsWith('.dmg')),
      _ => null,
    };
    return AppUpdate(
      version: version,
      notes: (release['body'] as String?)?.trim() ?? '',
      downloadUrl: download ?? page,
      pageUrl: page,
    );
  }

  /// True if [candidate] (e.g. 2.4.10) is a higher version than [current].
  static bool isNewer(String candidate, String current) {
    List<int> parts(String v) => v
        .split(RegExp(r'[.+-]'))
        .take(3)
        .map((p) => int.tryParse(p) ?? 0)
        .toList()
      ..addAll(const [0, 0, 0]);
    final a = parts(candidate), b = parts(current);
    if (candidate.isEmpty) return false;
    for (var i = 0; i < 3; i++) {
      if (a[i] != b[i]) return a[i] > b[i];
    }
    return false;
  }
}
