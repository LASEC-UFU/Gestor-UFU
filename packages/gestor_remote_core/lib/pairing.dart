import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:crypto/crypto.dart';

String randomSecret() => base64UrlEncode(
  List<int>.generate(32, (_) => Random.secure().nextInt(256)),
).replaceAll('=', '');

String newDeviceId() {
  final b = List<int>.generate(16, (_) => Random.secure().nextInt(256));
  b[6] = (b[6] & 15) | 64;
  b[8] = (b[8] & 63) | 128;
  final h = b.map((n) => n.toRadixString(16).padLeft(2, '0')).join();
  return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
}

bool validId(String value) => RegExp(
  r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
).hasMatch(value);

/// Physical QR scanning is the out-of-band trust anchor for this TLS pin.
/// It contains a one-use invitation, never a permanent access token/password.
final class PairingInvite {
  PairingInvite({
    required this.machineId,
    required this.displayName,
    required this.host,
    required this.port,
    required this.fingerprint,
    required this.invitation,
    required this.expiresAt,
    required this.transport,
  }) {
    final ip = InternetAddress.tryParse(host);
    if (!validId(machineId) ||
        displayName.trim().isEmpty ||
        displayName.length > 80 ||
        ip == null ||
        ip.isMulticast ||
        ip.address == '0.0.0.0' ||
        ip.address == '::' ||
        port < 1 ||
        port > 65535 ||
        !RegExp(r'^[a-f0-9]{64}$').hasMatch(fingerprint) ||
        !RegExp(r'^[A-Za-z0-9_-]{43}$').hasMatch(invitation) ||
        !{'direct', 'yggdrasil'}.contains(transport)) {
      throw const FormatException('Convite de pareamento inválido.');
    }
    if (transport == 'yggdrasil' &&
        (ip.type != InternetAddressType.IPv6 || ip.rawAddress[0] != 2)) {
      throw const FormatException('O destino não é um endereço Yggdrasil.');
    }
  }
  final String machineId, displayName, host, fingerprint, invitation, transport;
  final int port;
  final DateTime expiresAt;
  Map<String, Object> toJson() => {
    'version': 1,
    'machineId': machineId,
    'displayName': displayName,
    'host': host,
    'port': port,
    'fingerprint': fingerprint,
    'invitation': invitation,
    'expiresAt': expiresAt.toUtc().toIso8601String(),
    'transport': transport,
  };
  String encode() =>
      'gestor-ufu://pair?v=1&data=${base64UrlEncode(utf8.encode(jsonEncode(toJson())))}';
  static PairingInvite decode(String text, {DateTime? now}) {
    if (text.length > 4096) throw const FormatException('QR muito grande.');
    final uri = Uri.parse(text);
    if (uri.scheme != 'gestor-ufu' ||
        uri.host != 'pair' ||
        uri.queryParameters['v'] != '1') {
      throw const FormatException('Este QR não é um convite do Gestor UFU.');
    }
    final data =
        jsonDecode(
              utf8.decode(base64Url.decode(uri.queryParameters['data'] ?? '')),
            )
            as Map;
    if (data['version'] != 1)
      throw const FormatException('Versão desconhecida do convite.');
    final invite = PairingInvite(
      machineId: data['machineId'] as String,
      displayName: data['displayName'] as String,
      host: data['host'] as String,
      port: data['port'] as int,
      fingerprint: data['fingerprint'] as String,
      invitation: data['invitation'] as String,
      expiresAt: DateTime.parse(data['expiresAt'] as String),
      transport: data['transport'] as String,
    );
    final clock = now ?? DateTime.now();
    if (!invite.expiresAt.isAfter(clock) ||
        invite.expiresAt.isAfter(clock.add(const Duration(minutes: 6)))) {
      throw const FormatException(
        'Convite expirado ou relógio incorreto. Gere outro QR no computador.',
      );
    }
    return invite;
  }
}

abstract interface class PairingStore {
  Future<String?> read();
  Future<void> write(String value);
}

/// Local host enrollment. Only digests of individual bearer credentials persist.
/// Calls are serialized by the API owner; invite consumption happens before I/O.
final class PairingAuthority {
  PairingAuthority(this.store, {DateTime Function()? clock})
    : now = clock ?? DateTime.now;
  final PairingStore store;
  final DateTime Function() now;
  String? _inviteDigest;
  DateTime? _inviteExpiry;
  bool _inviteNonExpiring = false;
  String? _machineId;
  String _name = 'Meu computador';
  final Map<String, Map<String, dynamic>> _devices = {};
  Future<void> _writes = Future<void>.value();
  String get machineId =>
      _machineId ?? (throw StateError('Matrícula não inicializada.'));
  String get displayName => _name;
  List<Map<String, Object?>> get devices => _devices.entries
      .map(
        (e) => {
          'id': e.key,
          'name': e.value['name'],
          'expiresAt': e.value['expiresAt'],
          'nonExpiring': e.value['nonExpiring'] == true,
          'revoked': e.value['revoked'] == true,
        },
      )
      .toList();
  Future<void> load() async {
    final raw = await store.read();
    if (raw == null) {
      _machineId = newDeviceId();
      await _persist();
      return;
    }
    final data = jsonDecode(raw) as Map;
    if (data['version'] != 1 || !validId(data['machineId'] as String)) {
      throw const FormatException(
        'Identidade local inválida. Não foi substituída.',
      );
    }
    _machineId = data['machineId'] as String;
    _name = data['name'] as String;
    _devices.addAll(
      (data['devices'] as Map).map(
        (key, value) =>
            MapEntry(key as String, Map<String, dynamic>.from(value as Map)),
      ),
    );
  }

  Future<void> _persist() {
    final snapshot = jsonEncode({
      'version': 1,
      'machineId': machineId,
      'name': _name,
      'devices': _devices,
    });
    final result = _writes.then((_) => store.write(snapshot));
    _writes = result.catchError((Object _) {});
    return result;
  }

  Future<void> rename(String value) async {
    if (value.trim().isEmpty || value.trim().length > 80)
      throw ArgumentError('Nome inválido.');
    _name = value.trim();
    await _persist();
  }

  PairingInvite invite({
    required String host,
    required int port,
    required String fingerprint,
    required String transport,
    bool nonExpiringCredential = false,
  }) {
    final secret = randomSecret();
    final expiry = now().add(const Duration(minutes: 5));
    final result = PairingInvite(
      machineId: machineId,
      displayName: _name,
      host: host,
      port: port,
      fingerprint: fingerprint,
      invitation: secret,
      expiresAt: expiry,
      transport: transport,
    );
    _inviteDigest = sha256.convert(utf8.encode(secret)).toString();
    _inviteExpiry = expiry;
    _inviteNonExpiring = nonExpiringCredential;
    return result;
  }

  void cancelInvite() {
    _inviteDigest = null;
    _inviteExpiry = null;
    _inviteNonExpiring = false;
  }

  Future<Map<String, Object?>> enroll({
    required String invitation,
    required String deviceId,
    required String deviceName,
  }) async {
    if (!validId(deviceId) ||
        deviceName.trim().isEmpty ||
        deviceName.length > 80 ||
        invitation.length > 100 ||
        _inviteDigest == null ||
        _inviteExpiry?.isAfter(now()) != true ||
        sha256.convert(utf8.encode(invitation)).toString() != _inviteDigest) {
      throw const FormatException(
        'Convite inválido, expirado ou já utilizado.',
      );
    }
    final nonExpiring = _inviteNonExpiring;
    cancelInvite();
    final token = randomSecret();
    final expiry = nonExpiring ? null : now().add(const Duration(days: 30));
    final previous = _devices[deviceId];
    _devices[deviceId] = {
      'name': deviceName.trim(),
      'digest': sha256.convert(utf8.encode(token)).toString(),
      'expiresAt': expiry?.toUtc().toIso8601String(),
      'nonExpiring': nonExpiring,
      'revoked': false,
    };
    try {
      await _persist();
    } catch (_) {
      if (previous == null) {
        _devices.remove(deviceId);
      } else {
        _devices[deviceId] = previous;
      }
      rethrow;
    }
    return {
      'machineId': machineId,
      'displayName': _name,
      'deviceId': deviceId,
      'token': token,
      'expiresAt': expiry?.toUtc().toIso8601String(),
      'nonExpiring': nonExpiring,
    };
  }

  bool authorized({
    required String machine,
    required String device,
    required String token,
  }) {
    if (machine != machineId || token.length > 100) return false;
    final record = _devices[device];
    if (record == null || record['revoked'] == true) return false;
    if (record['nonExpiring'] != true) {
      final expiry = DateTime.tryParse(record['expiresAt']?.toString() ?? '');
      if (expiry == null || !expiry.isAfter(now())) return false;
    }
    final actual = sha256.convert(utf8.encode(token)).bytes;
    final expected = record['digest'];
    if (expected is! String || !RegExp(r'^[a-f0-9]{64}$').hasMatch(expected))
      return false;
    final candidate = actual
        .map((n) => n.toRadixString(16).padLeft(2, '0'))
        .join();
    var delta = 0;
    for (var i = 0; i < expected.length; i++) {
      delta |= expected.codeUnitAt(i) ^ candidate.codeUnitAt(i);
    }
    return expected.length == candidate.length && delta == 0;
  }

  Future<void> revoke(String id) async {
    final record = _devices[id];
    if (record == null) return;
    record['revoked'] = true; // Deny in memory even if storage fails.
    await _persist();
  }
}
