// Run from the repository root:
// flutter test tool/export_remote_inventory_test.dart
// This enumerates declarations only. It never activates modules or runs commands.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/foundation.dart';
import 'package:gestor_ufu/modules/ajusta_horarios/application/ajusta_horarios_commands.dart';
import 'package:gestor_ufu/modules/ajusta_horarios/data/ajusta_horarios_store.dart';
import 'package:gestor_ufu/platform/services/academic_term_service.dart';
import 'package:gestor_ufu/platform/services/key_value_store.dart';
import 'package:gestor_ufu/app/installed_modules.dart';
import 'package:gestor_ufu/platform/command/module_command.dart';
import 'package:gestor_ufu/platform/module/module_registry.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'exporta inventário declarado, sem executar ações ou ler dados pessoais',
    () async {
      final registry = ModuleRegistry.instance..clear();
      installModules(registry);
      final actions = <Map<String, Object?>>[];
      for (final module in registry.modules) {
      // Ajusta Horários normally injects its term service during activate().
      // Instantiate its real command factory without loading a database/seed.
      final commands = module.id == 'ajusta-horarios' && module.commands.isEmpty
          ? ajustaHorariosCommands(AjustaHorariosStore(),
              AcademicTermService(KeyValueStore()), changes: ValueNotifier(0))
          : module.commands;
      for (final command in commands) {
          actions.add({
            'module': module.id,
            'id': command.id,
            'title': command.title,
            'description': command.description,
            'input': command.remoteInputSchema ?? command.inputSchema,
            'resultContract': 'CommandResult.toJson; execução: task por host',
            'endpoint': command.remoteEnabled ? 'POST /api/v1/tasks' : null,
            'service': 'ModuleRegistry.commandById(${command.id})',
            'permission': {
              'current': 'token TLS por computador + faixa CIDR',
              'confirmation': command.approval == CommandApproval.required,
              'mutates': command.mutates,
            },
            'mobile': command.remoteEnabled
                ? 'Formulário pelo schema; paridade de UX ainda não testada'
                : 'Desktop; requer alternativa ou limitação documentada',
            'cooperativeCancellation': command.runRemote != null,
            'test': 'NOT_RUN: validar por ação e por host',
          });
        }
      }
      expect(actions, isNotEmpty);
    expect(actions.any((item) => item['id'] == 'ajustaHorarios.listar'), isTrue);
      expect(actions.map((item) => item['id']).toSet().length, actions.length);
      String cell(Object? value) =>
          '$value'.replaceAll('|', r'\|').replaceAll('\n', ' ');
      final markdown = StringBuffer('''# Inventário inicial de ações remotas

Gerado do registro real de módulos. Não executa comandos nem comprova paridade.
Baseline: e3418e0. Schemas completos em `inventario-acoes.json`.
Regenerar: `flutter test tool/export_remote_inventory_test.dart`.

| Funcionalidade real | Entrada | Resultado | Endpoint/serviço | Permissão | Implementação móvel | Teste |
|---|---|---|---|---|---|---|
''');
      for (final action in actions) {
        final schema = action['input'] as Map;
        final properties = schema['properties'] as Map? ?? const {};
        final permission = action['permission'] as Map;
        markdown.writeln(
          '| ${cell(action['id'])}: ${cell(action['title'])} '
          '| ${cell(properties.keys.join(', '))} '
          '| CommandResult; tarefa por host '
          '| ${cell(action['endpoint'] ?? 'Somente local')}; ${cell(action['service'])} '
          '| Token por host; confirmação: ${permission['confirmation']}; altera: ${permission['mutates']} '
          '| ${cell(action['mobile'])} | ${cell(action['test'])} |',
        );
      }
      markdown.writeln('''
## Superfícies além dos comandos

| Superfície atual | Endpoint | Migração |
|---|---|---|
| Módulos, schema, capacidades | GET /api/v1/modules | Reutilizar com autorização por conta/dispositivo/host |
| Tarefas, progresso e cancelamento cooperativo | GET/DELETE /api/v1/tasks/{id}, GET /api/v1/tasks | Isolar IDs e eventos por host; persistência atual no desktop |
| Arquivos | POST /api/v1/files, GET /api/v1/files/{id} | Bridge userspace com streaming, limites e isolamento por host |
| Eventos | WSS /api/v1/events | Adaptar à bridge userspace; encerrar ao trocar |
| Agente | /api/v1/agent/* | Revisar capacidades e confirmações antes de habilitar no overlay |
| Terminal PowerShell existente | WSS /api/v1/powershell | Excluir do novo gateway restrito; não expor shell pelo overlay |
| Disponibilidade | GET /health | Novo modo deve confirmar identidade; heartbeat não prova disponibilidade |

Este inventário cobre comandos declarados e rotas do gateway atual. Não é
inventário completo de cada callback de tela: ações exclusivas da interface,
dependências de navegador/arquivo e testes por função ainda exigem revisão.
OAuth de agenda/e-mail e sessões institucionais continuam locais ao desktop.
''');
      final directory = Directory('docs/remote-access')
        ..createSync(recursive: true);
      File('${directory.path}/inventario-acoes.json').writeAsStringSync(
        '${const JsonEncoder.withIndent('  ').convert(actions)}\n',
      );
      File(
        '${directory.path}/inventario-acoes.md',
      ).writeAsStringSync('$markdown');
      registry.clear();
    },
  );
}
