import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:gestor_ufu/modules/inserir_documentos_sei/application/web_browser_driver.dart';
import 'package:gestor_ufu/modules/inserir_documentos_sei/application/web_process_commands.dart';
import 'package:gestor_ufu/modules/inserir_documentos_sei/application/web_process_service.dart';
import 'package:gestor_ufu/modules/inserir_documentos_sei/domain/rich_text_check.dart';
import 'package:gestor_ufu/modules/inserir_documentos_sei/domain/web_process.dart';
import 'package:gestor_ufu/platform/command/module_command.dart';
import 'package:gestor_ufu/platform/services/key_value_store.dart';

class FakeWebBrowser extends WebBrowserDriver {
  final actions = <(String, String)>[];
  final captures = <(String, bool)>[];
  int opens = 0;
  int records = 0;
  int ended = 0;
  void Function(WebStep)? onStep;
  String? failStep;

  /// Etapa (por ID) que fica sem resposta até [release], como a aba quando o
  /// site abre um aviso que ninguém responde.
  String? hangStep;
  final release = Completer<void>();

  /// Capturas que nunca respondem (aba travada, janela minimizada).
  bool hangCapture = false;

  /// Valor devolvido por etapas read, por ID (padrão: 'Texto lido').
  final reads = <String, String>{};

  /// Ajuste que a etapa (por ID) devolve depois de executar, como o
  /// localizador quando acha o componente por outro caminho. A função recebe
  /// a etapa executada: `null` quando ela já está no lugar certo.
  final fixes = <String, WebStepFix? Function(WebStep)>{};
  WebStepFix? _fix;

  @override
  WebStepFix? takeFix() {
    final fix = _fix;
    _fix = null;
    return fix;
  }

  @override
  Future<void> beginRecord() async => records++;

  @override
  Future<void> endRecord() async => ended++;

  @override
  Future<bool> switchWindow(String window, Duration timeout) async {
    if (window.isEmpty) return false;
    actions.add(('window', window));
    return true;
  }

  @override
  Future<void> open(WebProcess process) async {
    opens++;
  }

  @override
  Future<void> navigate(String url) async {
    actions.add(('navigate', url));
  }

  @override
  Future<PickedWebElement> pick(bool Function() cancelled) async =>
      const PickedWebElement(selector: '#nome', label: 'Nome', tag: 'input');
  @override
  Future<String?> perform(WebStep step, String value) async {
    actions.add((step.action.name, value));
    onStep?.call(step);
    if (step.id == hangStep) await release.future;
    _fix = fixes[step.id]?.call(step);
    if (step.id == failStep) {
      throw const CommandException(
        'elemento_ausente',
        'Componente não encontrado.',
      );
    }
    return step.action == WebAction.read
        ? reads[step.id] ?? 'Texto lido'
        : null;
  }

  @override
  Future<void> capture(
    String directory,
    String name, {
    bool currentOnly = false,
  }) async {
    if (hangCapture) await Completer<void>().future;
    captures.add((name, currentOnly));
    await File(
      '$directory/$name${currentOnly ? '_aba2' : ''}.html',
    ).writeAsString('<html>Teste</html>');
  }

  @override
  Future<void> startRecording() async {}
  @override
  Future<void> stopRecording(String directory) async {
    await File('$directory/rede.json').writeAsString('[]');
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;
  late FakeWebBrowser browser;
  late WebProcessService service;
  late Map<String, ModuleCommand> commands;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    directory = await Directory.systemTemp.createTemp('gestor_web_test_');
    browser = FakeWebBrowser();
    service = WebProcessService(
      KeyValueStore(),
      driver: browser,
      delay: (_) => Future.value(),
    );
    await service.load();
    commands = {
      for (final command in webProcessCommands(service)) command.id: command,
    };
  });
  tearDown(() async {
    service.dispose();
    await directory.delete(recursive: true);
  });

  Future<WebProcess> create({List<Map<String, Object?>>? steps}) =>
      service.saveProcess({
        'name': 'Cadastro de teste',
        'url': 'https://example.com/form',
        'outputDirectory': directory.path,
        'delayMinMs': 0,
        'delayMaxMs': 0,
        'successText': 'Resposta registrada',
        'steps':
            steps ??
            [
              {
                'id': 'nome',
                'action': 'fill',
                'selector': '#nome',
                'value': '{{nome_completo}}',
              },
              {
                'id': 'telefone',
                'action': 'fill',
                'selector': '#telefone',
                'value': '{{whatsapp}}',
                'transform': 'digits',
              },
              {'id': 'enviar', 'action': 'click', 'selector': '#enviar'},
              {
                'id': 'ler',
                'action': 'read',
                'selector': '#resultado',
                'name': 'protocolo',
              },
            ],
      });

  Future<CommandResult> runCommand(String id, Map<String, dynamic> input) =>
      commands['acoesWeb.$id']!.run(input, CommandOrigin.test);

  test(
    'IA cria processo, cadastra ações e reordena a mesma sequência da interface',
    () async {
      final result = await runCommand('salvarProcesso', {
        'process': {'name': 'Novo processo', 'url': 'https://example.com'},
      });
      final id = result.data['processId'] as String;
      final a = await runCommand('adicionarEtapa', {
        'processId': id,
        'step': {'action': 'fill', 'selector': 'nome', 'value': '{{nome}}'},
      });
      final b = await runCommand('adicionarEtapa', {
        'processId': id,
        'step': {'action': 'click', 'selector': '#enviar'},
      });
      await runCommand('reordenarEtapas', {
        'processId': id,
        'stepIds': [b.data['stepId'], a.data['stepId']],
      });
      expect(service.project(id).steps.map((s) => s.action), [
        WebAction.click,
        WebAction.fill,
      ]);
      await runCommand('atualizarEtapa', {
        'processId': id,
        'stepId': a.data['stepId'],
        'step': {'selector': '#nome-atualizado'},
      });
      expect(service.project(id).steps.last.selector, '#nome-atualizado');
      expect(
        commands['acoesWeb.executarProcesso']!.approval,
        CommandApproval.required,
      );
      expect(
        commands['acoesWeb.removerProcesso']!.approval,
        CommandApproval.required,
      );
      final reloaded = WebProcessService(
        KeyValueStore(),
        driver: FakeWebBrowser(),
      );
      await reloaded.load();
      expect(reloaded.projects.single.steps.last.selector, '#nome-atualizado');
      reloaded.dispose();
    },
  );

  test('reordenação inválida não remove nem duplica etapas', () async {
    final item = await create();
    await expectLater(
      runCommand('reordenarEtapas', {
        'processId': item.id,
        'stepIds': ['nome', 'nome'],
      }),
      throwsA(
        isA<CommandException>().having((e) => e.code, 'code', 'ordem_invalida'),
      ),
    );
    expect(service.project(item.id).steps, hasLength(4));
  });

  test(
    'lote JSON usa campos configuráveis, normaliza telefone e registra conclusão',
    () async {
      final item = await create();
      final path = '${directory.path}/dados.json';
      await File(path).writeAsString(
        jsonEncode([
          {'nome_completo': 'Pessoa A', 'whatsapp': '(34) 99999-0000'},
          {'nome_completo': 'Pessoa B', 'whatsapp': '34 98888-0000'},
        ]),
      );
      expect(await service.importData(item.id, path), 2);
      final result = await service.run(item.id);
      expect(result['success'], 2);
      expect(result['failed'], 0);
      expect(browser.actions, [
        ('navigate', 'https://example.com/form'),
        ('fill', 'Pessoa A'),
        ('fill', '34999990000'),
        ('click', ''),
        ('read', ''),
        ('waitText', 'Resposta registrada'),
        ('navigate', 'https://example.com/form'),
        ('fill', 'Pessoa B'),
        ('fill', '34988880000'),
        ('click', ''),
        ('read', ''),
        ('waitText', 'Resposta registrada'),
      ]);
      expect(
        service.project(item.id).records.every((r) => r.status == 'success'),
        isTrue,
      );
      expect(service.project(item.id).records.first.extracted, {
        'protocolo': 'Texto lido',
      });
      final summary = File('${result['outputPath']}/resumo.json');
      expect(await summary.exists(), isTrue);
      expect(
        await File('${result['outputPath']}/registro_001/antes.html').exists(),
        isTrue,
      );
      expect(service.busy, isFalse);
      await expectLater(
        service.run(item.id),
        throwsA(
          isA<CommandException>().having(
            (e) => e.code,
            'code',
            'sem_pendentes',
          ),
        ),
      );
      expect(browser.opens, 1);

      // Executar de novo desde a etapa 1: todos os concluídos, ou só a lista.
      browser.actions.clear();
      final again = await service.run(item.id, restart: true);
      expect(again['success'], 2);
      expect(browser.actions.where((a) => a.$1 == 'navigate'), hasLength(2));
      expect(browser.actions[1], ('fill', 'Pessoa A'));
      final second = service.project(item.id).records.last;
      browser.actions.clear();
      final one = await service.run(
        item.id,
        recordIds: [second.id],
        restart: true,
      );
      expect(one['success'], 1);
      expect(browser.actions[1], ('fill', 'Pessoa B'));
      expect(browser.actions.where((a) => a.$1 == 'navigate'), hasLength(1));
      await expectLater(
        runCommand('executarProcesso', {
          'processId': item.id,
          'restart': true,
          'startStepNumber': 2,
        }),
        throwsA(
          isA<CommandException>().having(
            (e) => e.code,
            'code',
            'etapa_invalida',
          ),
        ),
      );
      browser.actions.clear();
      await runCommand('executarProcesso', {
        'processId': item.id,
        'restart': true,
      });
      expect(browser.actions.where((a) => a.$1 == 'navigate'), hasLength(2));
    },
  );

  test(
    'campo ausente impede qualquer ação no navegador antes da execução',
    () async {
      final item = await create();
      await service.saveRecord(item.id, {'nome_completo': 'Pessoa'});
      await expectLater(
        service.run(item.id),
        throwsA(
          isA<CommandException>().having(
            (e) => e.code,
            'code',
            'campo_ausente',
          ),
        ),
      );
      expect(browser.opens, 0);
      expect(browser.actions, isEmpty);
      expect(service.busy, isFalse);
    },
  );

  test('falha não vira sucesso e não repete o envio automaticamente', () async {
    final item = await create();
    browser.failStep = 'enviar';
    await service.saveRecord(item.id, {
      'nome_completo': 'Pessoa',
      'whatsapp': '34',
    });
    final result = await service.run(item.id);
    expect(result['success'], 0);
    expect(result['failed'], 1);
    expect(service.project(item.id).records.single.status, 'failed');
    expect(browser.actions.where((a) => a.$1 == 'click'), hasLength(1));
    await expectLater(service.run(item.id), throwsA(isA<CommandException>()));
  });

  test(
    'parada preserva registros pendentes e pede conferência do atual',
    () async {
      final item = await create();
      await service.saveRecord(item.id, {
        'nome_completo': 'A',
        'whatsapp': '1',
      });
      await service.saveRecord(item.id, {
        'nome_completo': 'B',
        'whatsapp': '2',
      });
      browser.onStep = (step) {
        if (step.id == 'enviar') service.stop();
      };
      final result = await service.run(item.id);
      expect(result['cancelled'], isTrue);
      expect(service.project(item.id).records.map((r) => r.status), [
        'review',
        'pending',
      ]);
      expect(browser.actions.where((a) => a.$1 == 'read'), isEmpty);
    },
  );

  test(
    'retomada após fechamento não reenvia registro que estava em execução',
    () async {
      final item = await create();
      await KeyValueStore().writeJson(WebProcessService.key, [
        {
          ...item.toJson(),
          'records': [
            {
              'id': 'r1',
              'values': {'nome_completo': 'A', 'whatsapp': '1'},
              'status': 'running',
            },
          ],
        },
      ]);
      await service.load();
      expect(service.project(item.id).records.single.status, 'review');
      await expectLater(service.run(item.id), throwsA(isA<CommandException>()));
      expect(browser.opens, 0);
    },
  );

  test('processo com valores fixos executa uma vez sem lote', () async {
    final item = await create(
      steps: [
        {
          'id': 's1',
          'action': 'fill',
          'selector': '#nome',
          'value': 'Valor fixo',
        },
      ],
    );
    expect((await service.run(item.id))['success'], 1);
    expect(service.project(item.id).records, hasLength(1));
    await expectLater(service.run(item.id), throwsA(isA<CommandException>()));
  });

  test(
    'modelo Palmelo tem os sete campos originais e nenhum dado pessoal',
    () async {
      final item = await service.addPalmeloTemplate();
      expect(item.steps, hasLength(9));
      expect(item.records, isEmpty);
      expect(
        item.fields,
        containsAll([
          'nome_completo',
          'whatsapp',
          'email',
          'pais',
          'cidade',
          'estado',
          'endereco_completo',
        ]),
      );
      expect(item.steps[1].transform, 'digits');
      // Envio e conferência sem depender do idioma da página (o Google
      // Forms às vezes ignora hl=pt_BR e mostra "Submit").
      final send = item.steps[7];
      expect(send.action, WebAction.click);
      expect(send.selector, contains('[jsname="M2UYVd"]'));
      expect(send.value, isEmpty);
      expect(item.steps.last.action, WebAction.wait);
      expect(item.steps.last.selector, 'a[href*="usp=form_confirm"]');
      expect(item.successText, isEmpty);
    },
  );

  test(
    'export/import de processo preserva etapas sem copiar registros ou resultados',
    () async {
      final item = await create();
      await service.saveRecord(item.id, {
        'nome_completo': 'Nome de teste',
        'whatsapp': '1',
      });
      final path = await service.exportProcess(
        item.id,
        '${directory.path}/processo.json',
      );
      expect(await File(path).readAsString(), isNot(contains('Nome de teste')));
      final imported = await service.importProcess(path);
      expect(imported.id, isNot(item.id));
      expect(imported.records, isEmpty);
      expect(
        imported.steps.map((s) => s.toJson()),
        item.steps.map((s) => s.toJson()),
      );
    },
  );

  test('processos não aceitam URLs de arquivos ou JavaScript', () async {
    for (final url in [
      'javascript:alert(1)',
      'file:///C:/documento',
      'https://usuario:senha@example.com',
    ]) {
      await expectLater(
        service.saveProcess({'name': 'Teste', 'url': url}),
        throwsA(
          isA<CommandException>().having((e) => e.code, 'code', 'url_invalida'),
        ),
      );
    }
  });

  test('ações sem valor não exigem parâmetros antigos após editar o tipo', () {
    const step = WebStep(
      id: 's',
      action: WebAction.read,
      selector: '#resultado',
      value: '{{campo_antigo}}',
    );
    expect(step.resolve({}), '');
    expect(
      WebProcess(
        id: 'p',
        name: 'Teste',
        url: 'https://example.com',
        steps: [step],
      ).fields,
      isEmpty,
    );
  });

  test(
    'qualquer processo vira modelo sem herdar resultados ou IDs dos registros',
    () async {
      final original = await create();
      await service.saveRecord(original.id, {
        'nome_completo': 'Teste',
        'whatsapp': '1',
      });
      await service.run(original.id);
      final source = service.project(original.id);
      final configuration = await service.duplicateProcess(
        source.id,
        name: 'Outro processo',
      );
      expect(configuration.id, isNot(source.id));
      expect(configuration.records, isEmpty);
      expect(
        configuration.steps.map((s) => s.toJson()),
        source.steps.map((s) => s.toJson()),
      );
      final withData = await service.duplicateProcess(
        source.id,
        includeData: true,
      );
      expect(withData.records.single.id, isNot(source.records.single.id));
      expect(withData.records.single.values, source.records.single.values);
      expect(withData.records.single.status, 'pending');
      expect(withData.records.single.outputPath, isEmpty);
      expect(service.project(source.id).records.single.status, 'success');
    },
  );

  test('pausa inválida é detectada antes de qualquer ação no site', () async {
    final item = await create(
      steps: [
        {'id': 'enviar', 'action': 'click', 'selector': '#enviar'},
        {'id': 'pausa', 'action': 'pause', 'value': '-5'},
      ],
    );
    await expectLater(
      service.run(item.id),
      throwsA(
        isA<CommandException>().having((e) => e.code, 'code', 'pausa_invalida'),
      ),
    );
    expect(browser.actions, isEmpty);
    expect(browser.opens, 0);
  });

  group('texto formatado no editor', () {
    const template =
        '<p class="Texto_Justificado_Recuo_Primeira_Linha">Eu, {{orientador}}, requeiro.</p>\n'
        '<p class="Texto_Alinhado_Esquerda">&nbsp;</p>\n'
        '<p class="Texto_Alinhado_Esquerda"><strong>Nome:</strong> {{nome_completo}}</p>\n'
        '<p class="Texto_Centralizado"><strong>{{titulo|upper}}</strong></p>';

    Future<WebProcess> createDocument({bool save = false, String? value}) =>
        service.saveProcess({
          'name': 'Documento',
          'url': 'https://example.com/sei',
          'outputDirectory': directory.path,
          'delayMinMs': 0,
          'delayMaxMs': 0,
          'documentTemplate': template,
          'steps': [
            {'id': 'salvar', 'action': 'click', 'selector': '#btnSalvar'},
            {
              'id': 'texto',
              'action': 'fillEditor',
              'window': 'nova',
              'save': save,
              'value': ?value,
            },
          ],
        });

    test(
      'preenche o modelo com valores escapados, ajuste por campo, nova aba e situação intermediária',
      () async {
        final item = await createDocument();
        await service.saveRecord(item.id, {
          'orientador': 'Prof. A & B',
          'nome_completo': 'Ana <Teste>',
          'titulo': 'controle ótimo',
        });
        final result = await service.run(item.id);
        expect(result['awaiting'], 1);
        expect(result['success'], 0);
        expect(browser.actions, [
          ('navigate', 'https://example.com/sei'),
          ('click', ''),
          ('window', 'nova'),
          (
            'fillEditor',
            '<p class="Texto_Justificado_Recuo_Primeira_Linha">Eu, Prof. A &amp; B, requeiro.</p>\n'
                '<p class="Texto_Alinhado_Esquerda">&nbsp;</p>\n'
                '<p class="Texto_Alinhado_Esquerda"><strong>Nome:</strong> Ana &lt;Teste&gt;</p>\n'
                '<p class="Texto_Centralizado"><strong>CONTROLE ÓTIMO</strong></p>',
          ),
        ]);
        final row = service.project(item.id).records.single;
        expect(row.status, 'awaiting');
        expect(row.statusLabel, 'Aguardando revisão/assinatura');
        expect(row.message, contains('sem salvar nem assinar'));
        expect(row.pending, isFalse);
        // Evidências: aba original antes, nova aba ao entrar nela, e depois.
        expect(browser.captures, [
          ('antes', false),
          ('antes', true),
          ('depois', false),
        ]);
        expect(
          await File('${row.outputPath}/antes_aba2.html').exists(),
          isTrue,
        );
        expect(browser.records, 1);
        expect(browser.ended, 1);
        await expectLater(
          service.run(item.id),
          throwsA(
            isA<CommandException>().having(
              (e) => e.code,
              'code',
              'sem_pendentes',
            ),
          ),
        );
        await runCommand('concluirRegistro', {
          'processId': item.id,
          'recordId': row.id,
        });
        expect(service.project(item.id).records.single.status, 'success');
      },
    );

    test(
      'campo do modelo ausente em um registro impede a execução e diz qual',
      () async {
        final item = await createDocument();
        await service.saveRecord(item.id, {
          'orientador': 'Prof. A',
          'nome_completo': 'Pessoa completa',
          'titulo': 'Título',
        });
        await service.saveRecord(item.id, {
          'orientador': 'Prof. B',
          'nome_completo': 'Pessoa sem título',
        });
        final missing = service.missingFields(item.id);
        expect(missing.single.record.label, 'Pessoa sem título');
        expect(missing.single.fields, ['titulo']);
        await expectLater(
          service.run(item.id),
          throwsA(
            isA<CommandException>()
                .having((e) => e.code, 'code', 'campo_ausente')
                .having(
                  (e) => e.message,
                  'message',
                  allOf(contains('Pessoa sem título'), contains('titulo')),
                ),
          ),
        );
        expect(browser.opens, 0);
        expect(browser.actions, isEmpty);
        expect(
          service.project(item.id).records.every((r) => r.pending),
          isTrue,
        );
      },
    );

    test('etapa sem HTML exige o modelo do documento', () async {
      final item = await createDocument();
      await service.saveDocumentTemplate(item.id, '');
      await expectLater(
        service.run(item.id),
        throwsA(
          isA<CommandException>().having((e) => e.code, 'code', 'modelo_vazio'),
        ),
      );
      expect(browser.opens, 0);
    });

    test('HTML próprio da etapa substitui o modelo do processo', () async {
      final item = await createDocument(
        save: true,
        value: '<p>{{nome_completo|trim|upper}}</p>',
      );
      expect(item.requiredFields, ['nome_completo']);
      await service.saveRecord(item.id, {'nome_completo': '  ana  '});
      await service.run(item.id);
      expect(browser.actions.last, ('fillEditor', '<p>ANA</p>'));
      expect(
        service.project(item.id).records.single.message,
        contains('preenchido e salvo'),
      );
    });

    test('ajuste e aba inválidos são recusados ao salvar', () async {
      final item = await createDocument();
      await expectLater(
        service.saveDocumentTemplate(item.id, '<p>{{nome|maiusculas}}</p>'),
        throwsA(
          isA<CommandException>().having(
            (e) => e.code,
            'code',
            'transformacao_invalida',
          ),
        ),
      );
      await expectLater(
        runCommand('adicionarEtapa', {
          'processId': item.id,
          'step': {'action': 'fillEditor', 'window': 'outra'},
        }),
        throwsA(
          isA<CommandException>().having(
            (e) => e.code,
            'code',
            'janela_invalida',
          ),
        ),
      );
      expect(service.project(item.id).documentTemplate, template);
    });

    test(
      'IA grava o modelo, vê a prévia escapada e os registros sem campo',
      () async {
        final item = await createDocument();
        await service.saveRecord(item.id, {
          'orientador': 'X & Y',
          'nome_completo': 'Ana',
        });
        final saved = await runCommand('salvarModeloDocumento', {
          'processId': item.id,
          'documentTemplate': '<p><strong>{{orientador}}</strong> {{sala}}</p>',
        });
        expect(saved.data['fields'], ['orientador', 'sala']);
        expect((saved.data['missing'] as List).single['fields'], ['sala']);
        final recordId = service.project(item.id).records.single.id;
        final preview = await runCommand('previaModelo', {
          'processId': item.id,
          'recordId': recordId,
        });
        expect(
          preview.data['html'],
          '<p><strong>X &amp; Y</strong> {{sala}}</p>',
        );
      },
    );

    test(
      'export/import leva o modelo do documento e as opções de aba',
      () async {
        final item = await createDocument(save: true);
        final path = await service.exportProcess(
          item.id,
          '${directory.path}/documento.json',
        );
        final imported = await service.importProcess(path);
        expect(imported.documentTemplate, template);
        expect(imported.steps.last.window, 'nova');
        expect(imported.steps.last.save, isTrue);
        expect(imported.steps.last.action, WebAction.fillEditor);
      },
    );
  });

  group('digitação, teclas e campos vazios', () {
    test('o schema das etapas oferece todas as ações', () {
      final action =
          (webStepSchema['properties'] as Map)['action'] as Map<String, Object>;
      expect(action['enum'], WebAction.values.map((a) => a.name).toList());
    });

    test('type, click por texto e key pela IA chegam ao navegador', () async {
      final item = await create(steps: []);
      for (final step in [
        {
          'id': 'busca',
          'action': 'type',
          'selector': '#txtInteressadoProcedimento',
          'value': '{{sigla|lower}}',
          'framePath': [0],
        },
        {
          'id': 'escolher',
          'action': 'click',
          'selector': '#divInfraAjaxtxtInteressadoProcedimento li',
          'value': 'Coordenação ({{sigla}})',
          'framePath': [0],
        },
        {'id': 'fechar', 'action': 'key', 'value': 'esc'},
      ]) {
        await runCommand('adicionarEtapa', {
          'processId': item.id,
          'step': step,
        });
      }
      await service.saveRecord(item.id, {'sigla': 'COCCA'});
      final result = await service.run(item.id);
      expect(
        result['success'],
        1,
        reason: service.project(item.id).records.single.message,
      );
      expect(browser.actions, [
        ('navigate', 'https://example.com/form'),
        ('type', 'cocca'),
        ('click', 'Coordenação (COCCA)'),
        ('key', 'Escape'),
        ('waitText', 'Resposta registrada'),
      ]);
      final steps = service.project(item.id).steps;
      expect(steps.first.action, WebAction.type);
      expect(steps.first.framePath, [0]);
      expect(steps.last.selector, isEmpty);
    });

    test('tecla desconhecida é recusada ao salvar a etapa', () async {
      final item = await create();
      await expectLater(
        runCommand('adicionarEtapa', {
          'processId': item.id,
          'step': {'action': 'key', 'value': 'F13'},
        }),
        throwsA(
          isA<CommandException>().having(
            (e) => e.code,
            'code',
            'tecla_invalida',
          ),
        ),
      );
      expect(webKeyName('arrowdown'), 'ArrowDown');
      expect(webKeyName('Esc'), 'Escape');
      expect(webKeyName(''), isNull);
    });

    test(
      'campo vazio no lote conta como ausente antes de abrir o navegador',
      () async {
        final item = await create();
        await service.saveRecord(item.id, {
          'nome_completo': 'Pessoa vazia',
          'whatsapp': '   ',
        });
        await service.saveRecord(item.id, {
          'nome_completo': 'Pessoa completa',
          'whatsapp': '34 99999-0000',
        });
        final missing = service.missingFields(item.id);
        expect(missing.single.record.label, 'Pessoa vazia');
        expect(missing.single.fields, ['whatsapp']);
        await expectLater(
          service.run(item.id),
          throwsA(
            isA<CommandException>()
                .having((e) => e.code, 'code', 'campo_ausente')
                .having(
                  (e) => e.message,
                  'message',
                  allOf(
                    contains('vazios'),
                    contains('"Pessoa vazia": whatsapp'),
                  ),
                ),
          ),
        );
        expect(browser.opens, 0);
        expect(browser.actions, isEmpty);
        expect(
          () => fillWebTemplate('{{x}}', {'x': ''}),
          throwsA(
            isA<CommandException>().having(
              (e) => e.message,
              'message',
              contains('vazio'),
            ),
          ),
        );
      },
    );
  });

  group('retomar a partir de uma etapa', () {
    const numero = '23117.088208/2026-88';

    // Como o TCC SEI: cria o processo, lê o número, reposiciona pelo número
    // (só necessário ao retomar), inclui e salva o documento.
    Future<WebProcess> createTcc({
      bool saveAs = true,
      String skipIfField = '',
    }) => create(
      steps: [
        {'id': 'tipo', 'action': 'fill', 'selector': '#tipo', 'value': 'TCC'},
        {
          'id': 'processo_salvar',
          'name': 'Salvar processo',
          'action': 'click',
          'selector': '#salvar',
          'createsRecord': true,
          'skipIfField': skipIfField,
        },
        {
          'id': 'ler_numero_processo',
          'action': 'read',
          'selector': '#numero',
          'saveAs': saveAs ? '{{processo_sei}}' : '',
        },
        {
          'id': 'pesquisa',
          'action': 'fill',
          'selector': '#txtPesquisaRapida',
          'value': '{{processo_sei}}',
          'runOnResume': true,
        },
        {
          'id': 'pesquisa_enter',
          'action': 'key',
          'value': 'Enter',
          'runOnResume': true,
        },
        {
          'id': 'incluir_documento',
          'name': 'Incluir Documento',
          'action': 'click',
          'selector': '#incluir',
        },
        {
          'id': 'documento_salvar',
          'action': 'click',
          'selector': '#salvarDocumento',
          'createsRecord': true,
        },
        {
          'id': 'texto',
          'action': 'fill',
          'selector': '#texto',
          'value': '{{nome_completo}}',
        },
      ],
    );

    test(
      'falha depois de criar: progresso a cada etapa, valor lido no registro e retomada sem duplicar',
      () async {
        final item = await createTcc();
        expect(item.steps[2].saveAs, 'processo_sei');
        await service.saveRecord(item.id, {'nome_completo': 'Keslley'});
        final rowId = service.project(item.id).records.single.id;
        browser.reads['ler_numero_processo'] = numero;
        browser.failStep = 'incluir_documento';
        WebRecord? during;
        browser.onStep = (step) {
          if (step.id == 'incluir_documento') {
            during = service.project(item.id).records.single;
          }
        };
        // {{processo_sei}} vem da leitura: não falta no início.
        expect((await service.run(item.id))['failed'], 1);
        expect(during!.status, 'running');
        expect(during!.lastCompletedStepId, 'pesquisa_enter');
        var row = service.project(item.id).records.single;
        expect(row.status, 'failed');
        expect(row.failedStepId, 'incluir_documento');
        expect(row.failedStepIndex, 5);
        expect(row.lastCompletedStepIndex, 4);
        expect(row.values['processo_sei'], numero);
        expect(row.extracted['ler_numero_processo'], numero);
        expect(
          service.project(item.id).statusText(row),
          'Falhou na etapa 6/8 · Incluir Documento',
        );

        // Reabrir desde o início avisa e sugere retomar na etapa 6.
        await expectLater(
          runCommand('reabrirRegistro', {
            'processId': item.id,
            'recordId': rowId,
          }),
          throwsA(
            isA<CommandException>()
                .having((e) => e.code, 'code', 'duplicidade')
                .having(
                  (e) => e.message,
                  'message',
                  allOf(
                    contains(numero),
                    contains('Salvar processo'),
                    contains('criar outro'),
                    contains('retomar a partir da etapa 6/8'),
                  ),
                ),
          ),
        );
        expect(service.project(item.id).records.single.status, 'failed');
        await expectLater(
          service.run(item.id, recordIds: [rowId], startStepId: 'tipo'),
          throwsA(
            isA<CommandException>().having(
              (e) => e.code,
              'code',
              'duplicidade',
            ),
          ),
        );

        final listed =
            (await runCommand('listar', {})).data['processes'] as List;
        final listedRow = (listed.single['records'] as List).single as Map;
        expect(listedRow['failedStep'], {
          'id': 'incluir_documento',
          'number': 6,
          'name': 'Incluir Documento',
        });
        expect(listedRow['lastCompletedStep']['number'], 5);
        expect(listedRow['resumeStep']['id'], 'incluir_documento');
        expect(
          (listedRow['createdOnSite'] as List).single['step']['id'],
          'processo_salvar',
        );

        // Retomar de onde parou: reposiciona pelo número e segue, sem
        // clicar de novo em Salvar processo.
        browser.actions.clear();
        browser.failStep = null;
        final opens = browser.opens;
        final result = await runCommand('retomarRegistro', {
          'processId': item.id,
          'recordId': rowId,
        });
        expect(result.data['success'], 1);
        expect(browser.opens, opens + 1);
        expect(browser.actions, [
          ('navigate', 'https://example.com/form'),
          ('fill', numero),
          ('key', 'Enter'),
          ('click', ''),
          ('click', ''),
          ('fill', 'Keslley'),
          ('waitText', 'Resposta registrada'),
        ]);
        row = service.project(item.id).records.single;
        expect(row.status, 'success');
        expect(row.lastCompletedStepId, 'texto');
        expect(row.failedStepId, isEmpty);
        expect(row.extracted['ler_numero_processo'], numero);
        expect(
          commands['acoesWeb.retomarRegistro']!.approval,
          CommandApproval.required,
        );

        // Confirmar a duplicidade reabre e executa tudo de novo.
        await service.resetRecord(item.id, rowId, allowDuplicate: true);
        row = service.project(item.id).records.single;
        expect(row.pending, isTrue);
        expect(row.restartConfirmed, isTrue);
        browser.actions.clear();
        browser.reads['ler_numero_processo'] = '23117.000001/2026-01';
        expect((await service.run(item.id))['success'], 1);
        expect(browser.actions.where((a) => a.$1 == 'click'), hasLength(3));
        row = service.project(item.id).records.single;
        expect(row.restartConfirmed, isFalse);
        expect(row.values['processo_sei'], '23117.000001/2026-01');
      },
    );

    test(
      'registro antigo sem progresso: saveAs preenche o campo a partir do extracted e a retomada começa depois da leitura',
      () async {
        final item = await createTcc(saveAs: false);
        await KeyValueStore().writeJson(WebProcessService.key, [
          {
            ...item.toJson(),
            'records': [
              {
                'id': 'yugo',
                'values': {'nome_completo': 'Yugo'},
                'status': 'failed',
                'message': 'Componente não encontrado.',
                'extracted': {'ler_numero_processo': '23117.088209/2026-22'},
              },
              {
                'id': 'novo',
                'values': {'nome_completo': 'Registro novo'},
              },
            ],
          },
        ]);
        await service.load();
        final update = await runCommand('atualizarEtapa', {
          'processId': item.id,
          'stepId': 'ler_numero_processo',
          'step': {'saveAs': 'processo_sei'},
        });
        expect(update.data['filled'], [
          {
            'recordId': 'yugo',
            'label': 'Yugo',
            'field': 'processo_sei',
            'value': '23117.088209/2026-22',
          },
        ]);
        var process = service.project(item.id);
        final yugo = process.records.first;
        expect(yugo.values['processo_sei'], '23117.088209/2026-22');
        expect(process.records.last.values.containsKey('processo_sei'), false);
        expect(process.statusText(yugo), 'Falhou');
        expect(process.resumeIndex(yugo), 3);
        expect(
          process.duplicateMessage(
            process.duplicateRisks(yugo, process.runPlan()).single,
          ),
          contains('processo_sei: 23117.088209/2026-22'),
        );

        // Começa na etapa 6 e para depois da 7: o registro fica
        // interrompido e retoma na 8.
        final partial = await runCommand('executarProcesso', {
          'processId': item.id,
          'recordIds': ['yugo'],
          'startStepNumber': 6,
          'endStepId': 'documento_salvar',
        });
        expect(partial.data['partial'], 1);
        expect(browser.actions, [
          ('navigate', 'https://example.com/form'),
          ('fill', '23117.088209/2026-22'),
          ('key', 'Enter'),
          ('click', ''),
          ('click', ''),
        ]);
        process = service.project(item.id);
        expect(process.records.first.status, 'review');
        expect(
          process.statusText(process.records.first),
          'Interrompido na etapa 8/8 · Preencher campo',
        );
        expect(process.records.last.pending, isTrue);

        browser.actions.clear();
        await runCommand('retomarRegistro', {
          'processId': item.id,
          'recordId': 'yugo',
        });
        expect(browser.actions.map((a) => a.$1), [
          'navigate',
          'fill',
          'key',
          'fill',
          'waitText',
        ]);
        expect(service.project(item.id).records.first.status, 'success');

        // O registro novo continua rodando do início normalmente.
        browser.actions.clear();
        expect((await service.run(item.id))['success'], 1);
        expect(browser.actions.where((a) => a.$1 == 'click'), hasLength(3));
        expect(
          service.project(item.id).records.last.values['processo_sei'],
          'Texto lido',
        );
      },
    );

    test('interrupção, skipIfField e campo ausente na retomada', () async {
      final item = await createTcc(skipIfField: 'processo_sei');
      await service.saveRecord(item.id, {
        'nome_completo': 'Com processo',
        'processo_sei': numero,
      });
      await service.saveRecord(item.id, {'nome_completo': 'Sem processo'});
      final ids = service.project(item.id).records.map((r) => r.id).toList();

      // Sem processo, retomar na etapa 6 exige {{processo_sei}}.
      await expectLater(
        service.run(
          item.id,
          recordIds: [ids.last],
          startStepId: 'incluir_documento',
        ),
        throwsA(
          isA<CommandException>()
              .having((e) => e.code, 'code', 'campo_ausente')
              .having(
                (e) => e.message,
                'message',
                contains('"Sem processo": processo_sei'),
              ),
        ),
      );
      expect(browser.opens, 0);
      await expectLater(
        service.run(item.id, recordIds: [ids.last], resume: true),
        throwsA(
          isA<CommandException>().having(
            (e) => e.code,
            'code',
            'sem_progresso',
          ),
        ),
      );

      browser.onStep = (step) {
        if (step.id == 'incluir_documento') service.stop();
      };
      final result = await service.run(item.id, recordIds: [ids.first]);
      expect(result['cancelled'], isTrue);
      // Com processo_sei preenchido, Salvar processo foi pulado.
      expect(browser.actions.where((a) => a.$1 == 'click'), hasLength(1));
      var process = service.project(item.id);
      final first = process.records.first;
      expect(first.status, 'review');
      expect(first.failedStepId, 'documento_salvar');
      expect(process.statusText(first), 'Interrompido na etapa 7/8 · Clicar');
      expect(process.duplicateRisks(first, process.runPlan()), isEmpty);

      browser.onStep = null;
      browser.actions.clear();
      await service.run(item.id, recordIds: [ids.first], resume: true);
      expect(browser.actions.map((a) => a.$1), [
        'navigate',
        'fill',
        'key',
        'click',
        'fill',
        'waitText',
      ]);
      process = service.project(item.id);
      expect(process.records.first.status, 'success');
      expect(process.records.last.pending, isTrue);
    });

    test(
      'saveAs só vale em read e duplicar processo não copia o valor lido',
      () async {
        final item = await createTcc();
        await expectLater(
          runCommand('atualizarEtapa', {
            'processId': item.id,
            'stepId': 'tipo',
            'step': {'saveAs': 'x'},
          }),
          throwsA(
            isA<CommandException>().having(
              (e) => e.code,
              'code',
              'etapa_invalida',
            ),
          ),
        );
        await service.saveRecord(item.id, {
          'nome_completo': 'A',
          'processo_sei': numero,
        });
        final copy = await service.duplicateProcess(item.id, includeData: true);
        expect(copy.records.single.values, {'nome_completo': 'A'});
        expect(copy.fields, contains('processo_sei'));
        final schema = webStepSchema['properties'] as Map;
        expect(
          schema.keys,
          containsAll([
            'saveAs',
            'runOnResume',
            'createsRecord',
            'skipIfField',
          ]),
        );
      },
    );
  });

  group('ajuste automático do componente', () {
    const arvore = ['ifrArvore'];
    const visualizacao = ['ifrConteudoVisualizacao'];

    // O localizador acha o componente no quadro da visualização enquanto a
    // etapa aponta para a árvore.
    WebStepFix? outroQuadro(WebStep step) =>
        framePathLabel(step.framePath) == framePathLabel(visualizacao)
        ? null
        : WebStepFix(
            selector: step.selector,
            framePath: visualizacao,
            reason:
                'o quadro ifrArvore não tinha o componente; achado no quadro ifrConteudoVisualizacao',
            at: DateTime.now().toIso8601String(),
          );

    Future<WebProcess> createIncluir({bool autoApply = false}) async {
      final item = await create(
        steps: [
          {
            'id': 'incluir',
            'action': 'click',
            'selector': '#divArvoreAcoes a[href*="documento_escolher_tipo"]',
            'target': 'Incluir Documento',
            'framePath': arvore,
          },
        ],
      );
      expect(item.steps.single.target, 'Incluir Documento');
      expect(item.steps.single.framePath, arvore);
      await service.saveRecord(item.id, {'nome_completo': 'Keslley'});
      await service.saveRecord(item.id, {'nome_completo': 'Yugo'});
      return autoApply
          ? service.saveProcess({'id': item.id, 'autoApplyFixes': true})
          : item;
    }

    test(
      'padrão: fica como sugestão, uma única vez, e só muda a etapa ao aceitar',
      () async {
        final item = await createIncluir();
        final seen = <String>[];
        browser.fixes['incluir'] = (step) {
          seen.add(framePathLabel(step.framePath));
          return outroQuadro(step);
        };
        final result = await service.run(item.id);
        expect(result['success'], 2);
        // Sem aplicar: os dois registros usaram a etapa como estava.
        expect(seen, ['ifrArvore', 'ifrArvore']);
        var step = service.project(item.id).steps.single;
        expect(step.framePath, arvore);
        expect(step.fix!.applied, isFalse);
        expect(step.fix!.framePath, visualizacao);
        expect(step.fix!.reason, contains('ifrConteudoVisualizacao'));
        expect(step.toJson()['fix'], isA<Map>());
        expect(WebStep.fromJson(step.toJson()).fix!.framePath, visualizacao);

        final accepted = await runCommand('ajusteEtapa', {
          'processId': item.id,
          'stepId': 'incluir',
          'accept': true,
        });
        expect(accepted.ok, isTrue);
        step = service.project(item.id).steps.single;
        expect(step.framePath, visualizacao);
        expect(step.fix, isNull);
        await expectLater(
          service.resolveFix(item.id, 'incluir', accept: true),
          throwsA(
            isA<CommandException>().having(
              (e) => e.code,
              'code',
              'ajuste_ausente',
            ),
          ),
        );
      },
    );

    test(
      'aplicar automaticamente: corrige na hora, o próximo registro já usa o ajuste e desfazer volta ao original',
      () async {
        final item = await createIncluir(autoApply: true);
        expect(item.autoApplyFixes, isTrue);
        final seen = <String>[];
        browser.fixes['incluir'] = (step) {
          seen.add(framePathLabel(step.framePath));
          return outroQuadro(step);
        };
        final result = await service.run(item.id);
        expect(result['success'], 2);
        expect(seen, ['ifrArvore', 'ifrConteudoVisualizacao']);
        var step = service.project(item.id).steps.single;
        expect(step.framePath, visualizacao);
        expect(step.fix!.applied, isTrue);
        expect(step.fix!.previousFramePath, arvore);
        expect(
          step.fix!.previousSelector,
          '#divArvoreAcoes a[href*="documento_escolher_tipo"]',
        );

        // Desfazer: a etapa volta ao que a pessoa configurou.
        await service.resolveFix(item.id, 'incluir', accept: false);
        step = service.project(item.id).steps.single;
        expect(step.framePath, arvore);
        expect(step.fix, isNull);
      },
    );

    test(
      'etapa só com o nome visível é válida; sem nenhum dos dois não',
      () async {
        final item = await create(
          steps: [
            {
              'id': 'publico',
              'action': 'check',
              'target': 'Público',
              'framePath': ['ifrConteudoVisualizacao', 1],
            },
          ],
        );
        expect(item.steps.single.selector, isEmpty);
        expect(item.steps.single.framePath, ['ifrConteudoVisualizacao', 1]);
        expect(
          framePathLabel(item.steps.single.framePath),
          'ifrConteudoVisualizacao → quadro 2',
        );
        expect(parseFramePath(['0', ' ifrArvore ', 2.0]), [0, 'ifrArvore', 2]);
        await expectLater(
          create(
            steps: [
              {'id': 'publico', 'action': 'check'},
            ],
          ),
          throwsA(isA<CommandException>()),
        );
      },
    );
  });

  group('conferência do texto formatado', () {
    const expected =
        '<p class="A">Texto <strong>forte</strong>&nbsp;&nbsp;fim</p>\n<p class="B">&nbsp;</p>';

    test('aceita a normalização de espaços do editor', () {
      expect(
        richTextDifference(
          expected,
          '<p class="A">Texto <strong>forte</strong>&nbsp; fim</p><p class="B">&nbsp;</p>',
        ),
        isNull,
      );
    });

    test('acusa classe, negrito, parágrafos e texto diferentes', () {
      expect(
        richTextDifference(
          expected,
          '<p>Texto <strong>forte</strong> fim</p><p class="B">&nbsp;</p>',
        ),
        contains('sem a formatação A'),
      );
      expect(
        richTextDifference(
          expected,
          '<p class="A">Texto forte fim</p><p class="B">&nbsp;</p>',
        ),
        contains('negrito'),
      );
      expect(
        richTextDifference(expected, '<p class="A">Texto forte fim</p>'),
        contains('parágrafos'),
      );
      expect(
        richTextDifference(expected, '<p class="A">Outro</p>'),
        contains('texto'),
      );
    });
  });

  group('execução pelo agente e navegador sem resposta', () {
    late WebProcessService fast;
    late Map<String, ModuleCommand> fastCommands;
    setUp(() async {
      fast = WebProcessService(
        KeyValueStore(),
        driver: browser,
        delay: (_) => Future.value(),
        stepGrace: const Duration(milliseconds: 300),
        captureLimit: const Duration(milliseconds: 400),
      );
      await fast.load();
      fastCommands = {
        for (final command in webProcessCommands(fast)) command.id: command,
      };
    });
    tearDown(() async {
      if (!browser.release.isCompleted) browser.release.complete();
      await fast.waitIdle(const Duration(seconds: 10));
      fast.dispose();
    });

    Future<CommandResult> fastRun(String id, Map<String, dynamic> input) =>
        fastCommands['acoesWeb.$id']!.run(input, CommandOrigin.agent);

    Future<WebProcess> prepare({List<Map<String, Object?>>? steps}) async {
      final item = await create(steps: steps);
      await fast.load();
      await fast.saveRecord(item.id, {
        'nome_completo': 'Ana Teste',
        'whatsapp': '(34) 99999-0000',
      });
      return fast.project(item.id);
    }

    test(
      'execução longa pelo agente responde "em andamento" e status acompanha até o fim',
      () async {
        final item = await prepare();
        browser.hangStep = 'telefone';
        final started = await fastRun('executarProcesso', {
          'processId': item.id,
          'waitSeconds': 1,
        });
        expect(started.ok, isTrue);
        expect(started.data['running'], isTrue);
        expect(started.data['busy'], isTrue);
        expect('${started.data['stage']}', contains('Etapa 2/4'));
        expect(started.message, contains('acoesWeb.status'));
        // A tela vê a mesma execução (Parar habilitado, etapa atual).
        expect(fast.busy, isTrue);
        expect(fast.activeProjectId, item.id);
        final running = await fastRun('status', {});
        expect(running.data['busy'], isTrue);
        expect((running.data['lastRun'] as Map)['running'], isTrue);

        browser.release.complete();
        final done = await fastRun('status', {'waitSeconds': 10});
        expect(done.data['busy'], isFalse);
        final last = done.data['lastRun'] as Map;
        expect(last['running'], isFalse);
        expect(last['success'], 1);
        expect('${last['outputPath']}', isNotEmpty);
        final records = done.data['records'] as List;
        expect((records.single as Map)['status'], 'success');
        expect((done.data['log'] as List).join('\n'), contains('Etapa 4/4'));
      },
    );

    test('parar interrompe a etapa sem resposta e libera o processo', () async {
      final item = await prepare();
      browser.hangStep = 'telefone';
      final started = await fastRun('executarProcesso', {
        'processId': item.id,
        'waitSeconds': 1,
      });
      expect(started.data['running'], isTrue);
      await expectLater(
        fast.saveRecord(item.id, {'nome_completo': 'Outra'}),
        throwsA(
          isA<CommandException>().having((e) => e.code, 'code', 'em_execucao'),
        ),
      );
      final stop = await fastRun('parar', {'waitSeconds': 5});
      expect(stop.data['stopped'], isTrue);
      expect(stop.message, contains('interrompida'));
      expect(fast.busy, isFalse);
      expect((stop.data['lastRun'] as Map)['cancelled'], isTrue);
      final row = fast.project(item.id).records.single;
      expect(row.status, 'review');
      expect(row.failedStepId, 'telefone');
      expect(row.lastCompletedStepId, 'nome');

      // Livre de novo: retoma de onde parou, sem repetir a etapa 1.
      browser
        ..hangStep = null
        ..actions.clear();
      final resumed = await fastRun('retomarRegistro', {
        'processId': item.id,
        'recordId': row.id,
      });
      expect(resumed.data['success'], 1);
      expect(browser.actions.map((a) => a.$1), [
        'navigate',
        'fill',
        'click',
        'read',
        'waitText',
      ]);
      expect(browser.actions[1].$2, '34999990000');
    });

    test(
      'navegador sem resposta: a etapa falha sozinha e capturas travadas não prendem o registro',
      () async {
        final item = await prepare(
          steps: [
            {
              'id': 'nome',
              'action': 'fill',
              'selector': '#nome',
              'value': '{{nome_completo}}',
              'timeoutSeconds': 1,
            },
            {
              'id': 'salvar',
              'action': 'click',
              'selector': '#salvar',
              'timeoutSeconds': 1,
            },
          ],
        );
        browser
          ..hangStep = 'salvar'
          ..hangCapture = true;
        final watch = Stopwatch()..start();
        final result = await fast.run(item.id);
        expect(watch.elapsed, lessThan(const Duration(seconds: 15)));
        expect(result['failed'], 1);
        expect(fast.busy, isFalse);
        final row = fast.project(item.id).records.single;
        expect(row.status, 'review');
        expect(row.uncertainStepId, 'salvar');
        expect(row.failedStepId, 'salvar');
        expect(row.lastCompletedStepId, 'nome');
        expect(row.message, contains('não respondeu'));
        expect(fast.log.join('\n'), contains('Captura "antes" indisponível'));
        expect(fast.lastRun?['failed'], 1);
      },
    );

    test(
      'etapa que cria cadastro termina antes de parar e o progresso protege contra duplicar',
      () async {
        final item = await prepare(
          steps: [
            {
              'id': 'nome',
              'action': 'fill',
              'selector': '#nome',
              'value': '{{nome_completo}}',
            },
            {
              'id': 'salvar',
              'name': 'Salvar',
              'action': 'click',
              'selector': '#salvar',
              'createsRecord': true,
            },
            {
              'id': 'ler',
              'action': 'read',
              'selector': '#numero',
              'saveAs': 'numero',
            },
          ],
        );
        browser.hangStep = 'salvar';
        final started = await fastRun('executarProcesso', {
          'processId': item.id,
          'waitSeconds': 1,
        });
        expect(started.data['running'], isTrue);
        final stop = await fastRun('parar', {'waitSeconds': 1});
        expect(stop.data['stopped'], isFalse);
        expect(stop.message, contains('cria cadastro'));
        browser.release.complete();
        expect(await fast.waitIdle(const Duration(seconds: 5)), isTrue);
        final process = fast.project(item.id);
        final row = process.records.single;
        expect(row.status, 'review');
        expect(row.lastCompletedStepId, 'salvar');
        expect(row.failedStepId, 'ler');
        expect(process.duplicateRisks(row, process.runPlan()), isNotEmpty);
      },
    );

    test(
      'erros de validação voltam na hora, sem execução em segundo plano',
      () async {
        final item = await prepare();
        final result = fastRun('executarProcesso', {
          'processId': item.id,
          'startStepNumber': 99,
        });
        await expectLater(
          result,
          throwsA(
            isA<CommandException>().having(
              (e) => e.code,
              'code',
              'etapa_nao_encontrada',
            ),
          ),
        );
        expect(fast.busy, isFalse);
        await fast.run(item.id);
        // Nada pendente: o erro chega na resposta, não fica "em andamento".
        await expectLater(
          fastRun('executarProcesso', {'processId': item.id}),
          throwsA(
            isA<CommandException>().having(
              (e) => e.code,
              'code',
              'sem_pendentes',
            ),
          ),
        );
        expect(fast.busy, isFalse);
      },
    );

    test(
      'listar resumido e por processo, para o agente gastar pouco',
      () async {
        await create();
        final item = await prepare();
        final result = await fastRun('listar', {
          'processId': item.id,
          'summary': true,
        });
        final processes = result.data['processes'] as List;
        expect(processes, hasLength(1));
        final only = processes.single as Map;
        expect(only.containsKey('documentTemplate'), isFalse);
        expect(
          (only['steps'] as List).first,
          allOf(
            containsPair('number', 1),
            containsPair('id', 'nome'),
            containsPair('action', 'fill'),
          ),
        );
        final record = (only['records'] as List).single as Map;
        expect(record['statusText'], 'Pendente');
        expect(record['label'], 'Ana Teste');
        await expectLater(
          fastRun('listar', {'processId': 'nao-existe'}),
          throwsA(
            isA<CommandException>().having(
              (e) => e.code,
              'code',
              'processo_nao_encontrado',
            ),
          ),
        );
      },
    );

    test(
      'acceptDialog vai e volta pela IA e a execução aceita waitSeconds',
      () {
        expect(
          (webStepSchema['properties'] as Map).containsKey('acceptDialog'),
          isTrue,
        );
        final step = WebStep.fromJson({
          'id': 'excluir',
          'action': 'click',
          'selector': '#excluir',
          'acceptDialog': true,
        });
        expect(WebStep.fromJson(step.toJson()).acceptDialog, isTrue);
        for (final id in ['executarProcesso', 'retomarRegistro']) {
          final schema = fastCommands['acoesWeb.$id']!.inputSchema;
          expect(
            (schema['properties'] as Map).containsKey('waitSeconds'),
            isTrue,
          );
        }
        expect(fastCommands.containsKey('acoesWeb.status'), isTrue);
      },
    );
  });
}
