import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:gestor_ufu/modules/inserir_documentos_sei/application/web_process_service.dart';
import 'package:gestor_ufu/modules/inserir_documentos_sei/application/web_recovery_service.dart';
import 'package:gestor_ufu/modules/inserir_documentos_sei/domain/web_process.dart';
import 'package:gestor_ufu/modules/inserir_documentos_sei/domain/web_recovery.dart';
import 'package:gestor_ufu/platform/command/module_command.dart';
import 'package:gestor_ufu/platform/contracts/ai_text.dart';
import 'package:gestor_ufu/platform/services/key_value_store.dart';

import 'web_process_test.dart' show FakeWebBrowser;

class RecoveryAi implements AiTextService {
  int calls = 0;
  String answer = '{"candidate":0,"reason":"Same form, role and intent"}';
  String prompt = '', skill = '';
  @override
  Future<String> descricao() async => 'Fixture AI';
  @override
  Future<String> gerar({
    required String sistema,
    required String prompt,
  }) async {
    calls++;
    this.prompt = prompt;
    skill = sistema;
    return answer;
  }
}

class RecoveryBrowser extends FakeWebBrowser {
  String missing = '#old';
  String? errorCode;
  bool transient = false, authentication = false, postValid = true;
  int effects = 0, tried = 0, observations = 0;
  final performed = <WebStep>[];
  Future<void> Function(WebStep)? beforeDispatch;
  List<Map<String, dynamic>> candidates = [
    {
      'selector': '#new',
      'name': 'Salvar cadastro',
      'tag': 'button',
      'type': 'submit',
      'role': 'button',
      'framePath': <Object>[],
      'form': 'cadastro',
      'unique': true,
      'visible': true,
      'sensitive': false,
    },
  ];
  String url = 'https://example.com/form';
  @override
  Future<String?> perform(WebStep s, String value) async {
    await beforeDispatch?.call(s);
    performed.add(s);
    if (s.selector == missing && (!transient || tried++ == 0)) {
      if (errorCode != null) {
        if (s.action == WebAction.click) effects++;
      }
      throw CommandException(
        errorCode ?? 'elemento_ausente',
        'Fixture failure',
      );
    }
    effects += s.action == WebAction.click ? 1 : 0;
    return s.action == WebAction.read ? 'fixture' : null;
  }

  @override
  Future<Map<String, Object?>> recoveryObservation(WebStep s) async {
    observations++;
    return {
      'url': url,
      'authentication': authentication,
      'candidates': candidates,
    };
  }

  @override
  Future<bool> verifyPostcondition(WebPostcondition p, String text) async =>
      postValid;
}

class WaitingRecoveryAi extends RecoveryAi implements BoundedAiTextService {
  final requested = Completer<void>();
  final cancelled = Completer<void>();
  @override
  Future<String> gerarLimitado({
    required String sistema,
    required String prompt,
    required Duration limite,
    Future<void>? cancelado,
  }) async {
    requested.complete();
    await cancelado;
    cancelled.complete();
    throw StateError('Fixture cancelled');
  }
}

void main() {
  late Directory dir;
  late KeyValueStore store;
  late RecoveryBrowser browser;
  late RecoveryAi ai;
  late WebProcessService service;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    dir = await Directory.systemTemp.createTemp('gestor_recovery_');
    store = KeyValueStore();
    browser = RecoveryBrowser();
    ai = RecoveryAi();
    service = WebProcessService(
      store,
      driver: browser,
      ai: ai,
      delay: (_) async {},
      stepGrace: const Duration(milliseconds: 50),
    );
    await service.load();
  });
  tearDown(() async {
    service.dispose();
    await dir.delete(recursive: true);
  });

  Future<WebProcess> create({
    String? name,
    Map<String, dynamic> extra = const {},
    Map<String, dynamic> step = const {},
    List<Map<String, dynamic>>? steps,
  }) => service.saveProcess({
    'name': name ?? 'Fixture cadastro',
    'url': 'https://example.com/form',
    'outputDirectory': dir.path,
    'captureArtifacts': false,
    'delayMinMs': 0,
    'delayMaxMs': 0,
    'steps':
        steps ??
        [
          {
            'id': 'save',
            'action': 'click',
            'selector': '#old',
            'target': 'Cadastrar',
            'postcondition': {'selector': '#saved', 'text': 'Registrado'},
            ...step,
          },
        ],
    ...extra,
  });

  test(
    'automatic AI recovery validates, persists and completes existing process',
    () async {
      final p = await create();
      final result = await service.run(p.id);
      expect(result['success'], 1);
      expect(ai.calls, 1);
      expect(browser.effects, 1);
      expect(service.project(p.id).steps.single.selector, '#new');
      expect(ai.skill, contains('web-action-recovery'));
      expect(
        (await service.recovery.history(
          p.id,
        )).where((e) => e['state'] == 'validated'),
        hasLength(1),
      );
      expect(
        await store.keys('${WebRecoveryService.prefix}knowledge.'),
        hasLength(1),
      );
    },
  );
  test('future execution uses corrected process without AI', () async {
    final p = await create();
    await service.run(p.id);
    await service.run(p.id, restart: true);
    expect(ai.calls, 1);
    expect(browser.effects, 2);
  });
  test(
    'general knowledge benefits another process with identical intent/context',
    () async {
      final p = await create();
      await service.run(p.id);
      final other = await create(name: 'Another process');
      await service.run(other.id);
      expect(ai.calls, 1);
      expect(browser.effects, 2);
      expect(service.project(other.id).steps.single.selector, '#new');
    },
  );
  test('rollback restores previous location and revokes learning', () async {
    final p = await create();
    await service.run(p.id);
    final event = (await service.recovery.history(
      p.id,
    )).firstWhere((e) => e['state'] == 'validated');
    await service.rollbackRecovery(p.id, event['id'] as String);
    expect(service.project(p.id).steps.single.selector, '#old');
    for (final key in await store.keys(
      '${WebRecoveryService.prefix}knowledge.',
    )) {
      expect((await store.readJson(key) as Map)['disabled'], true);
    }
    await service.run(p.id, restart: true);
    expect(ai.calls, 2);
  });
  test('rollback refuses overwriting a later user edit', () async {
    final p = await create();
    await service.run(p.id);
    final event = (await service.recovery.history(
      p.id,
    )).firstWhere((e) => e['state'] == 'validated');
    await service.saveSteps(p.id, [
      service.project(p.id).steps.single.copyWith(selector: '#manual'),
    ]);
    await expectLater(
      service.rollbackRecovery(p.id, event['id'] as String),
      throwsA(isA<CommandException>()),
    );
  });
  test(
    'failed postcondition never learns nor dispatches another submit',
    () async {
      browser.postValid = false;
      final p = await create();
      final result = await service.run(p.id);
      expect(result['success'], 0);
      expect(browser.effects, 1);
      expect(
        await store.keys('${WebRecoveryService.prefix}knowledge.'),
        isEmpty,
      );
      expect(service.project(p.id).steps.single.selector, '#old');
      expect(service.project(p.id).records.single.uncertainStepId, 'save');
    },
  );
  test(
    'uncertain submitted operation is checked without retry or AI',
    () async {
      browser.errorCode = 'navegador_sem_resposta';
      final p = await create();
      final result = await service.run(p.id);
      expect(result['success'], 1);
      expect(browser.effects, 1);
      expect(ai.calls, 0);
    },
  );
  test(
    'uncertain result without proof requires review and cannot duplicate',
    () async {
      browser.errorCode = 'navegador_sem_resposta';
      browser.postValid = false;
      final p = await create();
      await service.run(p.id);
      expect(service.project(p.id).records.single.status, 'review');
      final before = browser.effects;
      await service.run(
        p.id,
        resume: true,
        recordIds: [service.project(p.id).records.single.id],
      );
      expect(browser.effects, before);
      expect(ai.calls, 0);
    },
  );
  test('persisted pre-dispatch marker survives application restart', () async {
    final p = await create(
      extra: {
        'records': [
          {
            'id': 'row',
            'values': {},
            'status': 'running',
            'uncertainStepId': 'save',
            'failedStepId': 'save',
            'failedStepIndex': 0,
          },
        ],
      },
    );
    await service.load();
    expect(service.project(p.id).records.single.status, 'review');
    await service.run(p.id, resume: true, recordIds: ['row']);
    expect(browser.effects, 0);
    expect(ai.calls, 0);
  });
  test(
    'transient component failure recovers deterministically without model',
    () async {
      browser.transient = true;
      final p = await create();
      await service.run(p.id);
      expect(browser.effects, 1);
      expect(ai.calls, 0);
    },
  );
  test('session expiry never invokes AI nor reauthenticates', () async {
    browser.authentication = true;
    final p = await create();
    await service.run(p.id);
    expect(ai.calls, 0);
    expect(browser.effects, 0);
    expect(service.log.join(), contains('autentique-se'));
  });
  test('cross-origin candidates are rejected', () async {
    browser.url = 'https://unrelated.example/form';
    final p = await create();
    await service.run(p.id);
    expect(ai.calls, 0);
    expect(browser.effects, 0);
  });
  test(
    'unproven mutation without postcondition is not changed by AI',
    () async {
      final p = await create(step: {'postcondition': null});
      await service.run(p.id);
      expect(ai.calls, 0);
      expect(browser.effects, 0);
    },
  );
  test('configured alternate selector is tried before AI', () async {
    final p = await create(
      step: {
        'alternatives': [
          {'selector': '#new', 'framePath': []},
        ],
      },
    );
    await service.run(p.id);
    expect(ai.calls, 0);
    expect(browser.effects, 1);
  });
  test('agent abstention and repeated failures are bounded', () async {
    ai.answer = '{"candidate":null}';
    final p = await create();
    await service.run(p.id);
    expect(ai.calls, 1);
    expect(browser.performed.where((s) => s.id == 'save'), hasLength(2));
    expect(await store.keys('${WebRecoveryService.prefix}knowledge.'), isEmpty);
  });
  test('malformed or out of range AI output cannot cause actions', () async {
    ai.answer = '{"candidate":999,"action":"delete","value":"evil"}';
    final p = await create();
    await service.run(p.id);
    expect(browser.effects, 0);
  });
  test('sensitive controls and signing actions cannot be selected', () async {
    browser.candidates.single['name'] = 'Assinar documento';
    final p = await create();
    await service.run(p.id);
    expect(browser.effects, 0);
    expect(ai.calls, 0);
  });
  test('incompatible radio cannot replace a select', () async {
    browser.candidates.single.addAll({
      'tag': 'input',
      'type': 'radio',
      'name': 'Formato',
    });
    final p = await create(step: {'action': 'select', 'value': 'Nato digital'});
    await service.run(p.id);
    expect(ai.calls, 0);
  });
  test('AI cannot change step values or record data', () async {
    ai.answer = '{"candidate":0,"value":"changed","action":"delete"}';
    final p = await create(step: {'value': 'original'});
    await service.run(p.id);
    final s = service.project(p.id).steps.single;
    expect(s.action, WebAction.click);
    expect(s.value, 'original');
  });
  test('diagnosis omits record secrets, URLs, email and CPF', () async {
    browser.candidates.single['form'] = 'alice@example.com';
    final p = await create(
      extra: {
        'records': [
          {
            'id': 'row',
            'values': {
              'nome': 'Alice Privada',
              'cpf': '123.456.789-00',
              'senha': 'nao_enviar_segredo',
            },
          },
        ],
      },
    );
    await service.run(p.id);
    expect(ai.prompt, isNot(contains('nao_enviar_segredo')));
    expect(ai.prompt, isNot(contains('Alice Privada')));
    expect(ai.prompt, isNot(contains('alice@example.com')));
    expect(
      WebRecoveryService.redact(
        'token=abc123 https://host/?senha=xyz 123.456.789-00',
        [],
      ),
      isNot(contains('abc123')),
    );
  });
  test(
    'learning scope includes origin, path and SEI action without session hash',
    () {
      expect(
        WebRecoveryService.route(
          'https://sei.example/controlador.php?acao=editar&infra_hash=secret',
        ),
        'https://sei.example:443/controlador.php?acao=editar',
      );
    },
  );
  test('budget is clamped and legacy process remains compatible', () {
    final p = WebProcess.fromJson({
      'id': 'x',
      'name': 'old',
      'url': 'https://example.com',
      'steps': [],
    });
    expect(p.recovery.enabled, true);
    expect(p.recovery.attempts, 2);
    expect(
      WebRecoverySettings.fromJson({
        'attempts': 999,
        'agentCalls': 999,
      }).agentCalls,
      2,
    );
    expect(WebProcess.fromJson(p.toJson()).toJson(), p.toJson());
  });
  test('disabled recovery preserves conventional failure behavior', () async {
    final p = await create(
      extra: {
        'recovery': {'enabled': false},
      },
    );
    await service.run(p.id);
    expect(ai.calls, 0);
    expect(browser.performed.where((s) => s.id == 'save'), hasLength(1));
  });
  test('learning disabled produces no reusable rule', () async {
    final p = await create(
      extra: {
        'recovery': {'learning': false},
      },
    );
    await service.run(p.id);
    expect(await store.keys('${WebRecoveryService.prefix}knowledge.'), isEmpty);
  });
  test('checkpoint is written before action dispatch', () async {
    final p = await create();
    var observed = false;
    browser.beforeDispatch = (s) async {
      if (s.id != 'save') return;
      final raw = await store.readJson(WebProcessService.key) as List;
      final row = (raw.single as Map)['records'][0] as Map;
      expect(row['uncertainStepId'], 'save');
      expect(row['failedStepId'], 'save');
      expect(row['lastCompletedStepId'], '');
      observed = true;
    };
    await service.run(p.id);
    expect(observed, true);
    final raw = await store.readJson(WebProcessService.key) as List;
    final record = (raw.single as Map)['records'] as List;
    expect(record.single['uncertainStepId'], '');
    expect(record.single['lastCompletedStepId'], 'save');
    expect(jsonEncode(raw), isNot(contains('Fixture failure')));
  });
  test(
    'temporary connection failure retries only an observational step',
    () async {
      browser
        ..transient = true
        ..errorCode = 'conexao_temporaria';
      final p = await create(step: {'action': 'wait', 'postcondition': null});
      expect((await service.run(p.id))['success'], 1);
      expect(ai.calls, 0);
      expect(browser.effects, 0);
    },
  );
  test('agent request budget is shared by all records in the run', () async {
    ai.answer = '{"candidate":null}';
    final p = await create(
      extra: {
        'records': [
          {'id': 'one', 'values': {}},
          {'id': 'two', 'values': {}},
        ],
      },
    );
    await service.run(p.id);
    expect(ai.calls, 1);
    expect(browser.effects, 0);
  });
  test(
    'stop cancels bounded provider and no late proposal is applied',
    () async {
      service.dispose();
      final waiting = WaitingRecoveryAi();
      service = WebProcessService(
        store,
        driver: browser,
        ai: waiting,
        delay: (_) async {},
      );
      await service.load();
      final p = await create();
      final running = service.run(p.id);
      await waiting.requested.future.timeout(const Duration(seconds: 3));
      service.stop();
      await running;
      await waiting.cancelled.future.timeout(const Duration(seconds: 1));
      expect(browser.effects, 0);
      expect(service.busy, false);
      expect(
        await store.keys('${WebRecoveryService.prefix}knowledge.'),
        isEmpty,
      );
    },
  );
  test('a learned rule failing its postcondition is revoked', () async {
    final p = await create();
    await service.run(p.id);
    browser.postValid = false;
    final other = await create(name: 'Changed external behavior');
    await service.run(other.id);
    for (final key in await store.keys(
      '${WebRecoveryService.prefix}knowledge.',
    )) {
      expect((await store.readJson(key) as Map)['disabled'], true);
    }
    expect(ai.calls, 1);
  });
  test(
    'repositioning failure cannot erase an earlier uncertain submission',
    () async {
      final p = await create(
        steps: [
          {
            'id': 'repos',
            'action': 'wait',
            'selector': '#old',
            'runOnResume': true,
          },
          {
            'id': 'save',
            'action': 'click',
            'selector': '#new',
            'postcondition': {'selector': '#saved', 'text': 'Registrado'},
          },
        ],
        extra: {
          'records': [
            {
              'id': 'row',
              'values': {},
              'status': 'review',
              'uncertainStepId': 'save',
              'failedStepId': 'save',
              'failedStepIndex': 1,
            },
          ],
        },
      );
      await service.run(p.id, resume: true, recordIds: ['row']);
      expect(service.project(p.id).records.single.uncertainStepId, 'save');
      expect(service.project(p.id).records.single.status, 'review');
      expect(browser.effects, 0);
    },
  );
  test('manual start cannot skip an unresolved external operation', () async {
    final p = await create(
      steps: [
        {'id': 'save', 'action': 'click', 'selector': '#new'},
        {'id': 'later', 'action': 'read', 'selector': '#new'},
      ],
      extra: {
        'records': [
          {
            'id': 'row',
            'values': {},
            'status': 'review',
            'uncertainStepId': 'save',
            'failedStepId': 'save',
            'failedStepIndex': 0,
          },
        ],
      },
    );
    await expectLater(
      service.run(p.id, startStepId: 'later', recordIds: ['row']),
      throwsA(
        isA<CommandException>().having(
          (e) => e.code,
          'code',
          'resultado_incerto',
        ),
      ),
    );
    expect(browser.effects, 0);
  });
}
