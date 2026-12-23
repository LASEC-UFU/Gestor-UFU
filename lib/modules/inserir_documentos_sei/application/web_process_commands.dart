import 'dart:async';

import 'package:uuid/uuid.dart';

import 'package:gestor_ufu/modules/inserir_documentos_sei/application/web_process_service.dart';
import 'package:gestor_ufu/modules/inserir_documentos_sei/domain/web_process.dart';
import 'package:gestor_ufu/platform/command/module_command.dart';

const webStepSchema = {
  'type': 'object',
  'properties': {
    'postcondition': {
      'type': 'object',
      'description':
          'Confirmação observacional obrigatória para corrigir automaticamente ações com efeitos. Seletor único no quadro exato; text aceita {{campo}}.',
      'properties': {
        'selector': {'type': 'string'},
        'text': {'type': 'string'},
        'framePath': {
          'type': 'array',
          'items': {'type': 'string'},
        },
        'timeoutSeconds': {'type': 'integer', 'minimum': 1, 'maximum': 30},
      },
      'required': ['selector'],
    },
    'alternatives': {
      'type': 'array',
      'description':
          'Localizações alternativas autorizadas para recuperação, sem alterar ação ou dados.',
      'items': {
        'type': 'object',
        'properties': {
          'selector': {'type': 'string'},
          'framePath': {
            'type': 'array',
            'items': {'type': 'string'},
          },
        },
      },
    },
    'id': {'type': 'string'},
    'name': {'type': 'string'},
    'action': {
      'type': 'string',
      'enum': [
        'fill',
        'type',
        'click',
        'key',
        'select',
        'check',
        'uncheck',
        'wait',
        'waitText',
        'read',
        'upload',
        'navigate',
        'pause',
        'fillEditor',
        'saveEditor',
      ],
    },
    'selector': {
      'type': 'string',
      'description':
          'ID, #id ou seletor CSS do componente HTML. Opcional em fillEditor e saveEditor (vazio detecta a área .ck-editor__editable editável), em key (vazio: componente em foco) e quando há target.',
    },
    'target': {
      'type': 'string',
      'description':
          'Nome que a pessoa vê no componente, ex.: "Incluir Documento", "Salvar", "Público". Procurado em title, aria-label, alt da imagem dentro de link/botão, texto visível, rótulo (label for), placeholder, value de botão e dicas (data-original-title/data-title), sem diferenciar acentos e maiúsculas (exato antes de "contém"). Usado quando o seletor falha ou está vazio; com os dois, vale o elemento que satisfaz ambos.',
    },
    'value': {
      'type': 'string',
      'description':
          'Texto fixo ou {{campo}} do lote (campo vazio conta como ausente); {{campo|upper}} ajusta só aquele campo. Em type, texto digitado tecla a tecla (keydown/keyup reais, 80 ms entre teclas), para campos de busca com sugestões. Em click, texto visível exato do elemento: aguarda até timeoutSeconds e procura também na lista de sugestões do último campo digitado (aria-controls/aria-owns ou #divInfraAjax<id> do SEI). Em key, a tecla: Enter, Tab, Escape, ArrowDown, ArrowUp, ArrowLeft, ArrowRight, Backspace, Delete, Home, End, PageUp, PageDown ou Space. Em pause, segundos. Em fillEditor, modelo HTML; vazio usa o documentTemplate do processo.',
    },
    'transform': {
      'type': 'string',
      'enum': ['none', 'digits', 'trim', 'upper', 'lower'],
      'description':
          'Ajuste do valor. Em fillEditor vale para cada campo do lote, não para o HTML.',
    },
    'framePath': {
      'type': 'array',
      'description':
          'Quadros internos até o componente, pelo id/name do iframe (ex.: ["ifrConteudoVisualizacao"] ou ["ifrConteudoVisualizacao", "ifrVisualizacao"]); números são índices (formato antigo, aceito). É preferência: sem o componente ali, todos os quadros são procurados.',
      'items': {'type': 'string'},
    },
    'timeoutSeconds': {'type': 'integer', 'minimum': 1, 'maximum': 120},
    'window': {
      'type': 'string',
      'enum': ['', 'nova', 'original'],
      'description':
          'Aba da etapa: vazio = a mesma da etapa anterior; nova = aguarda a aba/janela aberta pelo site neste registro (ex.: editor do SEI após Salvar); original = volta à aba inicial.',
    },
    'save': {
      'type': 'boolean',
      'description':
          'Só em fillEditor: clicar em Salvar do editor e aguardar a confirmação. Padrão false (a pessoa revisa e salva). Nunca assina.',
    },
    'saveAs': {
      'type': 'string',
      'description':
          'Só em read: nome do campo do registro que recebe o valor lido (com transform), ex.: processo_sei. Vira {{processo_sei}} nas etapas seguintes, fica no lote (listar/exportarDados) e é usado ao retomar. Ao definir, os registros que já leram esse valor (extracted) recebem o campo.',
    },
    'runOnResume': {
      'type': 'boolean',
      'description':
          'Reposicionamento: ao retomar a partir de uma etapa posterior, esta etapa roda antes dela (ex.: abrir o processo pelo número). Na execução normal roda na sua posição. Padrão false.',
    },
    'createsRecord': {
      'type': 'boolean',
      'description':
          'A etapa cria um cadastro no site (ex.: Salvar processo, Salvar documento). Executar de novo um registro que já passou por ela exige allowDuplicate. Padrão false.',
    },
    'skipIfField': {
      'type': 'string',
      'description':
          'Pula a etapa quando este campo do registro está preenchido (ex.: processo_sei na etapa que cria o processo).',
    },
    'acceptDialog': {
      'type': 'boolean',
      'description':
          'Confirmação do site (confirm/prompt) aberta nesta etapa: true responde OK; false (padrão) responde Cancelar. Avisos (alert) são sempre fechados com OK e anotados no log, para a aba não travar.',
    },
  },
  'required': ['action'],
};

const _waitSchema = {'type': 'integer', 'minimum': 0, 'maximum': 600};

/// Segundos de espera pedidos em `waitSeconds` (entre 0 e [max]).
int _waitSeconds(CommandInput input, int fallback, {int max = 600}) {
  final value = input['waitSeconds'];
  if (value == null) return fallback;
  if (value is! num) {
    throw const CommandException(
      'entrada_invalida',
      'waitSeconds deve ser um número de segundos.',
    );
  }
  return value.toInt().clamp(0, max);
}

/// Resultado de [future] se ele terminar em [wait]; senão `null` (o
/// trabalho continua). Erros dentro do prazo chegam a quem chamou; depois,
/// ficam registrados pelo serviço ([WebProcessService.lastRun]).
Future<T?> _within<T extends Object>(Future<T> future, Duration wait) {
  final done = Completer<T?>();
  final timer = Timer(wait, () {
    if (!done.isCompleted) done.complete(null);
  });
  future.then(
    (value) {
      timer.cancel();
      if (!done.isCompleted) done.complete(value);
    },
    onError: (Object error, StackTrace stack) {
      timer.cancel();
      if (!done.isCompleted) done.completeError(error, stack);
    },
  );
  return done.future;
}

/// Registro resumido (listar com summary, status).
Map<String, Object?> _recordSummary(WebProcess item, WebRecord row) {
  final full = _recordJson(item, row);
  return {
    'id': row.id,
    'label': row.label,
    'status': row.status,
    'statusText': full['statusText'],
    'message': row.message,
    'lastCompletedStep': full['lastCompletedStep'],
    'failedStep': full['failedStep'],
    'resumeStep': full['resumeStep'],
    'createdOnSite': full['createdOnSite'],
    'outputPath': row.outputPath,
  };
}

/// Situação da execução com os registros do processo dela.
Map<String, Object?> _statusJson(WebProcessService service) {
  final status = service.status();
  final item = service.projects
      .where((p) => p.id == status['processId'])
      .firstOrNull;
  final ids = (service.lastRun?['recordIds'] as List?)?.cast<String>();
  return {
    ...status,
    if (item != null) 'processName': item.name,
    if (item != null)
      'records': [
        for (final row in item.records)
          if (ids == null || ids.contains(row.id)) _recordSummary(item, row),
      ],
  };
}

Map<String, Object?>? _stepRef(WebProcess item, int? index) =>
    index == null || index < 0 || index >= item.steps.length
    ? null
    : {
        'id': item.steps[index].id,
        'number': index + 1,
        'name': item.steps[index].label,
      };

/// Registro como em listar: dados gravados, situação com a etapa, última
/// etapa concluída, falha, onde retomar e cadastros já criados no site.
Map<String, Object?> _recordJson(WebProcess item, WebRecord row) {
  final completed = item.completedIndex(row);
  return {
    ...row.toJson(),
    'statusText': item.statusText(row),
    'lastCompletedStep': _stepRef(item, completed),
    'failedStep': _stepRef(item, item.failedIndex(row)),
    'resumeStep': _stepRef(item, item.resumeIndex(row)),
    'createdOnSite': [
      for (final risk in item.duplicateRisks(row, item.runPlan()))
        {'step': _stepRef(item, risk.stepIndex), 'evidence': risk.evidence},
    ],
  };
}

/// Campos saveAs preenchidos agora com valores já lidos (extracted).
List<Map<String, Object?>> _filled(WebProcess? before, WebProcess after) => [
  for (final row in after.records)
    for (final field in after.savedFields)
      if (!isBlankWebValue(row.values[field]) &&
          isBlankWebValue(
            before?.records
                .where((r) => r.id == row.id)
                .firstOrNull
                ?.values[field],
          ))
        {
          'recordId': row.id,
          'label': row.label,
          'field': field,
          'value': row.values[field],
        },
];

/// Índice da etapa por `<prefix>StepId` ou `<prefix>StepNumber` (1 = a
/// primeira, como na interface), ou `null`.
String? _stepInput(WebProcess item, CommandInput input, String prefix) {
  final id = input.optionalString('${prefix}StepId');
  if (id != null && id.isNotEmpty) return id;
  final number = input['${prefix}StepNumber'];
  if (number == null) return null;
  if (number is! num ||
      number != number.toInt() ||
      number < 1 ||
      number > item.steps.length) {
    throw CommandException(
      'etapa_nao_encontrada',
      '${prefix}StepNumber deve ser um número de 1 a ${item.steps.length}.',
    );
  }
  return item.steps[number.toInt() - 1].id;
}

List<String>? _ids(CommandInput input) =>
    (input['recordIds'] as List?)?.cast<String>();

List<Map<String, Object?>> _missing(
  WebProcessService service,
  String id,
  String template,
) => [
  for (final item in service.missingFields(
    id,
    fields: templateFields(template),
  ))
    {
      'recordId': item.record.id,
      'label': item.record.label,
      'fields': item.fields,
    },
];

List<ModuleCommand> webProcessCommands(WebProcessService service) {
  ModuleCommand command(
    String action,
    String title,
    Future<CommandResult> Function(CommandInput) run, {
    Map<String, Object?> properties = const {},
    List<String> required = const [],
    bool mutates = false,
    bool approval = false,
    bool remote = true,
  }) => ModuleCommand(
    id: 'acoesWeb.$action',
    title: title,
    description: title,
    mutates: mutates,
    remoteEnabled: remote,
    approval: approval ? CommandApproval.required : CommandApproval.none,
    inputSchema: {
      'type': 'object',
      'properties': properties,
      'required': required,
    },
    run: (input, origin) async {
      await service.load();
      return run(input);
    },
  );
  const pid = {'type': 'string', 'description': 'ID de acoesWeb.listar.'};
  // Comandos que executam etapas no site: exigem confirmação e informam o
  // progresso quando chamados remotamente.
  ModuleCommand runCommand(
    String action,
    String title,
    String description,
    Map<String, Object?> properties,
    Future<Map<String, Object?>> Function(
      CommandInput,
      CommandExecutionContext?,
    )
    run, {
    List<String> required = const [],
  }) => ModuleCommand(
    id: 'acoesWeb.$action',
    title: title,
    description: description,
    approval: CommandApproval.required,
    mutates: true,
    inputSchema: {
      'type': 'object',
      'properties': {
        'processId': pid,
        ...properties,
        'waitSeconds': {
          ..._waitSchema,
          'description':
              'Quanto esperar o fim, em segundos (padrão 60). Se a execução continuar depois disso, a resposta traz running=true e ela segue no navegador, como pelo botão da tela: acompanhe com acoesWeb.status (waitSeconds) e interrompa com acoesWeb.parar.',
        },
      },
      'required': ['processId', ...required],
    },
    run: (input, origin) async {
      await service.load();
      final execution = run(input, null);
      final wait = _waitSeconds(input, 60);
      // Mínimo de 1 s: erros de validação e do navegador que não abre
      // voltam na própria resposta.
      final result = await _within(
        execution,
        Duration(seconds: wait < 1 ? 1 : wait),
      );
      if (result != null) return CommandResult.ok(data: result);
      return CommandResult.ok(
        message:
            'Execução em andamento no navegador do processo. Acompanhe com acoesWeb.status (waitSeconds até 300) e interrompa com acoesWeb.parar.',
        data: {'running': true, ..._statusJson(service)},
      );
    },
    runRemote: (input, origin, context) async {
      await service.load();
      return CommandResult.ok(data: await run(input, context));
    },
  );
  return [
    command(
      'historicoRecuperacao',
      'Histórico de recuperações e versões',
      (input) async => CommandResult.ok(
        data: {
          'events': await service.recovery.history(
            input.requireString('processId'),
          ),
        },
      ),
      properties: {'processId': pid},
      required: ['processId'],
    ),
    command(
      'reverterRecuperacao',
      'Restaurar versão anterior de uma etapa',
      (input) async => CommandResult.ok(
        data: {
          'step': (await service.rollbackRecovery(
            input.requireString('processId'),
            input.requireString('eventId'),
          )).toJson(),
        },
      ),
      properties: {
        'processId': pid,
        'eventId': {'type': 'string'},
      },
      required: ['processId', 'eventId'],
      mutates: true,
    ),
    command(
      'listar',
      'Listar processos de automação web',
      (input) async {
        final only = input.optionalString('processId');
        if (only != null) service.project(only);
        final summary = input.flag('summary');
        return CommandResult.ok(
          data: {
            'processes': [
              for (final p in service.projects)
                if (only == null || p.id == only)
                  summary
                      ? {
                          'id': p.id,
                          'name': p.name,
                          'url': p.url,
                          'steps': [
                            for (var i = 0; i < p.steps.length; i++)
                              {
                                'number': i + 1,
                                'id': p.steps[i].id,
                                'name': p.steps[i].label,
                                'action': p.steps[i].action.name,
                              },
                          ],
                          'records': [
                            for (final r in p.records) _recordSummary(p, r),
                          ],
                        }
                      : {
                          ...p.toJson(),
                          'records': [
                            for (final r in p.records) _recordJson(p, r),
                          ],
                        },
            ],
            'busy': service.busy,
            'stage': service.stage,
          },
        );
      },
      properties: {
        'processId': {
          'type': 'string',
          'description': 'Só este processo (padrão: todos).',
        },
        'summary': {
          'type': 'boolean',
          'description':
              'true: só nome, etapas (número, id, nome, ação) e situação dos registros, sem a configuração completa. Padrão false.',
        },
      },
    ),
    command(
      'status',
      'Acompanhar a execução em andamento ou ver a última',
      (input) async {
        final wait = _waitSeconds(input, 0, max: 300);
        if (wait > 0) await service.waitIdle(Duration(seconds: wait));
        return CommandResult.ok(data: _statusJson(service));
      },
      properties: {
        'waitSeconds': {
          ..._waitSchema,
          'maximum': 300,
          'description':
              'Espera até a execução terminar ou passar este tempo (padrão 0: responde na hora).',
        },
      },
    ),
    command(
      'salvarProcesso',
      'Criar ou configurar processo web',
      (input) async {
        final json = input['process'];
        if (json is! Map) {
          throw const CommandException('entrada_invalida', 'Informe process.');
        }
        final before = service.projects
            .where((p) => p.id == json['id'])
            .firstOrNull;
        final item = await service.saveProcess(Map<String, dynamic>.from(json));
        return CommandResult.ok(
          message: 'Processo salvo.',
          data: {'processId': item.id, 'filled': _filled(before, item)},
        );
      },
      properties: {
        'process': {
          'type': 'object',
          'properties': {
            'id': pid,
            'name': {'type': 'string'},
            'url': {'type': 'string'},
            'steps': {'type': 'array', 'items': webStepSchema},
            'documentTemplate': {
              'type': 'string',
              'description':
                  'Modelo HTML do documento com {{campos}} do lote, usado por fillEditor sem value.',
            },
            'successText': {'type': 'string'},
            'outputDirectory': {'type': 'string'},
            'captureArtifacts': {'type': 'boolean'},
            'autoApplyFixes': {
              'type': 'boolean',
              'description':
                  'true: quando o componente é achado por outro caminho (outro quadro, target), a etapa é corrigida na hora (com desfazer). Padrão false: fica como sugestão (step.fix) para aceitar ou descartar com ajusteEtapa.',
            },
            'recovery': {
              'type': 'object',
              'description':
                  'enabled/agent/learning/updateProcess (booleanos), attempts (0-4), agentCalls (0-2 por execução), seconds (5-180), contextChars (2000-24000). Sem recovery, usa padrões compatíveis.',
            },
            'delayMinMs': {'type': 'integer'},
            'delayMaxMs': {'type': 'integer'},
          },
          'required': ['name', 'url'],
        },
      },
      required: ['process'],
      mutates: true,
    ),
    command(
      'adicionarEtapa',
      'Adicionar uma ação à sequência do processo',
      (input) async {
        final item = service.project(input.requireString('processId'));
        final data = Map<String, dynamic>.from(input['step'] as Map);
        data.putIfAbsent('id', () => const Uuid().v4());
        final step = WebStep.fromJson(data);
        await service.saveSteps(item.id, [...item.steps, step]);
        return CommandResult.ok(
          message: 'Etapa adicionada.',
          data: {
            'stepId': step.id,
            'filled': _filled(item, service.project(item.id)),
          },
        );
      },
      properties: {'processId': pid, 'step': webStepSchema},
      required: ['processId', 'step'],
      mutates: true,
    ),
    command(
      'atualizarEtapa',
      'Alterar ação, componente HTML e valor de uma etapa',
      (input) async {
        final item = service.project(input.requireString('processId'));
        final id = input.requireString('stepId');
        final old = item.steps.where((s) => s.id == id).firstOrNull;
        if (old == null) {
          throw const CommandException(
            'etapa_nao_encontrada',
            'Etapa não encontrada.',
          );
        }
        final step = WebStep.fromJson({
          ...old.toJson(),
          ...Map<String, dynamic>.from(input['step'] as Map),
          'id': id,
        });
        await service.saveSteps(item.id, [
          for (final s in item.steps) s.id == id ? step : s,
        ]);
        return CommandResult.ok(
          message: 'Etapa atualizada.',
          data: {'filled': _filled(item, service.project(item.id))},
        );
      },
      properties: {
        'processId': pid,
        'stepId': {'type': 'string'},
        'step': {...webStepSchema, 'required': <String>[]},
      },
      required: ['processId', 'stepId', 'step'],
      mutates: true,
    ),
    command(
      'reordenarEtapas',
      'Definir a ordem das ações de um processo',
      (input) async {
        final item = service.project(input.requireString('processId'));
        final order = (input['stepIds'] as List).cast<String>();
        final byId = {for (final s in item.steps) s.id: s};
        if (order.length != byId.length ||
            order.toSet().length != order.length ||
            order.any((id) => !byId.containsKey(id))) {
          throw const CommandException(
            'ordem_invalida',
            'Informe cada etapa exatamente uma vez.',
          );
        }
        await service.saveSteps(item.id, order.map((id) => byId[id]!).toList());
        return const CommandResult.ok(message: 'Ordem atualizada.');
      },
      properties: {
        'processId': pid,
        'stepIds': {
          'type': 'array',
          'items': {'type': 'string'},
        },
      },
      required: ['processId', 'stepIds'],
      mutates: true,
    ),
    command(
      'removerEtapa',
      'Remover uma ação do processo',
      (input) async {
        final item = service.project(input.requireString('processId'));
        await service.saveSteps(
          item.id,
          item.steps
              .where((s) => s.id != input.requireString('stepId'))
              .toList(),
        );
        return const CommandResult.ok(message: 'Etapa removida.');
      },
      properties: {
        'processId': pid,
        'stepId': {'type': 'string'},
      },
      required: ['processId', 'stepId'],
      mutates: true,
      approval: true,
    ),
    command(
      'duplicarProcesso',
      'Criar processo usando qualquer processo existente como modelo',
      (input) async {
        final item = await service.duplicateProcess(
          input.requireString('processId'),
          name: input.optionalString('name'),
          includeData: input.flag('includeData'),
        );
        return CommandResult.ok(
          message: 'Processo criado a partir do modelo.',
          data: {'processId': item.id},
        );
      },
      properties: {
        'processId': pid,
        'name': {'type': 'string'},
        'includeData': {
          'type': 'boolean',
          'description':
              'Copiar o lote com novos IDs e todos os registros pendentes. Padrão: false.',
        },
      },
      required: ['processId'],
      mutates: true,
    ),
    command(
      'salvarModeloDocumento',
      'Gravar o modelo HTML do documento preenchido por fillEditor',
      (input) async {
        final id = input.requireString('processId');
        final html = input['documentTemplate'];
        if (html is! String) {
          throw const CommandException(
            'entrada_invalida',
            'Informe documentTemplate.',
          );
        }
        final item = await service.saveDocumentTemplate(id, html);
        return CommandResult.ok(
          message: 'Modelo do documento salvo.',
          data: {
            'fields': templateFields(item.documentTemplate),
            'missing': _missing(service, id, item.documentTemplate),
          },
        );
      },
      properties: {
        'processId': pid,
        'documentTemplate': {
          'type': 'string',
          'description':
              'HTML com parágrafos <p class="..."> e <strong>; {{campo}} ou {{campo|upper}} do lote.',
        },
      },
      required: ['processId', 'documentTemplate'],
      mutates: true,
    ),
    command(
      'previaModelo',
      'Ver o modelo do documento preenchido com um registro e os campos ausentes',
      (input) async {
        final id = input.requireString('processId');
        final item = service.project(id);
        return CommandResult.ok(
          data: {
            'fields': templateFields(item.documentTemplate),
            'html': service.documentPreview(
              id,
              recordId: input.optionalString('recordId'),
            ),
            'missing': _missing(service, id, item.documentTemplate),
          },
        );
      },
      properties: {
        'processId': pid,
        'recordId': {
          'type': 'string',
          'description': 'Registro do lote. Sem ele, retorna o modelo cru.',
        },
      },
      required: ['processId'],
    ),
    command(
      'concluirRegistro',
      'Marcar como concluído um registro aguardando revisão/assinatura',
      (input) async {
        await service.completeRecord(
          input.requireString('processId'),
          input.requireString('recordId'),
        );
        return const CommandResult.ok(message: 'Registro concluído.');
      },
      properties: {
        'processId': pid,
        'recordId': {'type': 'string'},
      },
      required: ['processId', 'recordId'],
      mutates: true,
    ),
    command('modeloPalmelo', 'Criar processo a partir do modelo Palmelo', (
      input,
    ) async {
      final item = await service.addPalmeloTemplate();
      return CommandResult.ok(
        message: 'Modelo criado sem dados pessoais.',
        data: {'processId': item.id},
      );
    }, mutates: true),
    command(
      'importarDados',
      'Importar lote dados.json para um processo',
      (input) async => CommandResult.ok(
        data: {
          'imported': await service.importData(
            input.requireString('processId'),
            input.requireString('path'),
          ),
        },
      ),
      properties: {
        'processId': pid,
        'path': {'type': 'string'},
      },
      required: ['processId', 'path'],
      mutates: true,
    ),
    command(
      'salvarRegistro',
      'Cadastrar ou editar um registro do lote',
      (input) async {
        await service.saveRecord(
          input.requireString('processId'),
          stringValues(input['values'] as Map),
          recordId: input.optionalString('recordId'),
        );
        return const CommandResult.ok(message: 'Registro salvo como pendente.');
      },
      properties: {
        'processId': pid,
        'recordId': {'type': 'string'},
        'values': {
          'type': 'object',
          'additionalProperties': {'type': 'string'},
        },
      },
      required: ['processId', 'values'],
      mutates: true,
    ),
    command(
      'removerRegistro',
      'Remover um registro do lote',
      (input) async {
        await service.removeRecord(
          input.requireString('processId'),
          input.requireString('recordId'),
        );
        return const CommandResult.ok(message: 'Registro removido.');
      },
      properties: {
        'processId': pid,
        'recordId': {'type': 'string'},
      },
      required: ['processId', 'recordId'],
      mutates: true,
      approval: true,
    ),
    command(
      'reabrirRegistro',
      'Marcar registro como pendente para executar novamente desde a etapa 1',
      (input) async {
        await service.resetRecord(
          input.requireString('processId'),
          input.requireString('recordId'),
          allowDuplicate: input.flag('allowDuplicate'),
        );
        return const CommandResult.ok(
          message: 'Registro marcado como pendente.',
        );
      },
      properties: {
        'processId': pid,
        'recordId': {'type': 'string'},
        'allowDuplicate': {
          'type': 'boolean',
          'description':
              'Se o registro já passou por uma etapa createsRecord, reabrir falha com duplicidade (e sugere a etapa para retomar). true confirma executar tudo de novo e criar outro cadastro. Prefira retomarRegistro.',
        },
      },
      required: ['processId', 'recordId'],
      mutates: true,
      approval: true,
    ),
    command(
      'localizar',
      'Localizar um componente no navegador do processo, sem clicar',
      (input) async {
        final action = WebAction.values
            .where((a) => a.name == input.optionalString('action'))
            .firstOrNull;
        return CommandResult.ok(
          data: await service.locate(
            input.requireString('processId'),
            selector: input.optionalString('selector') ?? '',
            target: input.optionalString('target') ?? '',
            framePath: parseFramePath(input['framePath']),
            action: action ?? WebAction.click,
          ),
        );
      },
      properties: {
        'processId': pid,
        'selector': {'type': 'string'},
        'target': {
          'type': 'string',
          'description': 'Nome visível, como em target das etapas.',
        },
        'framePath': {
          'type': 'array',
          'items': {'type': 'string'},
        },
        'action': {
          'type': 'string',
          'description':
              'Ação da etapa (muda o que conta como achado: click aceita rótulo de controle oculto, fill exige campo editável). Padrão click.',
        },
      },
      required: ['processId'],
    ),
    command(
      'capturarPagina',
      'Salvar HTML de todos os quadros e a captura de tela da página atual',
      (input) async {
        final result = await service.capturePage(
          input.requireString('processId'),
          path: input.optionalString('path'),
        );
        return CommandResult.ok(
          data: {'directory': result.directory, 'files': result.files},
        );
      },
      properties: {
        'processId': pid,
        'path': {
          'type': 'string',
          'description': 'Pasta de destino (padrão: AcoesWeb/captura_<hora>).',
        },
      },
      required: ['processId'],
    ),
    command(
      'ajusteEtapa',
      'Aceitar ou descartar o ajuste automático de uma etapa',
      (input) async {
        final step = await service.resolveFix(
          input.requireString('processId'),
          input.requireString('stepId'),
          accept: input.flag('accept'),
        );
        return CommandResult.ok(
          message: 'Ajuste resolvido.',
          data: {'step': step.toJson()},
        );
      },
      properties: {
        'processId': pid,
        'stepId': {'type': 'string'},
        'accept': {
          'type': 'boolean',
          'description':
              'true aceita (sugestão: grava o novo selector/framePath). false descarta a sugestão ou desfaz o ajuste já aplicado.',
        },
      },
      required: ['processId', 'stepId', 'accept'],
      mutates: true,
    ),
    command(
      'abrirSite',
      'Abrir o navegador do processo para login e configuração',
      (input) async {
        await service.openSite(input.requireString('processId'));
        return const CommandResult.ok(
          message:
              'Navegador aberto. Faça login manualmente quando necessário.',
        );
      },
      properties: {'processId': pid},
      required: ['processId'],
      remote: false,
    ),
    command(
      'selecionarElemento',
      'Selecionar visualmente um componente HTML no navegador',
      (input) async {
        final picked = await service.pickElement(
          input.requireString('processId'),
        );
        return CommandResult.ok(data: picked.toJson());
      },
      properties: {'processId': pid},
      required: ['processId'],
      remote: false,
    ),
    runCommand(
      'executarProcesso',
      'Executar processo web',
      'Executa as etapas em ordem, uma vez por registro pendente. Pode preencher, clicar, anexar e enviar dados ao site. Registro com fillEditor termina em "Aguardando revisão/assinatura"; a automação nunca assina. startStepId/startStepNumber começa numa etapa (as anteriores não rodam, exceto as runOnResume) e então recordIds pode incluir registros falhos ou interrompidos; endStepId/endStepNumber para depois de uma etapa. restart=true executa de novo desde a etapa 1 os registros de recordIds (ou todos do lote, sem recordIds), inclusive os já concluídos: o que eles enviaram ao site é enviado outra vez. Repetir uma etapa createsRecord pela qual o registro já passou falha com duplicidade, a menos que allowDuplicate. Requer confirmação.',
      {
        'recordIds': {
          'type': 'array',
          'items': {'type': 'string'},
        },
        'startStepId': {
          'type': 'string',
          'description': 'Etapa inicial (ID de listar).',
        },
        'startStepNumber': {
          'type': 'integer',
          'minimum': 1,
          'description':
              'Etapa inicial pelo número mostrado na interface (1 = primeira).',
        },
        'endStepId': {
          'type': 'string',
          'description': 'Última etapa a executar.',
        },
        'endStepNumber': {'type': 'integer', 'minimum': 1},
        'restart': {
          'type': 'boolean',
          'description':
              'Executa de novo desde a etapa 1 os registros de recordIds (ou todos, sem recordIds), qualquer que seja a situação. Padrão false.',
        },
        'allowDuplicate': {
          'type': 'boolean',
          'description':
              'Confirma repetir etapas createsRecord já executadas (cria outro cadastro no site). Padrão false.',
        },
      },
      (input, context) {
        final item = service.project(input.requireString('processId'));
        return service.run(
          item.id,
          recordIds: _ids(input),
          startStepId: _stepInput(item, input, 'start'),
          endStepId: _stepInput(item, input, 'end'),
          restart: input.flag('restart'),
          allowDuplicate: input.flag('allowDuplicate'),
          context: context,
        );
      },
    ),
    runCommand(
      'retomarRegistro',
      'Retomar registro a partir de uma etapa',
      'Executa um registro a partir de fromStepId/fromStepNumber ou, sem eles, de onde parou (etapa que falhou ou a seguinte à última concluída; em execuções antigas, a seguinte à última etapa read com valor). As etapas anteriores não rodam, exceto as runOnResume (reposicionamento), e nada criado antes é refeito. Vale para registros falhos, interrompidos ou pendentes. Requer confirmação.',
      {
        'recordId': {'type': 'string'},
        'fromStepId': {'type': 'string'},
        'fromStepNumber': {
          'type': 'integer',
          'minimum': 1,
          'description': 'Número da etapa na interface (1 = primeira).',
        },
        'endStepId': {'type': 'string'},
        'endStepNumber': {'type': 'integer', 'minimum': 1},
        'allowDuplicate': {
          'type': 'boolean',
          'description':
              'Confirma repetir uma etapa createsRecord já executada. Padrão false.',
        },
      },
      (input, context) {
        final item = service.project(input.requireString('processId'));
        final recordId = input.requireString('recordId');
        if (!item.records.any((r) => r.id == recordId)) {
          throw const CommandException(
            'registro_nao_encontrado',
            'Registro não encontrado.',
          );
        }
        final from = _stepInput(item, input, 'from');
        return service.run(
          item.id,
          recordIds: [recordId],
          startStepId: from,
          resume: from == null,
          endStepId: _stepInput(item, input, 'end'),
          allowDuplicate: input.flag('allowDuplicate'),
          context: context,
        );
      },
      required: ['recordId'],
    ),
    command(
      'parar',
      'Parar a execução (como o botão Parar)',
      (input) async {
        final running = service.busy;
        service.stop();
        final stopped =
            !running ||
            await service.waitIdle(Duration(seconds: _waitSeconds(input, 20)));
        return CommandResult.ok(
          message: !running
              ? 'Nenhuma execução em andamento.'
              : stopped
              ? 'Execução interrompida. Confira o site antes de retomar.'
              : 'Parada pedida; a etapa atual cria cadastro no site e termina antes de parar. Consulte acoesWeb.status.',
          data: {'stopped': stopped, ..._statusJson(service)},
        );
      },
      properties: {
        'waitSeconds': {
          ..._waitSchema,
          'maximum': 120,
          'description':
              'Quanto esperar a execução parar (padrão 20). A espera da etapa atual termina na hora, exceto em etapas que criam cadastro (createsRecord), que terminam antes.',
        },
      },
    ),
    command(
      'exportarProcesso',
      'Exportar configuração e etapas de um processo',
      (input) async => CommandResult.ok(
        data: {
          'path': await service.exportProcess(
            input.requireString('processId'),
            input.optionalString('path'),
          ),
        },
      ),
      properties: {
        'processId': pid,
        'path': {'type': 'string'},
      },
      required: ['processId'],
    ),
    command(
      'importarProcesso',
      'Importar processo exportado sem executar ações',
      (input) async {
        final item = await service.importProcess(input.requireString('path'));
        return CommandResult.ok(data: {'processId': item.id});
      },
      properties: {
        'path': {'type': 'string'},
      },
      required: ['path'],
      mutates: true,
    ),
    command(
      'exportarDados',
      'Exportar os dados do lote como JSON',
      (input) async => CommandResult.ok(
        data: {
          'path': await service.exportData(
            input.requireString('processId'),
            input.optionalString('path'),
          ),
        },
      ),
      properties: {
        'processId': pid,
        'path': {'type': 'string'},
      },
      required: ['processId'],
    ),
    command(
      'removerProcesso',
      'Remover processo e seus registros',
      (input) async {
        await service.removeProcess(input.requireString('processId'));
        return const CommandResult.ok(message: 'Processo removido.');
      },
      properties: {'processId': pid},
      required: ['processId'],
      mutates: true,
      approval: true,
    ),
  ];
}
