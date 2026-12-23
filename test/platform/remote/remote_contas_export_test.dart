import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:gestor_remote_core/remote_file_contract.dart';
import 'package:gestor_ufu/modules/contas/application/contas_commands.dart';
import 'package:gestor_ufu/platform/command/module_command.dart';
import 'package:gestor_ufu/platform/services/key_value_store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'exportação remota das contas usa JSON e preserva todo o estado sintético',
    () async {
      final data = {
        'sheets': [
          {
            'name': '2030',
            'cells': {
              'E5': {'value': 15, 'formula': '=1+14', 'note': 'nota sintética'},
            },
          },
        ],
        'pending': <Object>[],
      };
      SharedPreferences.setMockInitialValues({
        contasStorageKey: jsonEncode(data),
      });
      final command = contasCommands(
        KeyValueStore(),
      ).firstWhere((c) => c.id == 'contas.exportar');
      final directory = await Directory.systemTemp.createTemp(
        'gestor-contas-export-',
      );
      try {
        final filename = remoteOutputFields[command.id]!['outputPath']!;
        expect(filename, endsWith('.json'));
        final output = File('${directory.path}/$filename');
        final result = await command.run({
          'outputPath': output.path,
        }, CommandOrigin.ui);
        expect(result.ok, isTrue);
        expect(jsonDecode(await output.readAsString()), data);
      } finally {
        await directory.delete(recursive: true);
      }
    },
  );
}
