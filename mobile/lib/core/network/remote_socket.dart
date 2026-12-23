import 'dart:async';
import 'dart:io';

abstract class RemoteSocket extends Stream<dynamic> {
  int get readyState;
  void add(Object? data);
  Future<void> close([int? code, String? reason]);
}

final class IoRemoteSocket extends RemoteSocket {
  IoRemoteSocket(this.socket);
  final WebSocket socket;
  @override
  int get readyState => socket.readyState;
  @override
  void add(Object? data) => socket.add(data);
  @override
  Future<void> close([int? code, String? reason]) async {
    await socket.close(code, reason);
  }

  @override
  StreamSubscription<dynamic> listen(
    void Function(dynamic)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) => socket.listen(
    onData,
    onError: onError,
    onDone: onDone,
    cancelOnError: cancelOnError,
  );
}
