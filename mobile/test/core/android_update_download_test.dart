import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mobile/core/updates/android_update.dart';
import 'package:mobile/core/updates/android_update_prompt.dart';

final bytes = utf8.encode('synthetic-apk-only-for-tests');
final digest = sha256.convert(bytes).toString();
final download = Uri.parse(
  'https://github.com/LASEC-UFU/Gestor-UFU/releases/download/v1.1.139/GestorUFU-1.1.139-android.apk',
);

class InstallerFlow extends AndroidUpdateService {
  int downloads = 0, installs = 0;
  bool allowed = false;
  @override
  Future<File> download(
    AndroidUpdate update, {
    void Function(int, int)? onProgress,
  }) async {
    downloads++;
    onProgress?.call(100, 100);
    return File('synthetic.apk');
  }

  @override
  Future<AndroidInstallOutcome> install(File apk) async {
    installs++;
    return allowed
        ? AndroidInstallOutcome.installerOpened
        : AndroidInstallOutcome.needsPermission;
  }

  @override
  Future<bool> canInstall() async => allowed;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory folder;
  setUp(() async {
    folder = await Directory.systemTemp.createTemp('gestor-update-test-');
  });
  tearDown(() async {
    // Delete only files created by this fixture, without recursive removal.
    final updates = Directory('${folder.path}/updates');
    if (await updates.exists()) {
      for (final entry in updates.listSync()) {
        await entry.delete();
      }
      await updates.delete();
    }
    await folder.delete();
  });
  AndroidUpdate update({String? hash, Uri? checksum}) => AndroidUpdate(
    version: '1.1.139',
    download: download,
    digest: hash ?? digest,
    checksum: checksum,
    size: bytes.length,
  );
  AndroidUpdateService service(http.Client client) =>
      AndroidUpdateService(client: client, cacheDirectory: () async => folder);

  test(
    'downloads, checks contents and reuses the verified APK on retry',
    () async {
      var requests = 0;
      final updater = service(
        MockClient((request) async {
          requests++;
          expect(request.url, download);
          return http.Response.bytes(bytes, 200);
        }),
      );
      final progress = <int>[];
      final apk = await updater.download(
        update(),
        onProgress: (received, _) => progress.add(received),
      );
      expect(await apk.readAsBytes(), bytes);
      expect(progress.last, bytes.length);
      expect(await File('${apk.path}.part').exists(), isFalse);
      await updater.download(update());
      expect(requests, 1);
    },
  );

  test(
    'corrupt and incomplete downloads are removed and never sent to installer',
    () async {
      final updater = service(
        MockClient((_) async => http.Response.bytes(utf8.encode('wrong'), 200)),
      );
      await expectLater(updater.download(update()), throwsFormatException);
      expect(Directory('${folder.path}/updates').listSync(), isEmpty);
      final corrupt = service(
        MockClient((_) async => http.Response.bytes(bytes, 200)),
      );
      await expectLater(
        corrupt.download(update(hash: '0' * 64)),
        throwsFormatException,
      );
      expect(Directory('${folder.path}/updates').listSync(), isEmpty);
    },
  );

  test(
    'reads an official checksum sidecar when the release has no digest',
    () async {
      final updater = service(
        MockClient(
          (request) async => request.url.toString().endsWith('.sha256')
              ? http.Response('$digest  ${update().fileName}\n', 200)
              : http.Response.bytes(bytes, 200),
        ),
      );
      final apk = await updater.download(
        AndroidUpdate(
          version: '1.1.139',
          download: download,
          checksum: Uri.parse('$download.sha256'),
          size: bytes.length,
        ),
      );
      expect(await apk.readAsBytes(), bytes);
    },
  );

  test(
    'refuses an external source or missing integrity before downloading',
    () async {
      var requests = 0;
      final updater = service(
        MockClient((_) async {
          requests++;
          return http.Response('', 200);
        }),
      );
      await expectLater(
        updater.download(
          AndroidUpdate(
            version: '1.1.139',
            download: Uri.parse(
              'https://example.org/GestorUFU-1.1.139-android.apk',
            ),
            digest: digest,
          ),
        ),
        throwsFormatException,
      );
      await expectLater(
        updater.download(AndroidUpdate(version: '1.1.139', download: download)),
        throwsFormatException,
      );
      expect(requests, 0);
    },
  );

  test(
    'native installer outcomes distinguish permission, start and error',
    () async {
      const channel = MethodChannel('br.ufu.gestor.mobile/updates');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      var outcome = 'permission';
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'canInstall') return false;
        expect(call.arguments, {'path': 'synthetic.apk'});
        if (outcome == 'error')
          throw PlatformException(
            code: 'SIGNATURE_MISMATCH',
            message: 'Assinatura diferente.',
          );
        return outcome;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      const updater = AndroidUpdateService();
      expect(
        await updater.install(File('synthetic.apk')),
        AndroidInstallOutcome.needsPermission,
      );
      outcome = 'started';
      expect(
        await updater.install(File('synthetic.apk')),
        AndroidInstallOutcome.installerOpened,
      );
      outcome = 'error';
      await expectLater(
        updater.install(File('synthetic.apk')),
        throwsA(isA<PlatformException>()),
      );
    },
  );

  testWidgets('continues after install permission without downloading again', (
    tester,
  ) async {
    final updater = InstallerFlow();
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => showDialog<void>(
                context: context,
                builder: (_) =>
                    AndroidDownloadDialog(update: update(), updates: updater),
              ),
              child: const Text('Atualizar'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Atualizar'));
    await tester.pumpAndSettle();
    expect(find.text('Permita a instalação'), findsOneWidget);
    expect(updater.downloads, 1);
    expect(updater.installs, 1);
    updater.allowed = true;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(updater.downloads, 1);
    expect(updater.installs, 2);
    expect(find.byType(AndroidDownloadDialog), findsNothing);
  });
}
