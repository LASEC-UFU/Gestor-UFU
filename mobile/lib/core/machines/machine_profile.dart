import 'dart:convert';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:gestor_remote_core/pairing.dart';

final class MachineProfile {
  const MachineProfile({
    required this.machineId,
    required this.displayName,
    required this.host,
    required this.port,
    required this.fingerprint,
    required this.deviceId,
    required this.token,
    required this.expiresAt,
    required this.transport,
    this.remember = true,
    this.nonExpiring = false,
  });
  final String machineId,
      displayName,
      host,
      fingerprint,
      deviceId,
      token,
      transport;
  final int port;
  final DateTime? expiresAt;
  final bool nonExpiring;
  final bool remember;
  bool get credentialValid =>
      token.isNotEmpty &&
      (nonExpiring || expiresAt?.isAfter(DateTime.now()) == true);
  Map<String, Object?> toJson() => {
    'machineId': machineId,
    'displayName': displayName,
    'host': host,
    'port': port,
    'fingerprint': fingerprint,
    'deviceId': deviceId,
    // Serialized machine metadata must never carry an access credential.
    'expiresAt': expiresAt?.toUtc().toIso8601String(),
    'nonExpiring': nonExpiring,
    'transport': transport,
    'remember': remember,
  };
  factory MachineProfile.fromJson(Map<String, dynamic> data) => MachineProfile(
    machineId: data['machineId'] as String,
    displayName: data['displayName'] as String,
    host: data['host'] as String,
    port: data['port'] as int,
    fingerprint: data['fingerprint'] as String,
    deviceId: data['deviceId'] as String,
    token: data['token'] as String? ?? '',
    expiresAt: DateTime.tryParse(data['expiresAt']?.toString() ?? ''),
    nonExpiring: data['nonExpiring'] == true,
    transport: data['transport'] as String,
    remember: data['remember'] == true,
  );
}

final class LocalMachineDirectory {
  const LocalMachineDirectory();
  static const _vault = FlutterSecureStorage();
  static const _key = 'remote.pairedMachines.v2';
  static const _legacyKey = 'remote.pairedMachines.v1';
  static String _credentialKey(String machineId) =>
      'remote.machineCredential.v1.$machineId';
  Future<List<MachineProfile>> load() async {
    final raw = await _vault.read(key: _key);
    if (raw == null) {
      final legacy = await _vault.read(key: _legacyKey);
      if (legacy == null) return [];
      final profiles = (jsonDecode(legacy) as List)
          .map(
            (e) => MachineProfile.fromJson(Map<String, dynamic>.from(e as Map)),
          )
          .toList();
      await save(profiles);
      await _vault.delete(key: _legacyKey);
      return profiles;
    }
    final document = jsonDecode(raw) as Map;
    if (document['schemaVersion'] != 2)
      throw const FormatException('Versão de catálogo desconhecida.');
    final profiles = <MachineProfile>[];
    for (final row in document['machines'] as List) {
      final metadata = Map<String, dynamic>.from(row as Map)..['token'] = '';
      if (metadata['remember'] == true) {
        final secret = await _vault.read(
          key: _credentialKey(metadata['machineId'] as String),
        );
        if (secret != null) {
          final credential = jsonDecode(secret) as Map;
          // A partial write or changed catalog entry cannot move a credential
          // to another machine, installation or enrolled certificate.
          if (credential['version'] == 1 &&
              credential['machineId'] == metadata['machineId'] &&
              credential['deviceId'] == metadata['deviceId'] &&
              credential['fingerprint'] == metadata['fingerprint']) {
            metadata['token'] = credential['token'];
          }
        }
      }
      profiles.add(MachineProfile.fromJson(metadata));
    }
    return profiles;
  }

  Future<void> save(List<MachineProfile> profiles) async {
    final previous = await _vault.read(key: _key);
    final oldRows = previous == null
        ? <dynamic>[]
        : (jsonDecode(previous) as Map)['machines'] as List;
    for (final profile in profiles) {
      if (profile.remember && profile.token.isNotEmpty) {
        await _vault.write(
          key: _credentialKey(profile.machineId),
          value: jsonEncode({
            'version': 1,
            'machineId': profile.machineId,
            'deviceId': profile.deviceId,
            'fingerprint': profile.fingerprint,
            'token': profile.token,
          }),
        );
      } else {
        await _vault.delete(key: _credentialKey(profile.machineId));
      }
    }
    await _vault.write(
      key: _key,
      value: jsonEncode({
        'schemaVersion': 2,
        'machines': profiles.map((p) => p.toJson()).toList(),
      }),
    );
    final remaining = profiles.map((p) => p.machineId).toSet();
    for (final row in oldRows) {
      final id = (row as Map)['machineId'] as String;
      if (!remaining.contains(id)) await _vault.delete(key: _credentialKey(id));
    }
  }

  Future<String> deviceId() async {
    final existing = await _vault.read(key: 'remote.installationId.v1');
    if (existing != null && validId(existing)) return existing;
    if (existing != null)
      throw const FormatException(
        'Identidade do celular inválida; ela não foi substituída.',
      );
    final id = newDeviceId();
    await _vault.write(key: 'remote.installationId.v1', value: id);
    return id;
  }
}
