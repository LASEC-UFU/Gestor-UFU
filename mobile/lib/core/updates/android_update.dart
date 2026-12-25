import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';

class AndroidUpdate {
  const AndroidUpdate({required this.version, required this.download});

  final String version;
  final Uri download;
}

class AndroidUpdateService {
  const AndroidUpdateService({
    this.client,
    this.readVersion = _platformVersion,
  });

  final http.Client? client;
  final Future<String> Function() readVersion;

  static const _repo = '/LASEC-UFU/Gestor-UFU';
  static final _latest = Uri.https(
    'api.github.com',
    '/repos$_repo/releases/latest',
  );
  static final _version = RegExp(r'^v?([0-9]+)\.([0-9]+)\.([0-9]+)$');

  static Future<String> _platformVersion() async =>
      (await PackageInfo.fromPlatform()).version;

  Future<AndroidUpdate?> findUpdate() async {
    final installed = _parseVersion(await readVersion());
    if (installed == null) {
      throw const FormatException('Versão instalada inválida.');
    }
    final httpClient = client ?? http.Client();
    try {
      final response = await httpClient
          .get(
            _latest,
            headers: const {
              'Accept': 'application/vnd.github+json',
              'X-GitHub-Api-Version': '2022-11-28',
            },
          )
          .timeout(const Duration(seconds: 10));
      if (response.statusCode != 200) {
        throw http.ClientException(
          'O GitHub retornou HTTP ${response.statusCode}.',
        );
      }

      final data = jsonDecode(utf8.decode(response.bodyBytes));
      if (data is! Map) throw const FormatException('Release inválida.');
      if (data['draft'] == true || data['prerelease'] == true) return null;
      final tag = data['tag_name'];
      if (tag is! String) return null;
      final latest = _parseVersion(tag);
      if (latest == null || !_isNewer(latest, installed)) return null;

      final version = latest.join('.');
      final name = 'GestorUFU-$version-android.apk';
      final expected = Uri.https(
        'github.com',
        '$_repo/releases/download/$tag/$name',
      );
      final assets = data['assets'];
      if (assets is! List) return null;
      for (final asset in assets) {
        if (asset is Map &&
            asset['name'] == name &&
            asset['state'] == 'uploaded' &&
            asset['browser_download_url'] == expected.toString()) {
          return AndroidUpdate(version: version, download: expected);
        }
      }
      return null;
    } finally {
      if (client == null) httpClient.close();
    }
  }

  static List<int>? _parseVersion(String value) {
    final match = _version.firstMatch(value);
    if (match == null) return null;
    final parts = [for (var i = 1; i <= 3; i++) int.tryParse(match[i]!)];
    if (parts.any((part) => part == null)) return null;
    return parts.cast<int>();
  }

  static bool _isNewer(List<int> latest, List<int> installed) {
    for (var i = 0; i < 3; i++) {
      if (latest[i] != installed[i]) return latest[i] > installed[i];
    }
    return false;
  }
}
