import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:gestor_remote_core/network_config.dart';
import 'package:path/path.dart' as p;

final class YggstackAgent {
  Process? _process;
  String? address;
  static const _key = 'remote_access.ygg_identity.v1';
  bool get running => _process != null && address != null;
  Future<String> start(int localPort) async {
    if (_process != null) throw StateError('Transporte já iniciado.');
    final executable = File(
      p.join(p.dirname(Platform.resolvedExecutable), 'yggtransport-agent.exe'),
    );
    if (!await executable.exists()) {
      throw StateError(
        'O componente Yggstack não está incluído nesta instalação. Instale a compilação com acesso privado.',
      );
    }
    const vault = FlutterSecureStorage();
    final identity = await vault.read(key: _key);
    final process = await Process.start(executable.path, []);
    _process = process;
    unawaited(process.stderr.drain<void>());
    final ready = Completer<String>();
    process.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen((line) async {
          try {
            final event = jsonDecode(line) as Map;
            if (event['identity'] is String) {
              await vault.write(key: _key, value: event['identity'] as String);
              if (identical(_process, process))
                process.stdin.writeln('persisted');
            }
            if (event['address'] is String && !ready.isCompleted) {
              address = event['address'] as String;
              ready.complete(address!);
            }
          } catch (_) {
            if (!ready.isCompleted)
              ready.completeError(
                StateError('Falha ao proteger a identidade do transporte.'),
              );
          }
        });
    process.exitCode.then((code) {
      if (identical(_process, process)) {
        _process = null;
        address = null;
      }
      if (!ready.isCompleted)
        ready.completeError(
          StateError(
            'O transporte encerrou durante a inicialização (código $code).',
          ),
        );
    });
    process.stdin.writeln(
      jsonEncode({
        'Identity': identity ?? '',
        'Peers': defaultYggPeers,
        'LocalPort': localPort,
      }),
    );
    try {
      return await ready.future.timeout(const Duration(seconds: 30));
    } catch (_) {
      await stop();
      rethrow;
    }
  }

  Future<void> stop() async {
    final process = _process;
    _process = null;
    address = null;
    if (process == null) return;
    try {
      process.stdin.writeln('stop');
      await process.stdin.close();
      await process.exitCode.timeout(const Duration(seconds: 5));
    } catch (_) {
      process.kill();
    }
  }
}
