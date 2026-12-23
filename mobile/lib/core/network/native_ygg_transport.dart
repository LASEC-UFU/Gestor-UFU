import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:gestor_remote_core/network_config.dart';
import 'package:http/http.dart' as http;
import 'remote_socket.dart';
import 'ygg_transport.g.dart';

final class NativeYggTransport implements YggTransportFlutterApi {
  NativeYggTransport._() : _api = YggTransportHostApi() {
    YggTransportFlutterApi.setUp(this);
  }
  NativeYggTransport.forTesting(YggTransportHostApi api)
    : _api = api,
      _starting = Future<void>.value();
  static final instance = NativeYggTransport._();
  final YggTransportHostApi _api;
  final _streams = <int, _NativeSocket>{};
  final _earlyClosed = <int>{};
  final _earlyMessages = <int, List<String>>{};
  Future<void>? _starting;
  Future<void> start() => _starting ??= _start().catchError((Object error) {
    _starting = null;
    throw error;
  });
  Future<void> _start() async {
    const vault = FlutterSecureStorage();
    var identity = await vault.read(key: 'remote.yggIdentity.v1');
    if (identity == null) {
      identity = await _api.generateIdentity();
      await vault.write(key: 'remote.yggIdentity.v1', value: identity);
    }
    await _api.start(identity, jsonEncode(defaultYggPeers));
  }

  Future<http.Response> request(NativeRequest input) async {
    await start();
    final response = await _api.request(input);
    final rawHeaders = Map<String, String>.from(
      jsonDecode(response.headers) as Map,
    );
    final headers = rawHeaders.map(
      (name, value) => MapEntry(name.toLowerCase(), value),
    );
    return http.Response.bytes(
      response.body,
      response.status,
      headers: headers,
    );
  }

  Future<RemoteSocket> events(NativeRequest input) async {
    await start();
    final id = await _api.openEvents(input);
    if (_earlyClosed.remove(id)) {
      _earlyMessages.remove(id);
      throw const SocketException(
        'O canal de eventos encerrou durante a conexão.',
      );
    }
    final socket = _NativeSocket(id, _api, () => _streams.remove(id));
    _streams[id] = socket;
    for (final message in _earlyMessages.remove(id) ?? <String>[]) {
      socket._messages.add(message);
    }
    return socket;
  }

  Future<void> disconnectMachine(String id) => _api.disconnectMachine(id);
  @override
  void onEvent(int id, String message) {
    final socket = _streams[id];
    if (socket != null) {
      socket._messages.add(message);
      return;
    }
    if (_earlyClosed.contains(id)) return;
    if (_earlyMessages.length >= 16 && !_earlyMessages.containsKey(id)) {
      _earlyMessages.remove(_earlyMessages.keys.first);
    }
    final pending = _earlyMessages.putIfAbsent(id, () => []);
    if (pending.length < 8) pending.add(message);
  }

  @override
  void onClosed(int id, String reason) {
    final socket = _streams.remove(id);
    if (socket != null) {
      socket._ended();
      return;
    }
    _earlyMessages.remove(id);
    if (_earlyClosed.length >= 128) _earlyClosed.remove(_earlyClosed.first);
    _earlyClosed.add(id);
  }
}

final class _NativeSocket extends RemoteSocket {
  _NativeSocket(this.id, this.api, this.onClose);
  final int id;
  final YggTransportHostApi api;
  final void Function() onClose;
  final _messages = StreamController<dynamic>();
  bool _closed = false;
  @override
  int get readyState => _closed ? WebSocket.closed : WebSocket.open;
  void _ended() {
    if (_closed) return;
    _closed = true;
    _messages.close();
    onClose();
  }

  @override
  void add(Object? data) {
    if (_closed) return;
    if (data is! String) throw ArgumentError('Somente eventos textuais.');
    api.sendEvent(id, data).catchError((Object error) {
      if (!_closed) _messages.addError(error);
      _ended();
    });
  }

  @override
  Future<void> close([int? code, String? reason]) async {
    if (_closed) return;
    _ended();
    await api.closeEvents(id);
  }

  @override
  StreamSubscription<dynamic> listen(
    void Function(dynamic)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) => _messages.stream.listen(
    onData,
    onError: onError,
    onDone: onDone,
    cancelOnError: cancelOnError,
  );
}

NativeRequest nativeRequest({
  required String machineId,
  required String address,
  required int port,
  required String pin,
  required String method,
  required String path,
  required Map<String, String> headers,
  Object? body,
  required Duration timeout,
}) => NativeRequest(
  machineId: machineId,
  address: address,
  port: port,
  pin: pin,
  method: method,
  path: path,
  headers: jsonEncode(headers),
  body: Uint8List.fromList(
    body is String
        ? utf8.encode(body)
        : body is List<int>
        ? body
        : [],
  ),
  timeoutSeconds: timeout.inSeconds,
);
