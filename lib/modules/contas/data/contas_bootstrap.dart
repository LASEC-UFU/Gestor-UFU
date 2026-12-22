import 'dart:convert';
import 'dart:io';
import 'package:path/path.dart' as p;
import 'contas_import.dart';

/// Consome uma carga privada preparada neste computador, uma única vez.
/// Os dados da planilha nunca são incluídos nos assets ou no GitHub.
class ContasBootstrap {
  static String get directory => p.join(
    Platform.environment['LOCALAPPDATA'] ?? Directory.systemTemp.path,
    'GestorUFU',
    'Contas',
  );

  static Future<Object?> load({
    required Future<Object?> Function() read,
    required Future<void> Function(Map<String, dynamic>) save,
    String? localDirectory,
  }) async {
    final root = localDirectory ?? directory;
    final pending = File(p.join(root, 'preenchimento-pendente.json'));
    final current = await read();
    if (!await pending.exists()) return current;
    final imported = await ContasImport.read(pending.path);
    if ((imported['sheets'] as List).isEmpty) {
      throw const FormatException('A carga da planilha não contém abas.');
    }
    final stamp = DateTime.now().microsecondsSinceEpoch;
    if (current != null) {
      await File(
        p.join(root, 'contas-antes-$stamp.json'),
      ).writeAsString(jsonEncode(current), flush: true);
    }
    await save(imported);
    await pending.rename(p.join(root, 'preenchimento-aplicado-$stamp.json'));
    return imported;
  }
}
