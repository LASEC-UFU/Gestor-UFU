import 'dart:convert';
import 'dart:io';
import 'package:gestor_ufu/modules/contas/data/contas_bootstrap.dart';

Future<void> main() async {
  final dir = await Directory.systemTemp.createTemp('contas_carga_test_');
  final seed = {
    'version': 1,
    'sheets': [
      {'name': '2027', 'cells': <String, dynamic>{}},
    ],
  };
  final pending = File('${dir.path}/preenchimento-pendente.json');
  Object? stored = {'anterior': true};
  try {
    await pending.writeAsString(jsonEncode(seed));
    await ContasBootstrap.load(
      read: () async => stored,
      save: (d) async => stored = d,
      localDirectory: dir.path,
    );
    if (jsonEncode(stored) != jsonEncode(seed) || await pending.exists()) {
      throw StateError('Carga não consumida');
    }
    if ((await dir
                .list()
                .where((f) => f.path.contains('contas-antes-'))
                .toList())
            .length !=
        1) {
      throw StateError('Cópia anterior não preservada');
    }
    stored = {'editado': true};
    await ContasBootstrap.load(
      read: () async => stored,
      save: (d) async => throw StateError('Não deve gravar novamente'),
      localDirectory: dir.path,
    );
    if (jsonEncode(stored) != '{"editado":true}') {
      throw StateError('Edições sobrescritas');
    }
    await pending.writeAsString(jsonEncode(seed));
    var failed = false;
    try {
      await ContasBootstrap.load(
        read: () async => stored,
        save: (d) async => throw StateError('Falha simulada'),
        localDirectory: dir.path,
      );
    } on StateError {
      failed = true;
    }
    if (!failed || !await pending.exists()) {
      throw StateError('Falha de gravação descartou a carga');
    }
    stdout.writeln(
      'Carga inicial, preservação das edições e recuperação de falha passaram.',
    );
  } finally {
    await dir.delete(recursive: true);
  }
}
