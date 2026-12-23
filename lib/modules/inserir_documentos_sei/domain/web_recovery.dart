import 'package:gestor_ufu/modules/inserir_documentos_sei/domain/web_process.dart';

/// Limits are clamped on import as well as in the UI. Old processes opt in
/// to deterministic recovery, with AI used only when a provider is available.
class WebRecoverySettings {
  const WebRecoverySettings({
    this.enabled = true,
    this.agent = true,
    this.learning = true,
    this.updateProcess = true,
    this.attempts = 2,
    this.agentCalls = 1,
    this.seconds = 90,
    this.contextChars = 12000,
  });
  final bool enabled, agent, learning, updateProcess;
  final int attempts, agentCalls, seconds, contextChars;

  factory WebRecoverySettings.fromJson(Map<String, dynamic> j) =>
      WebRecoverySettings(
        enabled: j['enabled'] as bool? ?? true,
        agent: j['agent'] as bool? ?? true,
        learning: j['learning'] as bool? ?? true,
        updateProcess: j['updateProcess'] as bool? ?? true,
        attempts: ((j['attempts'] as num?)?.toInt() ?? 2).clamp(0, 4),
        agentCalls: ((j['agentCalls'] as num?)?.toInt() ?? 1).clamp(0, 2),
        seconds: ((j['seconds'] as num?)?.toInt() ?? 90).clamp(5, 180),
        contextChars: ((j['contextChars'] as num?)?.toInt() ?? 12000).clamp(
          2000,
          24000,
        ),
      );
  Map<String, dynamic> toJson() => {
    'enabled': enabled,
    'agent': agent,
    'learning': learning,
    'updateProcess': updateProcess,
    'attempts': attempts,
    'agentCalls': agentCalls,
    'seconds': seconds,
    'contextChars': contextChars,
  };
}

/// A postcondition is observational: it cannot execute JS or another action.
/// Text may reference the current record; it is never sent to the AI.
class WebPostcondition {
  const WebPostcondition({
    required this.selector,
    this.text = '',
    this.framePath = const [],
    this.timeoutSeconds = 5,
  });
  final String selector, text;
  final List<Object> framePath;
  final int timeoutSeconds;
  Map<String, dynamic> toJson() => {
    'selector': selector,
    'text': text,
    'framePath': framePath,
    'timeoutSeconds': timeoutSeconds,
  };
  factory WebPostcondition.fromJson(Map<String, dynamic> j) => WebPostcondition(
    selector: j['selector'] as String? ?? '',
    text: j['text'] as String? ?? '',
    framePath: parseFramePath(j['framePath']),
    timeoutSeconds: ((j['timeoutSeconds'] as num?)?.toInt() ?? 5).clamp(1, 30),
  );
}

/// Only these failures prove the component action was not sent. A timeout
/// after a submit, or a disconnected browser, never gives that assurance.
bool webFailureBeforeAction(String code) => const {
  'elemento_ausente',
  'seletor_invalido',
  'quadro_ausente',
}.contains(code);

bool webReadOnly(WebStep s) => const {
  WebAction.wait,
  WebAction.waitText,
  WebAction.read,
  WebAction.pause,
}.contains(s.action);

bool webSensitiveIntent(WebStep s) => RegExp(
  r'(senha|password|passwd|pwd|captcha|autentica|multifator|assinar|sign\b|excluir|apagar|delete)',
  caseSensitive: false,
).hasMatch('${s.selector} ${s.target} ${s.name}');
