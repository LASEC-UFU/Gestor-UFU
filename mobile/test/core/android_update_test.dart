import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mobile/core/updates/android_update.dart';
import 'package:mobile/core/updates/android_update_prompt.dart';

const _api =
    'https://api.github.com/repos/LASEC-UFU/Gestor-UFU/releases/latest';
const _asset = 'GestorUFU-1.1.128-android.apk';
const _download =
    'https://github.com/LASEC-UFU/Gestor-UFU/releases/download/v1.1.128/$_asset';

Map<String, Object?> release({
  String url = _download,
  bool prerelease = false,
}) => {
  'tag_name': 'v1.1.128',
  'prerelease': prerelease,
  'assets': [
    {'name': _asset, 'state': 'uploaded', 'browser_download_url': url},
    {
      'name': '$_asset.sha256',
      'state': 'uploaded',
      'browser_download_url': '$url.sha256',
    },
  ],
};

AndroidUpdateService service(
  Map<String, Object?> body, {
  String installed = '1.1.99',
  int status = 200,
}) => AndroidUpdateService(
  client: MockClient((request) async {
    expectSync(request.url.toString(), _api);
    return http.Response(jsonEncode(body), status);
  }),
  readVersion: () async => installed,
);

void main() {
  testWidgets('announces on launch and supports a manual recheck', (
    tester,
  ) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final navigator = GlobalKey<NavigatorState>();
    final messenger = GlobalKey<ScaffoldMessengerState>();
    final prompt = AndroidUpdatePrompt(
      navigator,
      messenger,
      updates: service(release()),
    );
    addTearDown(prompt.dispose);
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigator,
        scaffoldMessengerKey: messenger,
        home: const Scaffold(body: Text('Meus computadores')),
      ),
    );

    prompt.start();
    await tester.pumpAndSettle();
    expect(find.text('Atualização disponível'), findsOneWidget);
    expect(find.text('Baixar e atualizar'), findsOneWidget);
    await tester.tap(find.text('Mais tarde'));
    await tester.pumpAndSettle();
    prompt.didChangeAppLifecycleState(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('Atualização disponível'), findsNothing);
    prompt.checkManually();
    await tester.pump();
    await tester.pumpAndSettle();
    expect(find.text('Atualização disponível'), findsOneWidget);
  });

  test('compares numbers and offers only the matching official APK', () async {
    final update = await service(release()).findUpdate();
    expect(update?.version, '1.1.128');
    expect(update?.download.toString(), _download);
  });

  test('ignores current, older and prerelease builds', () async {
    expect(await service(release(), installed: '1.1.128').findUpdate(), isNull);
    expect(await service(release(), installed: '1.2.0').findUpdate(), isNull);
    expect(await service(release(prerelease: true)).findUpdate(), isNull);
  });

  test('ignores a release without an APK from the official tag', () async {
    expect(
      await service(release(url: 'https://example.org/$_asset')).findUpdate(),
      isNull,
    );
    expect(
      await service(
        release(url: 'https://github.com/other/project/$_asset'),
      ).findUpdate(),
      isNull,
    );
    expect(await service({...release(), 'assets': []}).findUpdate(), isNull);
  });

  test('distinguishes a GitHub error from no available update', () async {
    await expectLater(
      service({}, status: 503).findUpdate(),
      throwsA(isA<http.ClientException>()),
    );
  });
}
