import 'dart:convert';
import 'dart:io';
import 'package:gestor_ufu/platform/command/module_command.dart';
import 'package:gestor_ufu/platform/services/gestor_paths.dart';
import 'package:gestor_ufu/platform/services/key_value_store.dart';
import '../data/contas_import.dart';
import '../data/contas_statement_import.dart';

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
    id: 'contas.importarExtrato',
    title: 'Importar extrato OFX, CSV ou PDF',
    description:
        'Lê um extrato bancário OFX, CSV ou PDF com texto pesquisável e adiciona movimentos como pendentes de classificação; preserva a pasta e deduplica importações repetidas.',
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
      final path = input.requireString('path');
      final existing = await store.readJson(contasStorageKey);
      if (existing is! Map || existing['sheets'] is! List) {
        throw const CommandException(
          'sem_contas',
          'Crie ou importe uma pasta de contas antes de importar o extrato.',
        );
      }
      final data = Map<String, dynamic>.from(existing);
      final sheets = data['sheets'] as List;
      final active = (data['active'] as num?)?.toInt() ?? 0;
      final sheet = active >= 0 && active < sheets.length
          ? sheets[active] as Map?
          : null;
      final defaultYear = int.tryParse('${sheet?['name'] ?? ''}');
      final batch = await ContasStatementImport.read(
        path,
        defaultYear: defaultYear,
      );
      final seen = List<String>.from(data['seen'] as List? ?? const []);
      final pending = List<dynamic>.from(data['pending'] as List? ?? const []);
      var added = 0;
      var duplicates = 0;
      for (var index = 0; index < batch.transactions.length; index++) {
        final key = batch.keys[index];
        if (seen.contains(key)) {
          duplicates++;
          continue;
        }
        seen.add(key);
        final transaction = Map<String, dynamic>.from(
          batch.transactions[index],
        );
        transaction.putIfAbsent(
          'reason',
          () => 'Importado de ${batch.format}; classifique antes de lançar.',
        );
        pending.add(transaction);
        added++;
      }
      data['seen'] = seen;
      data['pending'] = pending;
      data['settings'] = {
        ...Map<String, dynamic>.from(data['settings'] as Map? ?? const {}),
        'statementPath': path,
      };
      await store.writeJson(contasStorageKey, data);
      return CommandResult.ok(
        message: 'Extrato ${batch.format} importado para revisão.',
        data: {
          'formato': batch.format,
          'novos': added,
          'duplicados': duplicates,
          'pendentes': pending.length,
          'path': path,
        },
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
