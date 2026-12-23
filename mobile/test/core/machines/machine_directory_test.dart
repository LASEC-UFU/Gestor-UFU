import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:mobile/core/machines/machine_profile.dart';

MachineProfile fixture({bool remember = true}) => MachineProfile(
  machineId: 'synthetic-host',
  displayName: 'Casa',
  host: '200::1',
  port: 443,
  fingerprint: List.filled(64, 'a').join(),
  deviceId: 'synthetic-phone',
  token: 'synthetic-secret',
  expiresAt: null,
  transport: 'yggdrasil',
  nonExpiring: true,
  remember: remember,
);
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const vault = FlutterSecureStorage();
  const directory = LocalMachineDirectory();
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));
  test(
    'catálogo não contém segredo e sessão é restaurada pelo cofre separado',
    () async {
      await directory.save([fixture()]);
      expect(
        await vault.read(key: 'remote.pairedMachines.v2'),
        isNot(contains('synthetic-secret')),
      );
      expect((await directory.load()).single.credentialValid, isTrue);
    },
  );
  test('sem Manter conectado não persiste credencial individual', () async {
    await directory.save([fixture(remember: false)]);
    expect(
      await vault.read(key: 'remote.machineCredential.v1.synthetic-host'),
      isNull,
    );
    expect((await directory.load()).single.credentialValid, isFalse);
  });
  test(
    'catálogo com identidade alterada não reutiliza credencial de outro vínculo',
    () async {
      await directory.save([fixture()]);
      final data =
          jsonDecode((await vault.read(key: 'remote.pairedMachines.v2'))!)
              as Map;
      ((data['machines'] as List).single as Map)['deviceId'] = 'other-phone';
      await vault.write(
        key: 'remote.pairedMachines.v2',
        value: jsonEncode(data),
      );
      expect((await directory.load()).single.credentialValid, isFalse);
    },
  );
  test(
    'migra formato inicial sem perder credencial e apaga registro antigo',
    () async {
      final legacy = fixture().toJson()..['token'] = 'synthetic-secret';
      FlutterSecureStorage.setMockInitialValues({
        'remote.pairedMachines.v1': jsonEncode([legacy]),
      });
      expect((await directory.load()).single.credentialValid, isTrue);
      expect(await vault.read(key: 'remote.pairedMachines.v1'), isNull);
      expect(
        await vault.read(key: 'remote.pairedMachines.v2'),
        isNot(contains('synthetic-secret')),
      );
    },
  );
}
