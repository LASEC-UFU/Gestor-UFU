import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

const _channel = MethodChannel('br.ufu.gestor.mobile/local-security');

Future<List<int>> deriveLocalPassword(String password, List<int> salt) async {
  try {
    final result = await _channel.invokeMethod<Uint8List>('derivePassword', {
      'password': password,
      'salt': Uint8List.fromList(salt),
    });
    if (result == null || result.length != 32) {
      throw StateError('Verificador inválido.');
    }
    return result;
  } on MissingPluginException {
    // Older Android versions and host tests use the same established algorithm
    // on an isolate. The work never runs on the Flutter UI thread.
  } on PlatformException catch (error) {
    if (error.code != 'UNSUPPORTED') rethrow;
  }
  return compute(_deriveOnIsolate, {'password': password, 'salt': salt});
}

Future<List<int>> _deriveOnIsolate(Map<String, Object> values) async {
  final key =
      await Pbkdf2(
        macAlgorithm: Hmac.sha256(),
        iterations: 600000,
        bits: 256,
      ).deriveKeyFromPassword(
        password: values['password'] as String,
        nonce: values['salt'] as List<int>,
      );
  return key.extractBytes();
}
