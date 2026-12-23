import 'dart:convert';

import 'package:uuid/uuid.dart';
import 'package:gestor_ufu/platform/contracts/ai_text.dart';
import 'package:gestor_ufu/platform/services/key_value_store.dart';
import 'package:gestor_ufu/modules/inserir_documentos_sei/domain/web_process.dart';
import 'package:gestor_ufu/modules/inserir_documentos_sei/domain/web_recovery.dart';
import 'package:gestor_ufu/modules/inserir_documentos_sei/application/web_browser_driver.dart';
import 'package:gestor_ufu/modules/inserir_documentos_sei/web_recovery_skill.dart';

/// Recovery cannot run arbitrary model-generated code, navigation or data.
/// The configured AI diagnoses a bounded DOM observation and chooses a control;
/// the executor owns validation, action dispatch, checkpoints and learning.
class WebRecoveryService {
  WebRecoveryService(this.store, this.driver, {this.ai});
  final KeyValueStore store;
  final WebBrowserDriver driver;
  final AiTextService? ai;
  static const prefix = 'inserir_documentos_sei.recovery.v1.';
  int _agentCalls = 0, _recoveries = 0;
  final _attempted = <String>{};
  final _evidence = <String, Map<String, dynamic>>{};
  void beginRun() {
    _agentCalls = 0;
    _recoveries = 0;
    _attempted.clear();
    _evidence.clear();
  }

  static String route(String raw) {
    final u = Uri.tryParse(raw);
    if (u == null || !u.hasAuthority) return '';
    final action = u.queryParameters['acao'];
    return '${u.scheme}://${u.host}:${u.port}${u.path}'
        '${action != null && RegExp(r"^[a-z_]{1,80}$").hasMatch(action) ? "?acao=$action" : ""}';
  }

  /// Applied to both AI context and durable diagnostics. The record is used
  /// only as a redaction dictionary; its values are never sent to the model.
  static String redact(String raw, Iterable<String> privateValues) {
    var text = raw;
    final values = privateValues.where((v) => v.trim().length >= 3).toList()
      ..sort((a, b) => b.length.compareTo(a.length));
    for (final v in values) {
      text = text.replaceAll(
        RegExp(RegExp.escape(v), caseSensitive: false),
        '[dado]',
      );
    }
    text = text.replaceAll(RegExp(r'https?://[^\s"<>]+'), '[url]');
    text = text.replaceAll(
      RegExp(r'[\w.+-]+@[\w.-]+\.[a-zA-Z]{2,}'),
      '[email]',
    );
    text = text.replaceAll(RegExp(r'\b\d[\d.() /-]{8,}\d\b'), '[numero]');
    text = text.replaceAll(
      RegExp(
        r'(senha|password|token|cookie|authorization|infra_hash)\s*[:=]\s*[^\s,;]+',
        caseSensitive: false,
      ),
      '[segredo]',
    );
    return text;
  }

  Future<List<Map<String, dynamic>>> history(String processId) async {
    final keys = await store.keys('${prefix}event.$processId.');
    final items = <Map<String, dynamic>>[];
    for (final key in keys) {
      final v = await store.readJson(key);
      if (v is Map) items.add(Map<String, dynamic>.from(v));
    }
    items.sort((a, b) => '${b['at']}'.compareTo('${a['at']}'));
    return items;
  }

  Future<void> event(
    String processId,
    String stepId,
    String state, {
    String code = '',
    String detail = '',
    Map<String, dynamic>? before,
    Map<String, dynamic>? after,
    String? learningId,
  }) async {
    final id = const Uuid().v4();
    await store.writeJson('${prefix}event.$processId.$id', {
      'id': id,
      'version': 1,
      'processId': processId,
      'stepId': stepId,
      'at': DateTime.now().toUtc().toIso8601String(),
      'state': state,
      'code': code,
      'detail': detail,
      'before': ?before,
      'after': ?after,
      'learningId': ?learningId,
    });
  }

  static Map<String, dynamic> location(WebStep s) => {
    'selector': s.selector,
    'target': s.target,
    'framePath': s.framePath,
  };

  static String identity(String scope, WebStep s) => jsonEncode([
    scope,
    s.action.name,
    s.target,
    s.selector,
    s.postcondition?.toJson(),
  ]);

  static bool _compatible(WebStep step, Map<String, dynamic> c) {
    if (c['sensitive'] == true || c['visible'] != true || c['unique'] != true) {
      return false;
    }
    final selector = c['selector'] as String? ?? '';
    if (selector.isEmpty ||
        webSensitiveIntent(
          WebStep(
            id: '',
            action: step.action,
            selector: selector,
            target: '${c['name'] ?? ''}',
          ),
        )) {
      return false;
    }
    final tag = c['tag'];
    final type = c['type'];
    return switch (step.action) {
      WebAction.fill || WebAction.type =>
        (tag == 'input' &&
                const [
                  'text',
                  'search',
                  'email',
                  'tel',
                  'number',
                  'url',
                ].contains(type)) ||
            tag == 'textarea',
      WebAction.select => tag == 'select',
      WebAction.check || WebAction.uncheck =>
        tag == 'input' && const ['radio', 'checkbox'].contains(type),
      WebAction.click => tag == 'button' || tag == 'a' || c['role'] == 'button',
      WebAction.read || WebAction.wait || WebAction.waitText => true,
      _ => false,
    };
  }

  /// Returns a candidate stage, not a claim of success. Call [validated] only
  /// after the action and its postcondition have both succeeded.
  Future<WebStep?> propose({
    required WebProcess process,
    required WebStep step,
    required String code,
    required Map<String, String> values,
    required void Function(String) stage,
    required void Function() check,
    Future<void>? cancelled,
  }) async {
    final settings = process.recovery;
    if (!settings.enabled ||
        webSensitiveIntent(step) ||
        _recoveries >= 10 ||
        (!webFailureBeforeAction(code) && !webReadOnly(step))) {
      return null;
    }
    if (!webReadOnly(step) && step.postcondition == null) return null;
    check();
    _recoveries++;
    stage('Falha identificada: $code. Recuperação automática.');
    await event(process.id, step.id, 'failure', code: code);
    final observation = await driver
        .recoveryObservation(step)
        .timeout(const Duration(seconds: 8));
    check();
    // Never recover onto an authentication page, even if a field happens to
    // have the old selector. No credentials are read to make this decision.
    if (observation['authentication'] == true) {
      stage('Aguardando intervenção humana: autentique-se no próprio site.');
      await event(process.id, step.id, 'waiting_user', code: 'sessao_expirada');
      return null;
    }
    final scope = route('${observation['url'] ?? ''}');
    if (scope.isEmpty ||
        Uri.parse(scope).origin != Uri.parse(process.url).origin) {
      return null;
    }
    final candidates = [
      for (final c in observation['candidates'] as List? ?? [])
        if (c is Map && _compatible(step, Map<String, dynamic>.from(c)))
          Map<String, dynamic>.from(c),
    ];
    if (candidates.isEmpty) return null;
    final signature = identity(scope, step);
    Map<String, dynamic>? chosen;
    if (settings.learning) {
      for (final key in await store.keys('${prefix}knowledge.')) {
        final entry = await store.readJson(key);
        if (entry is! Map ||
            entry['identity'] != signature ||
            entry['disabled'] == true) {
          continue;
        }
        final matching = candidates
            .where(
              (c) =>
                  c['selector'] == entry['selector'] &&
                  jsonEncode(c['framePath']) ==
                      jsonEncode(entry['framePath']) &&
                  c['tag'] == entry['tag'] &&
                  c['type'] == entry['type'] &&
                  c['role'] == entry['role'] &&
                  c['name'] == entry['name'] &&
                  c['form'] == entry['form'],
            )
            .toList();
        if (matching.length == 1) {
          chosen = matching.single;
          break;
        }
      }
      if (chosen != null) {
        stage('Recuperação por aprendizado validado, sem chamar a IA.');
      }
    }
    // Configured alternatives are operational authorizations, not generated
    // navigation. They still must resolve to one compatible live component.
    if (chosen == null) {
      for (final alternative in step.alternatives) {
        final matching = candidates
            .where(
              (c) =>
                  c['selector'] == alternative['selector'] &&
                  jsonEncode(c['framePath']) ==
                      jsonEncode(alternative['framePath'] ?? []),
            )
            .toList();
        if (matching.length == 1) {
          chosen = matching.single;
          break;
        }
      }
    }
    if (chosen == null &&
        settings.agent &&
        ai != null &&
        _agentCalls < settings.agentCalls) {
      // Require a fixed intention, not only a stale selector or arbitrary name.
      if (step.target.trim().isEmpty) return null;
      _agentCalls++;
      stage('Agente analisando a etapa e a skill de recuperação.');
      final context = {
        'process': process.name,
        'stepId': step.id,
        'action': step.action.name,
        'intent': step.target,
        'error': code,
        'previous': process.steps
            .takeWhile((s) => s.id != step.id)
            .map((s) => s.label)
            .toList()
            .reversed
            .take(4)
            .toList(),
        'next': process.steps
            .skipWhile((s) => s.id != step.id)
            .skip(1)
            .take(3)
            .map((s) => s.label)
            .toList(),
        'candidates': candidates,
        'hasPostcondition': step.postcondition != null,
      };
      final prompt = redact(jsonEncode(context), values.values);
      // Do not truncate JSON: an oversized observation is refused instead.
      if (prompt.length > settings.contextChars) return null;
      final provider = ai!;
      final answer = await (provider is BoundedAiTextService
          ? provider.gerarLimitado(
              sistema: webRecoverySkill,
              prompt: prompt,
              limite: Duration(seconds: settings.seconds),
              cancelado: cancelled,
            )
          : provider
                .gerar(sistema: webRecoverySkill, prompt: prompt)
                .timeout(Duration(seconds: settings.seconds)));
      check();
      if (answer.length > 4000) return null;
      Map? proposal;
      try {
        proposal =
            jsonDecode(
                  answer.trim().replaceAll(
                    RegExp(r'^```(?:json)?\s*|\s*```$'),
                    '',
                  ),
                )
                as Map?;
      } on FormatException {
        return null;
      }
      final index = proposal?['candidate'];
      if (index is int && index >= 0 && index < candidates.length) {
        chosen = candidates[index];
      }
      // Model explanations are deliberately not persisted: they may echo PII
      // or page instructions. Only trusted executor states are durable.
    }
    if (chosen == null) return null;
    check();
    final attemptKey =
        '$signature:${jsonEncode(location(WebStep(id: step.id, action: step.action, selector: chosen['selector'] as String, framePath: parseFramePath(chosen['framePath']))))}';
    if (!_attempted.add(attemptKey)) return null;
    final selector = chosen['selector'] as String;
    // Sensitive/personal selectors cannot enter durable learning or AI output.
    if (redact(selector, values.values) != selector ||
        redact('${chosen['name'] ?? ''}', values.values) !=
            '${chosen['name'] ?? ''}') {
      return null;
    }
    _evidence[step.id] = {...chosen, 'scope': scope};
    stage('Correção proposta; validando componente e pós-condição.');
    return WebStep.fromJson({
      ...step.toJson(),
      'selector': selector,
      'framePath': chosen['framePath'],
      'target': chosen['name'] ?? step.target,
    });
  }

  Future<void> validated(
    WebProcess process,
    WebStep before,
    WebStep after,
    Map<String, String> values,
  ) async {
    final candidate = _evidence.remove(before.id);
    final scope = '${candidate?['scope'] ?? ''}';
    String? learningId;
    if (process.recovery.learning &&
        candidate != null &&
        redact(before.selector, values.values) == before.selector &&
        redact(before.target, values.values) == before.target &&
        redact(jsonEncode(before.postcondition?.toJson()), values.values) ==
            jsonEncode(before.postcondition?.toJson()) &&
        redact('${candidate['name']}', values.values) ==
            '${candidate['name']}' &&
        redact('${candidate['form']}', values.values) ==
            '${candidate['form']}') {
      learningId = const Uuid().v4();
      await store.writeJson('${prefix}knowledge.$learningId', {
        'id': learningId,
        'version': 1,
        'identity': identity(scope, before),
        ...location(after),
        'tag': candidate['tag'],
        'type': candidate['type'],
        'role': candidate['role'],
        'name': candidate['name'],
        'form': candidate['form'],
        'category': 'element_resolution',
        'symptom': 'component_not_found',
        'strategy': 'validated_control_replacement',
        'validation': before.postcondition == null
            ? 'read_only_action'
            : 'explicit_postcondition',
        'restrictions': 'same_origin_route_action_intent_form',
        'successes': 1,
        'disabled': false,
        'at': DateTime.now().toUtc().toIso8601String(),
      });
    }
    // Location history contains no record values; reject private selectors.
    if (redact(jsonEncode(location(before)), values.values) !=
            jsonEncode(location(before)) ||
        redact(jsonEncode(location(after)), values.values) !=
            jsonEncode(location(after))) {
      return;
    }
    await event(
      process.id,
      before.id,
      'validated',
      before: location(before),
      after: location(after),
      learningId: learningId,
    );
  }

  /// A once-successful rule loses trust when its attempted application fails.
  /// Its audit trail remains available; it is not silently retried forever.
  Future<void> rejected(WebStep original) async {
    final candidate = _evidence.remove(original.id);
    if (candidate == null) return;
    final signature = identity('${candidate['scope']}', original);
    for (final key in await store.keys('${prefix}knowledge.')) {
      final entry = await store.readJson(key);
      if (entry is Map &&
          entry['identity'] == signature &&
          entry['selector'] == candidate['selector']) {
        await store.writeJson(key, {
          ...entry,
          'disabled': true,
          'failedAt': DateTime.now().toUtc().toIso8601String(),
        });
      }
    }
  }
}
