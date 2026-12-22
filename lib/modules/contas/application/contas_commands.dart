import 'dart:convert';
import 'dart:io';
import 'package:gestor_ufu/platform/command/module_command.dart';
import 'package:gestor_ufu/platform/services/gestor_paths.dart';
import 'package:gestor_ufu/platform/services/key_value_store.dart';
import '../data/contas_import.dart';

const contasStorageKey = 'contas.workbook.v1';

List<ModuleCommand> contasCommands(KeyValueStore store) => [
  ModuleCommand(
    id: 'contas.listar',
    title: 'Listar abas de contas',
    description:
        'Lista abas, quantidade de células e lançamentos pendentes da pasta financeira.',
    run: (input, origin) async {
      final data = await store.readJson(contasStorageKey) as Map?;
      return CommandResult.ok(
        data: {
          'abas': [
            for (final s in data?['sheets'] as List? ?? [])
              {'nome': s['name'], 'celulas': (s['cells'] as Map).length},
          ],
          'pendentes': (data?['pending'] as List? ?? []).length,
        },
      );
    },
  ),
  ModuleCommand(
    id: 'contas.importar',
    title: 'Importar pasta de contas',
    description:
        'Lê xlsx/xlsm/JSON e substitui a pasta do módulo, preservando o arquivo de origem.',
    mutates: true,
    approval: CommandApproval.required,
    inputSchema: const {
      'type': 'object',
      'properties': {
        'path': {'type': 'string'},
      },
      'required': ['path'],
    },
    run: (input, origin) async {
      final data = await ContasImport.read(input.requireString('path'));
      await store.writeJson(contasStorageKey, data);
      return CommandResult.ok(
        message: 'Pasta importada.',
        data: {'abas': (data['sheets'] as List).length},
      );
    },
  ),
  ModuleCommand(
    id: 'contas.exportar',
    title: 'Exportar cópia das contas',
    description:
        'Salva uma cópia JSON completa da pasta, incluindo fórmulas e anotações.',
    inputSchema: const {
      'type': 'object',
      'properties': {
        'outputPath': {'type': 'string'},
      },
    },
    run: (input, origin) async {
      final data = await store.readJson(contasStorageKey);
      if (data == null) {
        throw const CommandException(
          'sem_contas',
          'Não há pasta de contas cadastrada.',
        );
      }
      final path = await GestorPaths.outputPath(
        input.optionalString('outputPath'),
        'contas.json',
        sub: 'Contas',
      );
      if (!path.toLowerCase().endsWith('.json')) {
        throw const CommandException(
          'formato_invalido',
          'A cópia deve ter extensão .json.',
        );
      }
      await File(path).writeAsString(
        const JsonEncoder.withIndent('  ').convert(data),
        flush: true,
      );
      return CommandResult.ok(data: {'path': path});
    },
  ),
];
