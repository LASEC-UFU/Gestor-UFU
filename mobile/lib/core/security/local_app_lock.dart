import 'dart:convert';
import 'dart:math';

import 'package:cryptography/helpers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:local_auth/local_auth.dart';
import 'password_derivation.dart';

class AppBiometrics {
  final _auth = LocalAuthentication();
  Future<bool> available() async =>
      (await _auth.getAvailableBiometrics()).isNotEmpty;
  Future<bool> authenticate() => _auth.authenticate(
    localizedReason: 'Use sua impressão digital para entrar no Gestor UFU.',
    biometricOnly: true,
    persistAcrossBackgrounding: true,
  );
}

typedef PasswordDeriver =
    Future<List<int>> Function(String password, List<int> salt);

/// Protects this installation only. Pairing credentials and app data are separate.
class LocalAppLock extends ChangeNotifier {
  LocalAppLock({
    Future<String?> Function()? read,
    Future<void> Function(String)? write,
    AppBiometrics? biometrics,
    PasswordDeriver? derive,
    DateTime Function()? clock,
  }) : _read = read ?? _readVault,
       _write = write ?? _writeVault,
       _biometrics = biometrics ?? AppBiometrics(),
       _derive = derive ?? deriveLocalPassword,
       _clock = clock ?? DateTime.now;

  static const storageKey = 'remote.appLock.v1';
  static const _vault = FlutterSecureStorage();
  final Future<String?> Function() _read;
  final Future<void> Function(String) _write;
  final AppBiometrics _biometrics;
  final PasswordDeriver _derive;
  final DateTime Function() _clock;
  Map<String, dynamic>? _record;
  bool initialized = false, loading = true, busy = false, unlocked = false;
  bool biometricAvailable = false;
  String? error;
  bool _disposed = false;
  bool _foreground = true;
  int _lockGeneration = 0;

  bool get configured => _record != null;
  String get username => _record?['username'] as String? ?? '';
  bool get biometricEnabled => _record?['biometric'] == true;
  static Future<String?> _readVault() => _vault.read(key: storageKey);
  static Future<void> _writeVault(String value) =>
      _vault.write(key: storageKey, value: value);

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  Future<void> initialize() async {
    if (busy) return;
    loading = true;
    error = null;
    _notify();
    try {
      final raw = await _read();
      if (raw != null) {
        final value = jsonDecode(raw);
        if (value is! Map<String, dynamic> ||
            value['version'] != 1 ||
            value['username'] is! String ||
            (value['username'] as String).trim().isEmpty ||
            value['salt'] is! String ||
            value['verifier'] is! String ||
            base64Decode(value['salt'] as String).length != 32 ||
            base64Decode(value['verifier'] as String).length != 32 ||
            value['biometric'] is! bool) {
          throw const FormatException('Registro local inválido.');
        }
        _record = value;
      }
      try {
        biometricAvailable = await _biometrics.available();
      } catch (_) {
        biometricAvailable = false;
      }
      initialized = true;
    } catch (_) {
      initialized = false;
      error =
          'Não foi possível abrir a proteção local. Tente novamente; seus dados foram preservados.';
    } finally {
      loading = false;
      _notify();
    }
  }

  Future<void> _commit(Map<String, dynamic> record) async {
    await _write(jsonEncode(record));
    _record = record;
  }

  Future<bool> _perform(Future<void> Function() action) async {
    if (busy || !initialized) return false;
    busy = true;
    error = null;
    _notify();
    try {
      await action();
      return true;
    } on _LockFailure catch (failure) {
      error = failure.message;
      return false;
    } catch (_) {
      error = 'Não foi possível concluir. Tente novamente usando sua senha.';
      return false;
    } finally {
      busy = false;
      _notify();
    }
  }

  void _validatePassword(String password) {
    if (password.length < 8) {
      throw const _LockFailure('Use uma senha com pelo menos 8 caracteres.');
    }
  }

  Future<bool> create(String name, String password, {bool biometric = false}) =>
      _perform(() async {
        final generation = _lockGeneration;
        if (configured) {
          throw const _LockFailure('Já existe um acesso local neste aparelho.');
        }
        if (name.trim().length < 2) {
          throw const _LockFailure('Informe seu nome ou e-mail.');
        }
        _validatePassword(password);
        if (biometric &&
            (!biometricAvailable || !await _biometrics.authenticate())) {
          throw const _LockFailure(
            'Biometria não confirmada. Tente novamente ou use somente a senha.',
          );
        }
        final random = Random.secure();
        final salt = List<int>.generate(32, (_) => random.nextInt(256));
        final verifier = await _derive(password, salt);
        await _commit({
          'version': 1,
          'username': name.trim(),
          'salt': base64Encode(salt),
          'verifier': base64Encode(verifier),
          'biometric': biometric,
          'failures': 0,
          'lockUntil': 0,
        });
        unlocked = _foreground && generation == _lockGeneration;
      });

  Future<void> _verify(String name, String password) async {
    final record = _record;
    if (record == null) {
      throw const _LockFailure('Configure o acesso local primeiro.');
    }
    final until = record['lockUntil'] is int ? record['lockUntil'] as int : 0;
    if (_clock().millisecondsSinceEpoch < until) {
      throw const _LockFailure(
        'Muitas tentativas. Aguarde 30 segundos e tente novamente.',
      );
    }
    final candidate = await _derive(
      password,
      base64Decode(record['salt'] as String),
    );
    final matches = constantTimeBytesEquality.equals(
      candidate,
      base64Decode(record['verifier'] as String),
    );
    if (name.trim().toLowerCase() != username.toLowerCase() || !matches) {
      final failures =
          (record['failures'] is int ? record['failures'] as int : 0) + 1;
      await _commit({
        ...record,
        'failures': failures >= 5 ? 0 : failures,
        'lockUntil': failures >= 5
            ? _clock().add(const Duration(seconds: 30)).millisecondsSinceEpoch
            : 0,
      });
      throw const _LockFailure('Nome ou senha inválidos.');
    }
  }

  Future<bool> unlock(String name, String password, {bool? biometric}) =>
      _perform(() async {
        final generation = _lockGeneration;
        await _verify(name, password);
        final enable = biometric ?? biometricEnabled;
        if (enable &&
            !biometricEnabled &&
            (!biometricAvailable || !await _biometrics.authenticate())) {
          throw const _LockFailure(
            'Biometria não confirmada. Você pode entrar somente com a senha.',
          );
        }
        await _commit({
          ..._record!,
          'biometric': enable,
          'failures': 0,
          'lockUntil': 0,
        });
        unlocked = _foreground && generation == _lockGeneration;
      });

  Future<bool> unlockBiometric() => _perform(() async {
    final generation = _lockGeneration;
    if (!biometricEnabled ||
        !biometricAvailable ||
        !await _biometrics.authenticate()) {
      throw const _LockFailure(
        'Biometria não confirmada. Use sua senha ou tente novamente.',
      );
    }
    await _commit({..._record!, 'failures': 0, 'lockUntil': 0});
    unlocked = _foreground && generation == _lockGeneration;
  });

  Future<bool> changePassword(
    String current,
    String next, {
    required bool biometric,
  }) => _perform(() async {
    await _verify(username, current);
    _validatePassword(next);
    if (biometric &&
        !biometricEnabled &&
        (!biometricAvailable || !await _biometrics.authenticate())) {
      throw const _LockFailure('Confirme a biometria antes de ativá-la.');
    }
    final random = Random.secure();
    final salt = List<int>.generate(32, (_) => random.nextInt(256));
    await _commit({
      ..._record!,
      'salt': base64Encode(salt),
      'verifier': base64Encode(await _derive(next, salt)),
      'biometric': biometric,
      'failures': 0,
      'lockUntil': 0,
    });
  });

  void setForeground(bool value) {
    _foreground = value;
    if (!value) lock();
  }

  void lock() {
    _lockGeneration++;
    unlocked = false;
    error = null;
    _notify();
  }
}

class _LockFailure implements Exception {
  const _LockFailure(this.message);
  final String message;
}
