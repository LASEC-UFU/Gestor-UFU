import 'dart:async';
import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/core/security/local_app_lock.dart';

class FakeBiometrics extends AppBiometrics {
  bool supported = true, accepted = true;
  int challenges = 0;
  @override
  Future<bool> available() async => supported;
  @override
  Future<bool> authenticate() async {
    challenges++;
    return accepted;
  }
}

// Synthetic deterministic stand-in for the native password derivation provider.
Future<List<int>> fakeDerive(String password, List<int> salt) async =>
    sha256.convert([...salt, ...utf8.encode(password)]).bytes;

void main() {
  late Map<String, String> vault;
  late FakeBiometrics biometrics;
  late DateTime now;
  LocalAppLock make({PasswordDeriver derive = fakeDerive}) => LocalAppLock(
    read: () async => vault[LocalAppLock.storageKey],
    write: (value) async {
      vault[LocalAppLock.storageKey] = value;
    },
    biometrics: biometrics,
    derive: derive,
    clock: () => now,
  );
  setUp(() {
    vault = {'paired-computer': 'synthetic-preserved'};
    biometrics = FakeBiometrics();
    now = DateTime(2026, 12, 26);
  });

  test(
    'registers locally without storing the password or changing pairings',
    () async {
      final lock = make();
      await lock.initialize();
      expect(await lock.create('Pessoa', 'senha-sintetica'), isTrue);
      expect(lock.unlocked, isTrue);
      expect(
        vault[LocalAppLock.storageKey],
        isNot(contains('senha-sintetica')),
      );
      expect(vault['paired-computer'], 'synthetic-preserved');
      final reopened = make();
      await reopened.initialize();
      expect(reopened.unlocked, isFalse);
      expect(reopened.username, 'Pessoa');
      expect(await reopened.unlock('Pessoa', 'incorreta'), isFalse);
      expect(reopened.unlocked, isFalse);
      expect(await reopened.unlock('pessoa', 'senha-sintetica'), isTrue);
      expect(await reopened.create('Outra', 'senha-sintetica'), isFalse);
    },
  );

  test(
    'biometric enrollment and unlock require a successful system challenge',
    () async {
      final lock = make();
      await lock.initialize();
      biometrics.accepted = false;
      expect(
        await lock.create('Pessoa', 'senha-sintetica', biometric: true),
        isFalse,
      );
      expect(lock.configured, isFalse);
      biometrics.accepted = true;
      expect(
        await lock.create('Pessoa', 'senha-sintetica', biometric: true),
        isTrue,
      );
      lock.lock();
      biometrics.accepted = false;
      expect(await lock.unlockBiometric(), isFalse);
      expect(lock.unlocked, isFalse);
      biometrics.accepted = true;
      expect(await lock.unlockBiometric(), isTrue);
      expect(biometrics.challenges, 4);
    },
  );

  test(
    'password remains usable without biometrics and can disable enrollment',
    () async {
      final lock = make();
      await lock.initialize();
      await lock.create('Pessoa', 'senha-sintetica', biometric: true);
      lock.lock();
      biometrics.supported = false;
      expect(
        await lock.unlock('Pessoa', 'senha-sintetica', biometric: false),
        isTrue,
      );
      expect(lock.biometricEnabled, isFalse);
      lock.lock();
      expect(await lock.unlockBiometric(), isFalse);
      expect(await lock.unlock('Pessoa', 'senha-sintetica'), isTrue);
    },
  );

  test(
    'corrupt or unavailable secure storage never opens or overwrites access',
    () async {
      vault[LocalAppLock.storageKey] = '{invalid';
      final lock = make();
      await lock.initialize();
      expect(lock.initialized, isFalse);
      expect(await lock.create('Pessoa', 'senha-sintetica'), isFalse);
      expect(vault[LocalAppLock.storageKey], '{invalid');
      expect(lock.unlocked, isFalse);
    },
  );

  test(
    'temporary failure limit persists across restart and permits later retry',
    () async {
      final lock = make();
      await lock.initialize();
      await lock.create('Pessoa', 'senha-sintetica');
      lock.lock();
      for (var i = 0; i < 5; i++) {
        expect(await lock.unlock('Pessoa', 'incorreta'), isFalse);
      }
      final reopened = make();
      await reopened.initialize();
      expect(await reopened.unlock('Pessoa', 'senha-sintetica'), isFalse);
      now = now.add(const Duration(seconds: 31));
      expect(await reopened.unlock('Pessoa', 'senha-sintetica'), isTrue);
    },
  );

  test(
    'pending password verification cannot reopen an app locked in background',
    () async {
      final setup = make();
      await setup.initialize();
      await setup.create('Pessoa', 'senha-sintetica');
      final pending = Completer<List<int>>();
      final lock = make(derive: (_, _) => pending.future);
      await lock.initialize();
      final action = lock.unlock('Pessoa', 'senha-sintetica');
      await Future<void>.delayed(Duration.zero);
      lock.setForeground(false);
      final record = jsonDecode(vault[LocalAppLock.storageKey]!) as Map;
      pending.complete(base64Decode(record['verifier'] as String));
      await action;
      expect(lock.unlocked, isFalse);
      lock.setForeground(true);
      expect(lock.unlocked, isFalse);
    },
  );

  test(
    'password change confirms the old secret and preserves unrelated data',
    () async {
      final lock = make();
      await lock.initialize();
      await lock.create('Pessoa', 'senha-sintetica');
      expect(
        await lock.changePassword(
          'incorreta',
          'nova-senha-sintetica',
          biometric: false,
        ),
        isFalse,
      );
      expect(
        await lock.changePassword(
          'senha-sintetica',
          'nova-senha-sintetica',
          biometric: false,
        ),
        isTrue,
      );
      lock.lock();
      expect(await lock.unlock('Pessoa', 'senha-sintetica'), isFalse);
      expect(await lock.unlock('Pessoa', 'nova-senha-sintetica'), isTrue);
      expect(vault['paired-computer'], 'synthetic-preserved');
    },
  );
}
