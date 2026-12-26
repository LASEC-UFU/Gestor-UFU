import 'dart:typed_data';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/core/security/password_derivation.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('br.ufu.gestor.mobile/local-security');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test('uses the native background derivation contract', () async {
    final salt = List<int>.generate(32, (i) => i);
    final result = Uint8List.fromList(List<int>.generate(32, (i) => 31 - i));
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'derivePassword');
      expect(call.arguments, {
        'password': 'synthetic-test-password',
        'salt': Uint8List.fromList(salt),
      });
      return result;
    });
    expect(await deriveLocalPassword('synthetic-test-password', salt), result);
  });

  test(
    'the compatibility provider matches the established PBKDF2 format',
    () async {
      messenger.setMockMethodCallHandler(
        channel,
        (_) async => throw PlatformException(code: 'UNSUPPORTED'),
      );
      final result = await deriveLocalPassword(
        'synthetic-test-password',
        List<int>.generate(32, (i) => i),
      );
      expect(
        result.map((n) => n.toRadixString(16).padLeft(2, '0')).join(),
        '1b65072d5be59d19f43fdfae246b700c9c0d52b4f11db1aaf41dabcc56fe4d53',
      );
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );
}
