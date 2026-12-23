import 'dart:convert';
import 'package:test/test.dart';
import 'package:gestor_remote_core/pairing.dart';

final class MemoryStore implements PairingStore {
  String? value;
  bool fail = false;
  @override
  Future<String?> read() async => value;
  @override
  Future<void> write(String value) async {
    if (fail) throw StateError('Synthetic disk failure');
    this.value = value;
  }
}

void main() {
  final pin = List.filled(64, 'a').join();
  late MemoryStore store;
  late PairingAuthority authority;
  late DateTime now;
  PairingInvite invite() => authority.invite(
    host: '200::1',
    port: 443,
    fingerprint: pin,
    transport: 'yggdrasil',
  );
  Future<Map<String, Object?>> enroll(PairingInvite qr, String id) =>
      authority.enroll(
        invitation: qr.invitation,
        deviceId: id,
        deviceName: 'Celular sintético',
      );
  setUp(() async {
    now = DateTime.utc(2026, 12, 23, 12);
    store = MemoryStore();
    authority = PairingAuthority(store, clock: () => now);
    await authority.load();
  });
  test('identidade UUID persistente e independente por computador', () async {
    expect(validId(authority.machineId), isTrue);
    final restored = PairingAuthority(store);
    await restored.load();
    final other = PairingAuthority(MemoryStore());
    await other.load();
    expect(restored.machineId, authority.machineId);
    expect(other.machineId, isNot(authority.machineId));
  });
  test('QR físico preserva pin, endereço e prazo', () {
    final qr = invite();
    final decoded = PairingInvite.decode(qr.encode(), now: now);
    expect(decoded.machineId, authority.machineId);
    expect(decoded.fingerprint, pin);
    expect(decoded.invitation, qr.invitation);
  });
  test('não aceita QR vencido nem token de outro formato', () {
    final qr = invite();
    expect(
      () => PairingInvite.decode(
        qr.encode(),
        now: now.add(const Duration(minutes: 6)),
      ),
      throwsFormatException,
    );
    expect(
      () => PairingInvite.decode('https://example.invalid'),
      throwsFormatException,
    );
  });
  test('não aceita IPv4/LAN declarado como overlay', () {
    expect(
      () => authority.invite(
        host: '192.168.1.1',
        port: 443,
        fingerprint: pin,
        transport: 'yggdrasil',
      ),
      throwsFormatException,
    );
  });
  test('convite permite somente um consumidor concorrente', () async {
    final qr = invite();
    final first = enroll(qr, newDeviceId());
    await expectLater(enroll(qr, newDeviceId()), throwsFormatException);
    expect((await first)['token'], isNotEmpty);
  });
  test(
    'credencial tem vínculo ao computador e dispositivo e só digest persiste',
    () async {
      final id = newDeviceId();
      final session = await enroll(invite(), id);
      final token = session['token'] as String;
      expect(store.value, isNot(contains(token)));
      expect(
        authority.authorized(
          machine: authority.machineId,
          device: id,
          token: token,
        ),
        isTrue,
      );
      expect(
        authority.authorized(machine: newDeviceId(), device: id, token: token),
        isFalse,
      );
      expect(
        authority.authorized(
          machine: authority.machineId,
          device: newDeviceId(),
          token: token,
        ),
        isFalse,
      );
      expect(
        authority.authorized(
          machine: authority.machineId,
          device: id,
          token: randomSecret(),
        ),
        isFalse,
      );
    },
  );
  test('máquina B não aceita token de A', () async {
    final id = newDeviceId();
    final session = await enroll(invite(), id);
    final other = PairingAuthority(MemoryStore());
    await other.load();
    final otherInvite = other.invite(host: '200::2', port: 443,
      fingerprint: pin, transport: 'yggdrasil');
    final otherCredential = await other.enroll(invitation: otherInvite.invitation,
      deviceId: id, deviceName: 'Mesmo celular na máquina B');
    expect(other.authorized(machine: other.machineId, device: id,
      token: otherCredential['token'] as String), isTrue);
    expect(
      other.authorized(
        machine: other.machineId,
        device: id,
        token: session['token'] as String,
      ),
      isFalse,
    );
    expect(authority.authorized(machine: authority.machineId, device: id,
      token: otherCredential['token'] as String), isFalse);
  });
  test('revogação persiste e não ressuscita no reinício', () async {
    final id = newDeviceId();
    final session = await enroll(invite(), id);
    await authority.revoke(id);
    final restored = PairingAuthority(store, clock: () => now);
    await restored.load();
    expect(
      restored.authorized(
        machine: authority.machineId,
        device: id,
        token: session['token'] as String,
      ),
      isFalse,
    );
  });
  test('credencial expirada é negada', () async {
    final id = newDeviceId();
    final session = await enroll(invite(), id);
    now = now.add(const Duration(days: 31));
    expect(
      authority.authorized(
        machine: authority.machineId,
        device: id,
        token: session['token'] as String,
      ),
      isFalse,
    );
  });
  test(
    'novo convite invalida o anterior; fechar o QR também invalida',
    () async {
      final old = invite();
      final current = invite();
      await expectLater(enroll(old, newDeviceId()), throwsFormatException);
      authority.cancelInvite();
      await expectLater(enroll(current, newDeviceId()), throwsFormatException);
    },
  );
  test(
    'erro na persistência não emite credencial nem reutiliza convite',
    () async {
      final qr = invite();
      store.fail = true;
      await expectLater(enroll(qr, newDeviceId()), throwsStateError);
      expect(authority.devices, isEmpty);
      store.fail = false;
      await expectLater(enroll(qr, newDeviceId()), throwsFormatException);
    },
  );
  test('identidade danificada não é silenciosamente substituída', () async {
    store.value = jsonEncode({'version': 1, 'machineId': 'invalid'});
    await expectLater(PairingAuthority(store).load(), throwsFormatException);
    expect(store.value, contains('invalid'));
  });
  test(
    'vínculo sem expiração sobrevive a anos e permanece revogável',
    () async {
      final qr = authority.invite(
        host: '200::1',
        port: 443,
        fingerprint: pin,
        transport: 'yggdrasil',
        nonExpiringCredential: true,
      );
      final id = newDeviceId();
      final credential = await enroll(qr, id);
      expect(credential['expiresAt'], isNull);
      expect(credential['nonExpiring'], isTrue);
      now = now.add(const Duration(days: 3650));
      final restored = PairingAuthority(store, clock: () => now);
      await restored.load();
      expect(
        restored.authorized(
          machine: authority.machineId,
          device: id,
          token: credential['token'] as String,
        ),
        isTrue,
      );
      await restored.revoke(id);
      expect(
        restored.authorized(
          machine: authority.machineId,
          device: id,
          token: credential['token'] as String,
        ),
        isFalse,
      );
    },
  );
  test(
    'QR de vínculo sem expiração continua expirando em cinco minutos',
    () async {
      final qr = authority.invite(
        host: '200::1',
        port: 443,
        fingerprint: pin,
        transport: 'yggdrasil',
        nonExpiringCredential: true,
      );
      now = now.add(const Duration(minutes: 6));
      await expectLater(enroll(qr, newDeviceId()), throwsFormatException);
    },
  );
  test(
    'ausência de validade não vira vínculo permanente por acidente',
    () async {
      final id = newDeviceId();
      final credential = await enroll(invite(), id);
      final data = jsonDecode(store.value!) as Map<String, dynamic>;
      ((data['devices'] as Map)[id] as Map).remove('expiresAt');
      store.value = jsonEncode(data);
      final restored = PairingAuthority(store, clock: () => now);
      await restored.load();
      expect(
        restored.authorized(
          machine: authority.machineId,
          device: id,
          token: credential['token'] as String,
        ),
        isFalse,
      );
    },
  );
}
