import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:gestor_ufu/data/services/windows_update_service.dart';

Map<String, Object?> release({
  String tag = 'v1.1.120',
  bool draft = false,
  bool prerelease = false,
  bool msi = true,
}) => {
  'tag_name': tag,
  'draft': draft,
  'prerelease': prerelease,
  'body': 'Correções e melhorias.',
  'assets': [
    {
      'name': 'GestorUFU-1.1.120-android.apk',
      'browser_download_url':
          'https://github.com/LASEC-UFU/Gestor-UFU/releases/download/$tag/app.apk',
    },
    if (msi)
      {
        'name': 'GestorUFU-1.1.120-windows.msi',
        'browser_download_url':
            'https://github.com/LASEC-UFU/Gestor-UFU/releases/download/$tag/app.msi',
        'digest': 'sha256:${'a' * 64}',
      },
  ],
};
WindowsUpdateService service(
  http.Client client, {
  String version = '1.1.119',
  String path = r'C:\Source Local\Gestor-UFU\build\Release\GestorUFU.exe',
  bool windows = true,
}) => WindowsUpdateService(
  client: client,
  readVersion: () async => version,
  isWindows: windows,
  executablePath: path,
  installationRoots: [r'C:\Program Files', r'C:\Program Files (x86)'],
);

void main() {
  test(
    'cópia na pasta build também encontra atualização, sem confundir instalação MSI',
    () async {
      var calls = 0;
      final client = MockClient((request) async {
        calls++;
        expect(request.url.host, 'api.github.com');
        expect(request.headers['Cache-Control'], 'no-cache');
        return http.Response(jsonEncode(release()), 200);
      });
      final updater = service(client);
      expect(updater.canCheckForUpdates, true);
      expect(updater.isInstalledWindowsApp, false);
      final update = await updater.findUpdate();
      expect(update?.version, '1.1.120');
      expect(update?.assetName, endsWith('.msi'));
      expect(update?.sha256, 'a' * 64);
      expect(calls, 1);
      expect(updater.lastCheckError, isNull);
    },
  );
  test(
    'pasta instalada é detectada com limite de diretório e sem diferenciar maiúsculas',
    () {
      final client = MockClient((_) async => http.Response('{}', 200));
      expect(
        service(
          client,
          path: r'C:\PROGRAM FILES\Gestor UFU\GestorUFU.exe',
        ).isInstalledWindowsApp,
        true,
      );
      expect(
        service(
          client,
          path: r'C:\Program Files\Gestor UFU copia\GestorUFU.exe',
        ).isInstalledWindowsApp,
        false,
      );
    },
  );
  test('comparação numérica não oferece versão igual nem downgrade', () async {
    final client = MockClient(
      (_) async => http.Response(jsonEncode(release()), 200),
    );
    expect(await service(client, version: '1.1.120').findUpdate(), isNull);
    expect(await service(client, version: '1.1.121').findUpdate(), isNull);
    expect(
      (await service(client, version: '1.1.99').findUpdate())?.version,
      '1.1.120',
    );
  });
  test('não oferece release incompleta, rascunho ou prerelease', () async {
    for (final data in [
      release(msi: false),
      release(draft: true),
      release(prerelease: true),
    ]) {
      final client = MockClient(
        (_) async => http.Response(jsonEncode(data), 200),
      );
      expect(await service(client).findUpdate(), isNull);
    }
  });
  test(
    'falha de rede e limite de API não impedem abrir o app e deixam diagnóstico',
    () async {
      final limited = service(
        MockClient((_) async => http.Response('{}', 403)),
      );
      expect(await limited.findUpdate(), isNull);
      expect(limited.lastCheckError, contains('403'));
      final offline = service(
        MockClient((_) async => throw const SocketException('offline')),
      );
      expect(await offline.findUpdate(), isNull);
      expect(offline.lastCheckError, contains('SocketException'));
    },
  );
  test('fora do Windows não consulta o GitHub', () async {
    var calls = 0;
    final client = MockClient((_) async {
      calls++;
      return http.Response('{}', 200);
    });
    expect(await service(client, windows: false).findUpdate(), isNull);
    expect(calls, 0);
  });
  test(
    'nova consulta é limitada e aviso da mesma versão não se repete na sessão',
    () {
      final policy = WindowsUpdatePromptPolicy(),
          now = DateTime.utc(2026, 12, 24);
      expect(policy.beginCheck(now), true);
      expect(policy.beginCheck(now.add(const Duration(minutes: 4))), false);
      expect(policy.beginCheck(now.add(const Duration(minutes: 5))), true);
      expect(policy.claimPrompt('v1.1.120'), true);
      expect(policy.claimPrompt('v1.1.120'), false);
      expect(policy.claimPrompt('v1.1.121'), true);
    },
  );
}
