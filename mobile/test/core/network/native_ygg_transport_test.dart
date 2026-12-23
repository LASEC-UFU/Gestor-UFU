import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/core/network/native_ygg_transport.dart';
import 'package:mobile/core/network/ygg_transport.g.dart';

final class FakeApi extends YggTransportHostApi {
  late NativeYggTransport transport;
  bool earlyClose = false;
  @override
  Future<NativeReply> request(NativeRequest request) async => NativeReply(
    status: 200,
    headers: jsonEncode({'Content-Type': 'application/json; charset=utf-8'}),
    body: Uint8List.fromList(
      utf8.encode(jsonEncode({'name': 'Máquina — Gabinete'})),
    ),
  );
  @override
  Future<int> openEvents(NativeRequest request) async {
    if (earlyClose) {
      transport.onClosed(7, 'closed');
    } else {
      transport.onEvent(7, 'snapshot sintético');
    }
    return 7;
  }

  @override
  Future<void> closeEvents(int id) async {}
}

NativeRequest input() => nativeRequest(
  machineId: 'synthetic-binding',
  address: '200::1',
  port: 443,
  pin: List.filled(64, 'a').join(),
  method: 'GET',
  path: '/health',
  headers: {},
  timeout: const Duration(seconds: 5),
);

void main() {
  test('bridge preserva UTF-8 com cabeçalhos vindos do Go', () async {
    final api = FakeApi();
    final transport = NativeYggTransport.forTesting(api);
    api.transport = transport;
    final response = await transport.request(input());
    expect((jsonDecode(response.body) as Map)['name'], 'Máquina — Gabinete');
  });
  test('evento recebido antes da resposta Pigeon não é perdido', () async {
    final api = FakeApi();
    final transport = NativeYggTransport.forTesting(api);
    api.transport = transport;
    final socket = await transport.events(input());
    expect(await socket.first, 'snapshot sintético');
    await socket.close();
  });
  test(
    'fechamento durante abertura não produz status conectado falso',
    () async {
      final api = FakeApi()..earlyClose = true;
      final transport = NativeYggTransport.forTesting(api);
      api.transport = transport;
      await expectLater(
        transport.events(input()),
        throwsA(isA<SocketException>()),
      );
    },
  );
}
