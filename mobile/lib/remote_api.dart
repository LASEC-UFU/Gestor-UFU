import 'dart:convert';
import 'dart:io';
import 'features/agent/conversation_snapshot.dart';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:gestor_remote_core/pairing.dart';
import 'core/machines/machine_profile.dart';
import 'core/session/machine_session_manager.dart';
import 'core/network/native_ygg_transport.dart';
import 'core/network/remote_socket.dart';
import 'core/network/pairing_failure.dart';

class RemoteApi implements MachineSession {
  RemoteApi({
    required this.host,
    required this.port,
    required this.token,
    required this.fingerprint,
    this.machineId,
    this.deviceId,
    this.transport = 'direct',
  });
  final String host;
  final int port;
  final String token;
  final String fingerprint;
  final String? machineId, deviceId;
  final String transport;
  // A probe and an active view of the same machine must not close each other's
  // native connections. The actual machineId still travels in authenticated headers.
  final String _nativeBindingId = newDeviceId();
  bool _closed = false;
  int pendingMutations = 0;
  final _clients = <HttpClient>{};
  final _sockets = <RemoteSocket>{};
  @override
  MachineContext get context => MachineContext(
    ownerRef: deviceId ?? 'legacy',
    machineId: machineId ?? '$host:$port',
  );
  @override
  Future<void> close() async {
    _closed = true;
    for (final client in _clients.toList()) {
      client.close(force: true);
    }
    _clients.clear();
    for (final socket in _sockets.toList()) {
      await socket.close();
    }
    _sockets.clear();
    if (transport == 'yggdrasil') {
      await NativeYggTransport.instance.disconnectMachine(_nativeBindingId);
    }
  }

  factory RemoteApi.forMachine(MachineProfile p) => RemoteApi(
    host: p.host,
    port: p.port,
    token: p.token,
    fingerprint: p.fingerprint,
    machineId: p.machineId,
    deviceId: p.deviceId,
    transport: p.transport,
  );

  String get _expectedFingerprint =>
      fingerprint.replaceAll(RegExp('[^0-9a-fA-F]'), '').toLowerCase();
  Uri _uri(String path) =>
      Uri(scheme: 'https', host: host, port: port, path: path);
  Map<String, String> get _headers => {
    'Authorization': 'Bearer $token',
    'Content-Type': 'application/json',
    'X-Gestor-Machine': ?machineId,
    'X-Gestor-Device': ?deviceId,
  };

  bool _matchesPin(X509Certificate certificate) =>
      _expectedFingerprint.isNotEmpty &&
      DateTime.now().isAfter(certificate.startValidity) &&
      DateTime.now().isBefore(certificate.endValidity) &&
      sha256.convert(certificate.der).toString() == _expectedFingerprint;

  /// Verifica a impressão digital mesmo se o Android confiar na CA apresentada.
  Future<http.Response> _request(
    String method,
    String path, {
    Map<String, String>? headers,
    Object? body,
    Duration timeout = const Duration(seconds: 15),
  }) async {
    if (_closed) throw const StaleMachineSession();
    final mutates = method != 'GET';
    if (transport == 'yggdrasil') {
      if (mutates) pendingMutations++;
      try {
        final response = await NativeYggTransport.instance.request(
          nativeRequest(
            machineId: _nativeBindingId,
            address: host,
            port: port,
            pin: fingerprint,
            method: method,
            path: path,
            headers: headers ?? {},
            body: body,
            timeout: timeout,
          ),
        );
        if (_closed) throw const StaleMachineSession();
        return response;
      } finally {
        if (mutates) pendingMutations--;
      }
    }
    if (mutates) pendingMutations++;
    // Disable ambient CA trust so every server certificate is accepted only
    // when its DER SHA-256 matches the fingerprint enrolled by the user.
    final client = HttpClient(
      context: SecurityContext(withTrustedRoots: false),
    );
    _clients.add(client);
    client.badCertificateCallback = (certificate, _, _) =>
        _matchesPin(certificate);
    try {
      final request = await client.openUrl(method, _uri(path)).timeout(timeout);
      request.followRedirects = false;
      headers?.forEach(request.headers.set);
      if (body is String) {
        request.write(body);
      } else if (body is List<int>) {
        request.add(body);
      }
      final response = await request.close().timeout(timeout);
      final peer = response.certificate;
      if (peer == null || !_matchesPin(peer)) {
        await response.drain<void>();
        throw const HandshakeException(
          'O certificado do computador não corresponde ao fingerprint pareado.',
        );
      }
      final bytes = BytesBuilder(copy: false);
      await for (final chunk in response) {
        bytes.add(chunk);
      }
      if (_closed) throw const StaleMachineSession();
      final responseHeaders = <String, String>{};
      response.headers.forEach((name, values) {
        responseHeaders[name] = values.join(', ');
      });
      return http.Response.bytes(
        bytes.takeBytes(),
        response.statusCode,
        headers: responseHeaders,
      );
    } finally {
      if (mutates) pendingMutations--;
      _clients.remove(client);
      client.close(force: true);
    }
  }

  Future<void> check() async {
    final health = await _request(
      'GET',
      '/health',
      headers: _headers,
      timeout: const Duration(seconds: 8),
    );
    if (health.statusCode != 200) {
      final decoded = jsonDecode(utf8.decode(health.bodyBytes));
      final body = decoded is Map<String, dynamic>
          ? decoded
          : const <String, dynamic>{};
      final message = body['error']?.toString();
      final sourceAddress = body['sourceAddress']?.toString();
      if (health.statusCode == 403 && sourceAddress != null) {
        throw HttpException(
          'O Windows recebeu a conexÃ£o do IP $sourceAddress, mas ele nÃ£o estÃ¡ autorizado. '
          'No CIDR do Gestor UFU, permita somente esse IP usando /32 (por exemplo, $sourceAddress/32).',
        );
      }
      throw HttpException(
        message == null || message.isEmpty
            ? 'Computador respondeu ${health.statusCode}.'
            : 'Computador respondeu ${health.statusCode}: $message',
      );
    }
    final response = await _request(
      'GET',
      '/api/v1/modules',
      headers: _headers,
      timeout: const Duration(seconds: 8),
    );
    if (response.statusCode == 401) {
      throw const HttpException('Token incorreto ou revogado.');
    }
    if (response.statusCode != 200) {
      throw HttpException(
        'Falha ao consultar módulos (${response.statusCode}).',
      );
    }
    final identity = jsonDecode(response.body) as Map;
    if (machineId != null && identity['machineId'] != machineId) {
      throw const HandshakeException('Identidade do computador divergente.');
    }
  }

  static Future<MachineProfile> enroll(
    PairingInvite invite,
    String deviceId, {
    required bool remember,
  }) async {
    final api = RemoteApi(
      host: invite.host,
      port: invite.port,
      token: '',
      fingerprint: invite.fingerprint,
      transport: invite.transport,
    );
    try {
      final response = await api._request(
        'POST',
        '/api/v1/enroll',
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'machineId': invite.machineId,
          'invitation': invite.invitation,
          'deviceId': deviceId,
          'deviceName': 'Celular Android',
        }),
      );
      if (response.statusCode != 201) {
        throw HttpException(
          pairingFailureMessage(response.statusCode, response.body),
        );
      }
      final data = jsonDecode(response.body) as Map;
      if (data['machineId'] != invite.machineId ||
          data['deviceId'] != deviceId) {
        throw const HandshakeException(
          'Resposta de pareamento de outro dispositivo.',
        );
      }
      return MachineProfile(
        machineId: invite.machineId,
        displayName: invite.displayName,
        host: invite.host,
        port: invite.port,
        fingerprint: invite.fingerprint,
        deviceId: deviceId,
        token: data['token'] as String,
        expiresAt: DateTime.tryParse(data['expiresAt']?.toString() ?? ''),
        nonExpiring: data['nonExpiring'] == true,
        transport: invite.transport,
        remember: remember,
      );
    } finally {
      await api.close();
    }
  }

  Future<void> revokeEnrollment() async {
    final response = await _request(
      'DELETE',
      '/api/v1/device',
      headers: _headers,
    );
    if (response.statusCode != 200) {
      throw const HttpException(
        'Não foi possível revogar. Tente novamente ou revogue no computador.',
      );
    }
  }

  Future<List<Map<String, dynamic>>> modules() async {
    final response = await _request(
      'GET',
      '/api/v1/modules',
      headers: _headers,
    );
    final data = jsonDecode(response.body) as Map<String, dynamic>;
    if (response.statusCode != 200) {
      throw HttpException('${data['error'] ?? response.statusCode}');
    }
    return (data['modules'] as List).cast<Map<String, dynamic>>();
  }

  Future<String> contasPanel() async {
    final response = await _request(
      'GET',
      '/api/v1/contas/painel',
      headers: _headers,
    );
    if (response.statusCode == 404) {
      throw const HttpException(
        'O computador ainda não oferece o painel de Contas Pessoais. Atualize o Gestor UFU no Windows.',
      );
    }
    final body = jsonDecode(utf8.decode(response.bodyBytes)) as Map;
    if (response.statusCode != 200) {
      throw HttpException('${body['error'] ?? response.statusCode}');
    }
    final html = body['html'];
    if (html is! String || html.isEmpty) {
      throw const FormatException('O computador retornou um painel inválido.');
    }
    return html;
  }

  Future<Map<String, dynamic>> runCommand(
    String id,
    Map<String, dynamic> input, {
    required bool confirmed,
  }) async {
    final key =
        '${DateTime.now().microsecondsSinceEpoch}-$id-${List<int>.generate(8, (_) => Random.secure().nextInt(256)).map((b) => b.toRadixString(16).padLeft(2, '0')).join()}';
    for (var attempt = 0; attempt < 2; attempt++) {
      try {
        final response = await _request(
          'POST',
          '/api/v1/tasks',
          headers: {..._headers, 'Idempotency-Key': key},
          body: jsonEncode({
            'commandId': id,
            'input': input,
            'confirmed': confirmed,
          }),
          timeout: const Duration(seconds: 20),
        );
        final data = Map<String, dynamic>.from(
          jsonDecode(response.body) as Map,
        );
        if (response.statusCode != 202) {
          throw HttpException('${data['error'] ?? response.statusCode}');
        }
        return data;
      } on SocketException catch (_) {
        if (attempt == 1) rethrow;
        await Future<void>.delayed(const Duration(milliseconds: 500));
      } on HandshakeException {
        rethrow;
      } on HttpException {
        rethrow;
      } catch (_) {
        if (attempt == 1) rethrow;
        await Future<void>.delayed(const Duration(milliseconds: 500));
      }
    }
    throw const SocketException(
      'Não foi possível confirmar o recebimento da operação. Consulte as tarefas do computador antes de repetir.',
    );
  }

  Future<Map<String, dynamic>> task(String id) async {
    final response = await _request(
      'GET',
      '/api/v1/tasks/$id',
      headers: _headers,
    );
    final data = Map<String, dynamic>.from(jsonDecode(response.body) as Map);
    if (response.statusCode != 200) {
      throw HttpException('${data['error'] ?? response.statusCode}');
    }
    return data;
  }

  Future<List<Map<String, dynamic>>> tasks() async {
    final response = await _request(
      'GET',
      '/api/v1/tasks',
      headers: _headers,
      timeout: const Duration(seconds: 10),
    );
    final data = Map<String, dynamic>.from(jsonDecode(response.body) as Map);
    if (response.statusCode != 200) {
      throw HttpException('${data['error'] ?? response.statusCode}');
    }
    return (data['tasks'] as List? ?? const [])
        .map((task) => Map<String, dynamic>.from(task as Map))
        .toList();
  }

  Future<void> cancelTask(String id) async {
    final response = await _request(
      'DELETE',
      '/api/v1/tasks/$id',
      headers: _headers,
      timeout: const Duration(seconds: 10),
    );
    if (response.statusCode != 202) {
      final data = jsonDecode(response.body) as Map;
      throw HttpException('${data['error'] ?? response.statusCode}');
    }
  }

  Future<Map<String, dynamic>> upload(String name, List<int> bytes) async {
    if (bytes.length > 100 * 1024 * 1024) {
      throw const HttpException('O limite por arquivo é 100 MB.');
    }
    final response = await _request(
      'POST',
      '/api/v1/files',
      headers: {
        ..._headers,
        'Content-Type': 'application/octet-stream',
        'X-File-Name': Uri.encodeComponent(name),
      },
      body: bytes,
      timeout: const Duration(minutes: 3),
    );
    final data = Map<String, dynamic>.from(jsonDecode(response.body) as Map);
    if (response.statusCode != 201) {
      throw HttpException('${data['error'] ?? response.statusCode}');
    }
    return data;
  }

  Future<List<int>> download(String id) async {
    final response = await _request(
      'GET',
      '/api/v1/files/$id',
      headers: _headers,
      timeout: const Duration(minutes: 3),
    );
    if (response.statusCode != 200) {
      throw HttpException('Download falhou (${response.statusCode}).');
    }
    return response.bodyBytes;
  }

  Future<void> sendAgentMessage(String text, {String? conversationId}) async {
    final response = await _request(
      'POST',
      '/api/v1/agent/message',
      headers: _headers,
      body: jsonEncode({'text': text, 'conversationId': conversationId}),
      timeout: const Duration(seconds: 20),
    );
    if (response.statusCode != 202) {
      final data = jsonDecode(response.body) as Map;
      throw HttpException('${data['error'] ?? response.statusCode}');
    }
  }

  Future<List<Map<String, dynamic>>> agentConversations() async {
    final response = await _request(
      'GET',
      '/api/v1/agent/conversations',
      headers: _headers,
    );
    if (response.statusCode != 200)
      throw const HttpException(
        'Atualize o Gestor no computador para acessar as conversas.',
      );
    final data = jsonDecode(response.body) as Map;
    return (data['conversations'] as List)
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
  }

  Future<Map<String, dynamic>> openAgentConversation(String? id) async {
    final response = await _request(
      'POST',
      '/api/v1/agent/conversation',
      headers: _headers,
      body: jsonEncode({'id': id}),
    );
    final data = Map<String, dynamic>.from(jsonDecode(response.body) as Map);
    if (response.statusCode != 200)
      throw HttpException(
        '${data['error'] ?? 'Não foi possível abrir a conversa.'}',
      );
    return data;
  }

  Future<Map<String, dynamic>> agentConversationSnapshot(
    String id, {
    String? revision,
  }) async {
    final response = await _request(
      'GET',
      agentSnapshotPath(id, revision),
      headers: _headers,
      timeout: const Duration(seconds: 10),
    );
    if (response.statusCode != 200) {
      throw const HttpException('Não foi possível atualizar a conversa.');
    }
    return Map<String, dynamic>.from(jsonDecode(response.body) as Map);
  }

  Future<Map<String, dynamic>> agentConfiguration() async {
    final response = await _request(
      'GET',
      '/api/v1/agent/config',
      headers: _headers,
      timeout: const Duration(seconds: 10),
    );
    if (response.statusCode != 200) {
      final data = jsonDecode(response.body) as Map;
      throw HttpException('${data['error'] ?? response.statusCode}');
    }
    return Map<String, dynamic>.from(jsonDecode(response.body) as Map);
  }

  Future<Map<String, dynamic>> selectAgentProvider(String provider) async {
    final response = await _request(
      'PUT',
      '/api/v1/agent/provider',
      headers: _headers,
      body: jsonEncode({'provider': provider}),
      timeout: const Duration(seconds: 15),
    );
    final data = Map<String, dynamic>.from(jsonDecode(response.body) as Map);
    if (response.statusCode != 200) {
      throw HttpException('${data['error'] ?? response.statusCode}');
    }
    return data;
  }

  Future<void> cancelAgentMessage() async {
    final response = await _request(
      'POST',
      '/api/v1/agent/cancel',
      headers: _headers,
      body: '{}',
      timeout: const Duration(seconds: 15),
    );
    if (response.statusCode != 202) {
      final data = jsonDecode(response.body) as Map;
      throw HttpException('${data['error'] ?? response.statusCode}');
    }
  }

  Future<List<Map<String, dynamic>>> approvals() async {
    final response = await _request(
      'GET',
      '/api/v1/agent/approvals',
      headers: _headers,
      timeout: const Duration(seconds: 10),
    );
    if (response.statusCode != 200) return const [];
    final data = jsonDecode(response.body) as Map;
    return (data['approvals'] as List).cast<Map<String, dynamic>>();
  }

  Future<List<Map<String, dynamic>>> history() async {
    final response = await _request(
      'GET',
      '/api/v1/agent/history',
      headers: _headers,
      timeout: const Duration(seconds: 10),
    );
    if (response.statusCode != 200) return const [];
    final data = jsonDecode(response.body) as Map;
    return (data['messages'] as List).cast<Map<String, dynamic>>();
  }

  Future<Map<String, dynamic>> agentStatus() async {
    final response = await _request(
      'GET',
      '/api/v1/agent/status',
      headers: _headers,
      timeout: const Duration(seconds: 10),
    );
    if (response.statusCode != 200) return const {};
    return Map<String, dynamic>.from(jsonDecode(response.body) as Map);
  }

  Future<void> answerApproval(String id, bool approved) async {
    final response = await _request(
      'POST',
      '/api/v1/agent/approvals/$id',
      headers: _headers,
      body: jsonEncode({'approved': approved}),
      timeout: const Duration(seconds: 10),
    );
    if (response.statusCode != 200) {
      throw HttpException(
        'A confirmação expirou ou foi recusada pelo computador.',
      );
    }
  }

  Future<RemoteSocket> events() =>
      _openSocket('/api/v1/events', const Duration(seconds: 10));

  Future<RemoteSocket> _openSocket(String path, Duration timeout) async {
    if (_closed) throw const StaleMachineSession();
    if (transport == 'yggdrasil') {
      if (path != '/api/v1/events') {
        throw StateError('Terminal genérico indisponível pelo acesso privado.');
      }
      final socket = await NativeYggTransport.instance.events(
        nativeRequest(
          machineId: _nativeBindingId,
          address: host,
          port: port,
          pin: fingerprint,
          method: 'GET',
          path: path,
          headers: _headers,
          timeout: timeout,
        ),
      );
      if (_closed) {
        await socket.close();
        throw const StaleMachineSession();
      }
      _sockets.add(socket);
      return socket;
    }
    final client = HttpClient(
      context: SecurityContext(withTrustedRoots: false),
    );
    client.badCertificateCallback = (certificate, _, _) =>
        _matchesPin(certificate);
    final socket = IoRemoteSocket(
      await WebSocket.connect(
        _uri(path).replace(scheme: 'wss').toString(),
        headers: _headers,
        customClient: client,
      ).timeout(timeout),
    );
    if (_closed) {
      await socket.close();
      throw const StaleMachineSession();
    }
    _sockets.add(socket);
    return socket;
  }

  Future<RemoteSocket> openPowerShell() =>
      _openSocket('/api/v1/powershell', const Duration(seconds: 15));

  static Future<void> save({
    required String host,
    required String port,
    required String token,
    required String fingerprint,
  }) async {
    const vault = FlutterSecureStorage();
    await vault.write(key: 'remote.host', value: host.trim());
    await vault.write(key: 'remote.port', value: port.trim());
    await vault.write(key: 'remote.token', value: token.trim());
    await vault.write(key: 'remote.fingerprint', value: fingerprint.trim());
  }

  static Future<Map<String, String>> load() async {
    const vault = FlutterSecureStorage();
    return {
      'host': await vault.read(key: 'remote.host') ?? '',
      'port': await vault.read(key: 'remote.port') ?? '48761',
      'token': await vault.read(key: 'remote.token') ?? '',
      'fingerprint': await vault.read(key: 'remote.fingerprint') ?? '',
    };
  }
}
