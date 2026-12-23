import 'package:pigeon/pigeon.dart';

class NativeRequest {
  String machineId;
  String address;
  int port;
  String pin;
  String method;
  String path;
  String headers;
  Uint8List body;
  int timeoutSeconds;
  NativeRequest({
    required this.machineId,
    required this.address,
    required this.port,
    required this.pin,
    required this.method,
    required this.path,
    required this.headers,
    required this.body,
    required this.timeoutSeconds,
  });
}

class NativeReply {
  int status;
  String headers;
  Uint8List body;
  NativeReply({
    required this.status,
    required this.headers,
    required this.body,
  });
}

@HostApi()
abstract class YggTransportHostApi {
  @async
  String generateIdentity();
  @async
  String start(String identity, String peers);
  @async
  NativeReply request(NativeRequest request);
  @async
  int openEvents(NativeRequest request);
  @async
  void sendEvent(int id, String message);
  @async
  void closeEvents(int id);
  @async
  void disconnectMachine(String machineId);
  @async
  void stop();
}

@FlutterApi()
abstract class YggTransportFlutterApi {
  void onEvent(int id, String message);
  void onClosed(int id, String reason);
}
