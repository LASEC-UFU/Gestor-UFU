import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';

class AndroidUpdate {
  const AndroidUpdate({
    required this.version,
    required this.download,
    this.digest,
    this.checksum,
    this.size,
  });

  final String version;
  final Uri download;
  final String? digest;
  final Uri? checksum;
  final int? size;
  String get fileName => 'GestorUFU-$version-android.apk';
}

enum AndroidInstallOutcome { installerOpened, needsPermission }

class AndroidUpdateService {
  const AndroidUpdateService({
    this.client,
    this.readVersion = _platformVersion,
    this.cacheDirectory = getTemporaryDirectory,
    this.installer = const MethodChannel('br.ufu.gestor.mobile/updates'),
  });

  final http.Client? client;
  final Future<String> Function() readVersion;
  final Future<Directory> Function() cacheDirectory;
  final MethodChannel installer;

  static const _repo = '/LASEC-UFU/Gestor-UFU';
  static final _latest = Uri.https(
    'api.github.com',
    '/repos$_repo/releases/latest',
  );
  static final _version = RegExp(r'^[vV]?([0-9]+)\.([0-9]+)\.([0-9]+)$');
  static final _sha256 = RegExp(r'^[a-fA-F0-9]{64}$');
  static const _headers = {
    'Accept': 'application/vnd.github+json',
    'User-Agent': 'GestorUFU-Android-Updater',
    'X-GitHub-Api-Version': '2022-11-28',
  };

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
          .get(_latest, headers: _headers)
          .timeout(const Duration(seconds: 15));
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
        if (asset is! Map ||
            asset['name'] != name ||
            asset['state'] != 'uploaded' ||
            asset['browser_download_url'] != expected.toString()) {
          continue;
        }
        final rawDigest = asset['digest'];
        final digest =
            rawDigest is String &&
                rawDigest.startsWith('sha256:') &&
                _sha256.hasMatch(rawDigest.substring(7))
            ? rawDigest.substring(7).toLowerCase()
            : null;
        final checksumUri = Uri.https(
          'github.com',
          '$_repo/releases/download/$tag/$name.sha256',
        );
        final hasChecksum = assets.any(
          (item) =>
              item is Map &&
              item['name'] == '$name.sha256' &&
              item['state'] == 'uploaded' &&
              item['browser_download_url'] == checksumUri.toString(),
        );
        if (digest == null && !hasChecksum) {
          throw const FormatException(
            'A release não publicou a integridade do APK.',
          );
        }
        return AndroidUpdate(
          version: version,
          download: expected,
          digest: digest,
          checksum: hasChecksum ? checksumUri : null,
          size: asset['size'] is int ? asset['size'] as int : null,
        );
      }
      return null;
    } finally {
      if (client == null) httpClient.close();
    }
  }

  Future<File> download(
    AndroidUpdate update, {
    void Function(int received, int total)? onProgress,
  }) async {
    if (_parseVersion(update.version) == null ||
        update.download.scheme != 'https' ||
        update.download.host != 'github.com' ||
        !update.download.path.startsWith('$_repo/releases/download/') ||
        update.download.pathSegments.last != update.fileName) {
      throw const FormatException('Origem de atualização inválida.');
    }
    final httpClient = client ?? http.Client();
    File? partial;
    try {
      final expected = await _expectedDigest(update, httpClient);
      final folder = Directory('${(await cacheDirectory()).path}/updates');
      await folder.create(recursive: true);
      final destination = File('${folder.path}/${update.fileName}');
      // Reuse the verified download when returning from Android settings.
      if (await destination.exists() &&
          (update.size == null || await destination.length() == update.size) &&
          (await sha256.bind(destination.openRead()).first).toString() ==
              expected) {
        return destination;
      }
      partial = File('${destination.path}.part');
      final response = await httpClient
          .send(
            http.Request('GET', update.download)
              ..headers['User-Agent'] = _headers['User-Agent']!,
          )
          .timeout(const Duration(seconds: 45));
      if (response.statusCode != 200) {
        throw HttpException('Falha no download (HTTP ${response.statusCode}).');
      }
      final total = update.size ?? response.contentLength ?? 0;
      if (total > 512 * 1024 * 1024) {
        throw const FormatException('APK maior que o limite permitido.');
      }
      final sink = partial.openWrite();
      var received = 0;
      try {
        await for (final bytes in response.stream.timeout(
          const Duration(seconds: 45),
        )) {
          received += bytes.length;
          if (received > 512 * 1024 * 1024) {
            throw const FormatException('APK maior que o limite permitido.');
          }
          sink.add(bytes);
          onProgress?.call(received, total);
        }
      } finally {
        await sink.close();
      }
      if (received == 0 || total > 0 && received != total) {
        throw const FormatException('Download incompleto. Tente novamente.');
      }
      if ((await sha256.bind(partial.openRead()).first).toString() !=
          expected) {
        throw const FormatException(
          'A integridade do APK não confere. Baixe novamente.',
        );
      }
      if (await destination.exists()) await destination.delete();
      await partial.rename(destination.path);
      partial = null;
      return destination;
    } finally {
      if (partial != null && await partial.exists()) await partial.delete();
      if (client == null) httpClient.close();
    }
  }

  Future<String> _expectedDigest(
    AndroidUpdate update,
    http.Client httpClient,
  ) async {
    if (update.digest != null && _sha256.hasMatch(update.digest!)) {
      return update.digest!.toLowerCase();
    }
    final uri = update.checksum;
    if (uri == null || uri.toString() != '${update.download}.sha256') {
      throw const FormatException('Checksum de atualização indisponível.');
    }
    final response = await httpClient
        .get(uri, headers: _headers)
        .timeout(const Duration(seconds: 15));
    if (response.statusCode != 200) {
      throw const HttpException(
        'Não foi possível conferir a integridade do APK.',
      );
    }
    final value = response.body.trim().split(RegExp(r'\s+')).first;
    if (!_sha256.hasMatch(value)) {
      throw const FormatException('Checksum de atualização inválido.');
    }
    return value.toLowerCase();
  }

  Future<AndroidInstallOutcome> install(File apk) async {
    final result = await installer.invokeMethod<String>('install', {
      'path': apk.path,
    });
    return switch (result) {
      'permission' => AndroidInstallOutcome.needsPermission,
      'started' => AndroidInstallOutcome.installerOpened,
      _ => throw StateError('O instalador do Android não respondeu.'),
    };
  }

  Future<bool> canInstall() async =>
      await installer.invokeMethod<bool>('canInstall') ?? false;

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
