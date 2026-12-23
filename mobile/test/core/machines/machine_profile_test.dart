import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/core/machines/machine_profile.dart';

MachineProfile profile({
  bool nonExpiring = true,
  bool remember = true,
  DateTime? expiry,
}) => MachineProfile(
  machineId: 'synthetic-host',
  displayName: 'Casa',
  host: '200::1',
  port: 443,
  fingerprint: List.filled(64, 'a').join(),
  deviceId: 'synthetic-device',
  token: 'synthetic-credential',
  expiresAt: expiry,
  transport: 'yggdrasil',
  nonExpiring: nonExpiring,
  remember: remember,
);

void main() {
  test('metadados preservam validade permanente sem conceder sessão', () {
    final restored = MachineProfile.fromJson(profile().toJson());
    expect(restored.expiresAt, isNull);
    expect(restored.nonExpiring, isTrue);
    expect(
      restored.credentialValid,
      isFalse,
    ); // Metadata alone grants no session.
  });
  test('não manter conectado omite credencial persistida', () {
    final source = profile(remember: false);
    expect(source.credentialValid, isTrue);
    final restored = MachineProfile.fromJson(source.toJson());
    expect(restored.token, isEmpty);
    expect(restored.credentialValid, isFalse);
  });
  test('data ausente sem opção permanente falha fechado', () {
    expect(profile(nonExpiring: false).credentialValid, isFalse);
    expect(
      profile(nonExpiring: false, expiry: DateTime.utc(2000)).credentialValid,
      isFalse,
    );
  });
}
