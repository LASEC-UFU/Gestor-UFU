import 'dart:math';
import 'package:gestor_ufu/modules/inserir_documentos_sei/domain/web_recovery.dart';

import 'package:gestor_ufu/platform/command/module_command.dart';

enum WebAction {
  fill('Preencher campo'),
  type('Digitar (teclado)'),
  click('Clicar'),
  key('Pressionar tecla'),
  select('Selecionar opção'),
  check('Marcar caixa'),
  uncheck('Desmarcar caixa'),
  wait('Aguardar elemento'),
  waitText('Aguardar texto'),
  read('Ler texto'),
  upload('Anexar arquivo'),
  navigate('Abrir endereço'),
  pause('Pausar'),
  fillEditor('Preencher texto formatado'),
  saveEditor('Salvar editor');

  const WebAction(this.label);
  final String label;

  /// A etapa age sobre um componente HTML (mesmo que o seletor seja opcional).
  bool get usesSelector => this != navigate && this != pause;

  /// O seletor é obrigatório. Em [fillEditor] e [saveEditor] ele é opcional:
  /// sem seletor, o editor editável da página é detectado automaticamente. Em
  /// [key], sem seletor a tecla vai para o componente que estiver em foco.
  bool get needsSelector =>
      usesSelector && !const [fillEditor, saveEditor, key].contains(this);
  bool get usesValue =>
      !const [wait, read, check, uncheck, saveEditor].contains(this);

  /// Ação sobre o editor de texto formatado (CKEditor).
  bool get usesEditor => this == fillEditor || this == saveEditor;

  /// Escreve texto num campo ([fill] ou [type]).
  bool get typesText => this == fill || this == type;
}

/// Ajustes aceitos em `transform` e nos filtros `{{campo|ajuste}}`.
const webValueTransforms = {'none', 'digits', 'trim', 'upper', 'lower'};

/// Teclas aceitas pela ação [WebAction.key] (nomes de `KeyboardEvent.key`,
/// exceto `Space`) e o rótulo mostrado na interface.
const webKeys = {
  'Enter': 'Enter',
  'Tab': 'Tab',
  'Escape': 'Esc',
  'ArrowDown': 'Seta para baixo',
  'ArrowUp': 'Seta para cima',
  'ArrowLeft': 'Seta para a esquerda',
  'ArrowRight': 'Seta para a direita',
  'Backspace': 'Backspace (apagar)',
  'Delete': 'Delete',
  'Home': 'Home',
  'End': 'End',
  'PageUp': 'Page Up',
  'PageDown': 'Page Down',
  'Space': 'Espaço',
};

/// Nome canônico da tecla em [webKeys] (sem diferenciar maiúsculas; `Esc`
/// vale `Escape`) ou `null`.
String? webKeyName(String value) {
  final wanted = value.trim().toLowerCase();
  if (wanted == 'esc') return 'Escape';
  return webKeys.keys.where((k) => k.toLowerCase() == wanted).firstOrNull;
}

/// Valor do lote que conta como ausente: inexistente ou só com espaços.
bool isBlankWebValue(String? value) => value == null || value.trim().isEmpty;

/// Nome de campo do lote informado em `saveAs`/`skipIfField`: aceita também
/// `{{campo}}`.
String webFieldName(String value) {
  final name = value.trim();
  final match = RegExp(r'^\{\{\s*([^{}|]+?)\s*\}\}$').firstMatch(name);
  return match == null ? name : match[1]!;
}

/// Aba/janela em que a etapa é executada.
/// `''`: a mesma da etapa anterior; `nova`: a aba aberta pelo site durante
/// este registro (por exemplo, o editor que abre depois de Salvar);
/// `original`: a aba inicial do processo.
const webStepWindows = ['', 'nova', 'original'];

final _placeholder = RegExp(r'\{\{\s*([^{}]+?)\s*\}\}');

(String, List<String>) _parsePlaceholder(String inner) {
  final parts = inner.split('|').map((p) => p.trim()).toList();
  return (parts.first, parts.skip(1).where((p) => p.isNotEmpty).toList());
}

/// Campos `{{campo}}` (ou `{{campo|ajuste}}`) usados em [text], sem repetição.
List<String> templateFields(String text) => {
  for (final match in _placeholder.allMatches(text))
    _parsePlaceholder(match[1]!).$1,
}.toList();

/// Ajustes `{{campo|ajuste}}` usados em [text].
Set<String> templateFilters(String text) => {
  for (final match in _placeholder.allMatches(text))
    ..._parsePlaceholder(match[1]!).$2,
};

String applyWebTransform(String value, String transform) => switch (transform) {
  'digits' => value.replaceAll(RegExp(r'\D'), ''),
  'trim' => value.trim(),
  'upper' => value.toUpperCase(),
  'lower' => value.toLowerCase(),
  _ => value,
};

/// Escapa um valor do lote para ser inserido como texto dentro de HTML.
/// Quebras de linha viram `<br>`.
String escapeHtmlText(String value) => value
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;')
    .replaceAll("'", '&#39;')
    .replaceAll('\r\n', '\n')
    .replaceAll('\n', '<br>');

/// Substitui `{{campo}}` pelos valores de [row]. Cada valor recebe
/// [transform] e depois os ajustes do próprio campo (`{{campo|upper}}`).
/// Com [html], o valor é escapado antes de entrar no modelo. Sem
/// [onMissing], campo inexistente ou vazio gera `campo_ausente`.
String fillWebTemplate(
  String text,
  Map<String, String> row, {
  String transform = 'none',
  bool html = false,
  String Function(String field)? onMissing,
}) => text.replaceAllMapped(_placeholder, (match) {
  final (field, filters) = _parsePlaceholder(match[1]!);
  final raw = row[field];
  if (raw == null || raw.trim().isEmpty) {
    if (onMissing != null) return onMissing(field);
    throw CommandException(
      'campo_ausente',
      raw == null
          ? 'O lote não contém o campo "$field".'
          : 'O campo "$field" está vazio no lote.',
    );
  }
  var value = applyWebTransform(raw, transform);
  for (final filter in filters) {
    value = applyWebTransform(value, filter);
  }
  return html ? escapeHtmlText(value) : value;
});

class WebStep {
  const WebStep({
    required this.id,
    required this.action,
    this.name = '',
    this.selector = '',
    this.value = '',
    this.transform = 'none',
    this.framePath = const [],
    this.timeoutSeconds = 30,
    this.window = '',
    this.save = false,
    this.saveAs = '',
    this.runOnResume = false,
    this.createsRecord = false,
    this.skipIfField = '',
    this.target = '',
    this.acceptDialog = false,
    this.fix,
    this.postcondition,
    this.alternatives = const [],
  });

  final String id, name, selector, value, transform;
  final WebAction action;

  /// Quadros internos até o componente: nomes (id/name do iframe, ex.:
  /// `ifrConteudoVisualizacao`) ou índices (formato antigo). Vazio: a
  /// página. É uma preferência: sem o componente ali, a busca continua nos
  /// outros quadros.
  final List<Object> framePath;

  /// Nome que a pessoa vê no componente (title, aria-label, alt da imagem,
  /// texto, rótulo, placeholder...), ex.: "Incluir Documento". Usado quando
  /// o seletor falha ou está vazio.
  final String target;

  /// Ajuste de seletor/quadro descoberto na execução (sugerido ou aplicado).
  final WebStepFix? fix;
  final WebPostcondition? postcondition;
  final List<Map<String, dynamic>> alternatives;
  final int timeoutSeconds;

  /// Uma de [webStepWindows].
  final String window;

  /// Somente em [WebAction.fillEditor]: clicar em Salvar do editor e aguardar
  /// a confirmação. Por padrão o usuário revisa e salva.
  final bool save;

  /// Somente em [WebAction.read]: campo do registro que recebe o valor lido
  /// (com [transform]). Vira `{{campo}}` nas etapas seguintes e fica no lote.
  final String saveAs;

  /// Reposicionamento: ao retomar a partir de uma etapa posterior, esta etapa
  /// roda antes dela (por exemplo, abrir o processo pelo número). Na execução
  /// normal, roda na sua posição.
  final bool runOnResume;

  /// A etapa cria um cadastro no site (por exemplo, Salvar processo). Repetir
  /// desde o início um registro que já passou por ela exige confirmação.
  final bool createsRecord;

  /// Campo do registro que, preenchido, faz a etapa ser pulada.
  final String skipIfField;

  /// Confirmação do site (confirm/prompt) aberta durante esta etapa: `true`
  /// responde OK; `false` (padrão) responde Cancelar. Avisos (alert) sempre
  /// são fechados com OK e anotados no log.
  final bool acceptDialog;

  /// Nome mostrado nas listas e mensagens.
  String get label => name.isEmpty ? action.label : name;

  /// Chave do valor lido em [WebRecord.extracted].
  String get extractKey => name.isEmpty ? id : name;

  /// A etapa é pulada para estes valores do registro ([skipIfField]).
  bool skippedFor(Map<String, String> values) =>
      skipIfField.isNotEmpty && !isBlankWebValue(values[skipIfField]);

  /// A etapa usa o modelo do documento do processo (valor vazio).
  bool get usesDocumentTemplate =>
      action == WebAction.fillEditor && value.trim().isEmpty;

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'action': action.name,
    'selector': selector,
    'value': value,
    'transform': transform,
    'framePath': framePath,
    'timeoutSeconds': timeoutSeconds,
    'window': window,
    'save': save,
    'saveAs': saveAs,
    'runOnResume': runOnResume,
    'createsRecord': createsRecord,
    'skipIfField': skipIfField,
    'target': target,
    'acceptDialog': acceptDialog,
    if (fix != null) 'fix': fix!.toJson(),
    if (postcondition != null) 'postcondition': postcondition!.toJson(),
    if (alternatives.isNotEmpty) 'alternatives': alternatives,
  };

  /// Cópia com outro componente, quadro ou ajuste ([clearFix] remove o
  /// ajuste).
  WebStep copyWith({
    String? selector,
    List<Object>? framePath,
    WebStepFix? fix,
    bool clearFix = false,
  }) => WebStep.fromJson({
    ...toJson(),
    'selector': ?selector,
    'framePath': ?framePath,
    'fix': clearFix ? null : (fix ?? this.fix)?.toJson(),
  });

  factory WebStep.fromJson(Map<String, dynamic> json) {
    final action = WebAction.values
        .where((a) => a.name == json['action'])
        .firstOrNull;
    if (action == null) {
      throw const CommandException(
        'acao_invalida',
        'Tipo de ação não reconhecido.',
      );
    }
    return WebStep(
      id: json['id'] as String? ?? '',
      name: json['name'] as String? ?? '',
      action: action,
      selector: json['selector'] as String? ?? '',
      value: json['value'] as String? ?? '',
      transform: json['transform'] as String? ?? 'none',
      framePath: parseFramePath(json['framePath']),
      timeoutSeconds: json['timeoutSeconds'] as int? ?? 30,
      window: json['window'] as String? ?? '',
      save: json['save'] as bool? ?? false,
      saveAs: webFieldName(json['saveAs'] as String? ?? ''),
      runOnResume: json['runOnResume'] as bool? ?? false,
      createsRecord: json['createsRecord'] as bool? ?? false,
      skipIfField: webFieldName(json['skipIfField'] as String? ?? ''),
      target: (json['target'] as String? ?? '').trim(),
      acceptDialog: json['acceptDialog'] as bool? ?? false,
      postcondition: json['postcondition'] is Map
          ? WebPostcondition.fromJson(
              Map<String, dynamic>.from(json['postcondition'] as Map),
            )
          : null,
      alternatives: (json['alternatives'] as List? ?? [])
          .whereType<Map>()
          .map((v) => Map<String, dynamic>.from(v))
          .toList(),
      fix: json['fix'] is Map
          ? WebStepFix.fromJson(Map<String, dynamic>.from(json['fix'] as Map))
          : null,
    );
  }

  /// Valor final da etapa para [row]. Em [WebAction.fillEditor] o resultado
  /// é HTML: o modelo da etapa (ou [documentTemplate], se a etapa não tiver
  /// valor) com os valores do lote escapados e ajustados um a um.
  String resolve(Map<String, String> row, {String documentTemplate = ''}) {
    if (!action.usesValue) return '';
    if (action == WebAction.fillEditor) {
      final template = usesDocumentTemplate ? documentTemplate : value;
      if (template.trim().isEmpty) {
        throw const CommandException(
          'modelo_vazio',
          'Cadastre o modelo do documento no processo ou informe o HTML na etapa.',
        );
      }
      return fillWebTemplate(template, row, transform: transform, html: true);
    }
    var result = applyWebTransform(fillWebTemplate(value, row), transform);
    if (action == WebAction.navigate) validateWebUrl(result);
    if (action == WebAction.key) return _keyOrThrow(result);
    if (action == WebAction.pause) {
      final seconds = double.tryParse(result.replaceAll(',', '.'));
      if (seconds == null || seconds < 0 || seconds > 60) {
        throw const CommandException(
          'pausa_invalida',
          'A pausa precisa estar entre 0 e 60 segundos.',
        );
      }
    }
    return result;
  }
}

/// framePath gravado: números são índices (formato antigo), textos são o
/// id/name do iframe.
List<Object> parseFramePath(Object? raw) => [
  for (final item in raw is List ? raw : const [])
    if (item is num)
      item.toInt()
    else if (int.tryParse('$item'.trim()) case final index?)
      index
    else
      '$item'.trim(),
];

/// framePath para mostrar: nomes como estão, índices a partir de 1.
String framePathLabel(List<Object> path) =>
    path.map((p) => p is int ? 'quadro ${p + 1}' : '$p').join(' → ');

/// Ajuste de uma etapa: o componente foi achado por outro caminho (outro
/// quadro, nome visível). [applied]: já gravado na etapa (com os valores
/// anteriores para desfazer); senão é só uma sugestão.
class WebStepFix {
  const WebStepFix({
    required this.selector,
    required this.framePath,
    required this.reason,
    this.at = '',
    this.applied = false,
    this.previousSelector = '',
    this.previousFramePath = const [],
  });
  final String selector, reason, at, previousSelector;
  final List<Object> framePath, previousFramePath;
  final bool applied;

  WebStepFix appliedFrom(WebStep step) => WebStepFix(
    selector: selector,
    framePath: framePath,
    reason: reason,
    at: at,
    applied: true,
    previousSelector: step.selector,
    previousFramePath: step.framePath,
  );

  bool sameLocation(WebStepFix other) =>
      selector == other.selector &&
      framePathLabel(framePath) == framePathLabel(other.framePath);

  Map<String, dynamic> toJson() => {
    'selector': selector,
    'framePath': framePath,
    'reason': reason,
    'at': at,
    'applied': applied,
    if (applied) 'previousSelector': previousSelector,
    if (applied) 'previousFramePath': previousFramePath,
  };

  factory WebStepFix.fromJson(Map<String, dynamic> json) => WebStepFix(
    selector: json['selector'] as String? ?? '',
    framePath: parseFramePath(json['framePath']),
    reason: json['reason'] as String? ?? '',
    at: json['at'] as String? ?? '',
    applied: json['applied'] as bool? ?? false,
    previousSelector: json['previousSelector'] as String? ?? '',
    previousFramePath: parseFramePath(json['previousFramePath']),
  );
}

String _keyOrThrow(String value) =>
    webKeyName(value) ??
    (throw CommandException(
      'tecla_invalida',
      'Tecla "$value" não reconhecida. Use ${webKeys.keys.join(', ')}.',
    ));

class WebRecord {
  const WebRecord({
    required this.id,
    required this.values,
    this.status = 'pending',
    this.message = '',
    this.outputPath = '',
    this.completedAt = '',
    this.extracted = const {},
    this.lastCompletedStepId = '',
    this.lastCompletedStepIndex = -1,
    this.failedStepId = '',
    this.failedStepIndex = -1,
    this.restartConfirmed = false,
    this.uncertainStepId = '',
  });
  final String id, status, message, outputPath, completedAt;
  final Map<String, String> values, extracted;

  /// Última etapa concluída (gravada a cada etapa, não só no fim). O índice
  /// começa em 0 e vale quando a etapa não existe mais; -1: nenhuma.
  final String lastCompletedStepId;
  final int lastCompletedStepIndex;

  /// Etapa em que a última execução falhou ou foi interrompida.
  final String failedStepId;
  final int failedStepIndex;

  /// A pessoa confirmou executar de novo desde o início um registro que já
  /// criou cadastro no site (reabrir com allowDuplicate).
  final bool restartConfirmed;

  /// Written BEFORE dispatch, cleared only after confirmed success or proof
  /// that the component action was never sent. Survives app termination.
  final String uncertainStepId;

  bool get hasProgress =>
      lastCompletedStepId.isNotEmpty ||
      lastCompletedStepIndex >= 0 ||
      failedStepId.isNotEmpty ||
      failedStepIndex >= 0;

  String get label =>
      values['nome_completo'] ??
      values['nome'] ??
      values.values.firstOrNull ??
      id;
  bool get pending => status == 'pending';

  /// Situação intermediária de quem preencheu um documento: falta a revisão
  /// (e a assinatura) da pessoa no site. Não é executado de novo.
  bool get awaiting => status == 'awaiting';
  String get statusLabel => switch (status) {
    'running' => 'Em execução',
    'success' => 'Concluído',
    'failed' => 'Falhou',
    'review' => 'Conferir resultado',
    'awaiting' => 'Aguardando revisão/assinatura',
    _ => 'Pendente',
  };
  WebRecord result(
    String status,
    String message, {
    String outputPath = '',
    Map<String, String> extracted = const {},
  }) => copyWith(
    status: status,
    message: message,
    outputPath: outputPath,
    extracted: extracted,
    completedAt: DateTime.now().toIso8601String(),
  );

  WebRecord copyWith({
    Map<String, String>? values,
    String? status,
    String? message,
    String? outputPath,
    String? completedAt,
    Map<String, String>? extracted,
    String? lastCompletedStepId,
    int? lastCompletedStepIndex,
    String? failedStepId,
    int? failedStepIndex,
    bool? restartConfirmed,
    String? uncertainStepId,
  }) => WebRecord(
    id: id,
    values: values ?? this.values,
    status: status ?? this.status,
    message: message ?? this.message,
    outputPath: outputPath ?? this.outputPath,
    completedAt: completedAt ?? this.completedAt,
    extracted: extracted ?? this.extracted,
    lastCompletedStepId: lastCompletedStepId ?? this.lastCompletedStepId,
    lastCompletedStepIndex:
        lastCompletedStepIndex ?? this.lastCompletedStepIndex,
    failedStepId: failedStepId ?? this.failedStepId,
    failedStepIndex: failedStepIndex ?? this.failedStepIndex,
    restartConfirmed: restartConfirmed ?? this.restartConfirmed,
    uncertainStepId: uncertainStepId ?? this.uncertainStepId,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'values': values,
    'status': status,
    'message': message,
    'outputPath': outputPath,
    'completedAt': completedAt,
    'extracted': extracted,
    'lastCompletedStepId': lastCompletedStepId,
    'lastCompletedStepIndex': lastCompletedStepIndex,
    'failedStepId': failedStepId,
    'failedStepIndex': failedStepIndex,
    'restartConfirmed': restartConfirmed,
    'uncertainStepId': uncertainStepId,
  };
  factory WebRecord.fromJson(Map<String, dynamic> json) => WebRecord(
    id: json['id'] as String,
    values: stringValues(json['values'] as Map),
    status: json['status'] == 'running'
        ? 'review'
        : json['status'] as String? ?? 'pending',
    message: json['status'] == 'running'
        ? 'Execução interrompida. Confira o site antes de repetir.'
        : json['message'] as String? ?? '',
    outputPath: json['outputPath'] as String? ?? '',
    completedAt: json['completedAt'] as String? ?? '',
    extracted: stringValues(json['extracted'] as Map? ?? {}),
    lastCompletedStepId: json['lastCompletedStepId'] as String? ?? '',
    lastCompletedStepIndex: json['lastCompletedStepIndex'] as int? ?? -1,
    failedStepId: json['failedStepId'] as String? ?? '',
    failedStepIndex: json['failedStepIndex'] as int? ?? -1,
    restartConfirmed: json['restartConfirmed'] as bool? ?? false,
    uncertainStepId: json['uncertainStepId'] as String? ?? '',
  );
}

/// Etapa [WebStep.createsRecord] pela qual o registro já passou e que uma
/// execução repetiria, criando outro cadastro no site.
class WebDuplicateRisk {
  const WebDuplicateRisk({
    required this.record,
    required this.stepIndex,
    required this.evidence,
  });
  final WebRecord record;
  final int stepIndex;

  /// Por que se sabe que a etapa já rodou (valor lido depois dela ou etapa
  /// concluída).
  final String evidence;
}

Map<String, String> stringValues(Map values) {
  if (values.values.any((value) => value is Map || value is List)) {
    throw const CommandException(
      'dados_invalidos',
      'Cada campo do lote precisa ser um texto, número ou booleano.',
    );
  }
  return {
    for (final entry in values.entries)
      '${entry.key}': entry.value?.toString() ?? '',
  };
}

class WebProcess {
  const WebProcess({
    required this.id,
    required this.name,
    required this.url,
    this.steps = const [],
    this.records = const [],
    this.successText = '',
    this.outputDirectory = '',
    this.captureArtifacts = true,
    this.delayMinMs = 1500,
    this.delayMaxMs = 2800,
    this.documentTemplate = '',
    this.autoApplyFixes = false,
    this.recovery = const WebRecoverySettings(),
  });

  /// Ajustes de componente descobertos na execução são gravados direto na
  /// etapa (com desfazer). Padrão: só sugerir.
  final bool autoApplyFixes;
  final WebRecoverySettings recovery;
  final String id, name, url, successText, outputDirectory;
  final List<WebStep> steps;
  final List<WebRecord> records;
  final bool captureArtifacts;
  final int delayMinMs, delayMaxMs;

  /// Modelo HTML do documento com `{{campos}}` do lote, usado pelas etapas
  /// [WebAction.fillEditor] que não têm valor próprio.
  final String documentTemplate;

  List<String> get fields => {
    for (final row in records) ...row.values.keys,
    for (final step in steps.where((s) => s.action.usesValue))
      ...templateFields(step.value),
    ...templateFields(documentTemplate),
    ...savedFields,
    for (final step in steps)
      if (step.skipIfField.isNotEmpty) step.skipIfField,
    for (final step in steps) ...templateFields(step.postcondition?.text ?? ''),
  }.toList();

  /// Campos gravados pela própria execução (etapas read com saveAs).
  List<String> get savedFields => {
    for (final step in steps)
      if (step.action == WebAction.read && step.saveAs.isNotEmpty) step.saveAs,
  }.toList();

  /// Campos que a execução vai pedir a cada registro.
  List<String> get requiredFields => {
    for (final step in steps.where((s) => s.action.usesValue))
      ...templateFields(
        step.usesDocumentTemplate ? documentTemplate : step.value,
      ),
  }.toList();

  /// Campos de [requiredFields] (ou de [fieldsToCheck]) ausentes ou vazios
  /// em [row]: um valor vazio geraria um cadastro incompleto no site. Os
  /// [savedFields] não contam: a execução os grava antes de usá-los.
  List<String> missingFields(
    WebRecord row, {
    Iterable<String>? fieldsToCheck,
  }) => [
    for (final field in fieldsToCheck ?? requiredFields)
      if (isBlankWebValue(row.values[field]) && !savedFields.contains(field))
        field,
  ];

  bool get fillsDocument => steps.any((s) => s.action.usesEditor);

  int stepIndex(String id) => steps.indexWhere((s) => s.id == id);

  /// Índices das etapas executadas de [start] até [end] (inclusive): as de
  /// [start] em diante e, ao retomar (start > 0), antes delas as marcadas
  /// com [WebStep.runOnResume] (reposicionamento).
  List<int> runPlan({int start = 0, int? end}) => [
    for (var i = 0; i <= (end ?? steps.length - 1); i++)
      if (i >= start || steps[i].runOnResume) i,
  ];

  /// Campos que faltam em [row] para executar [plan]. Não contam os campos
  /// gravados antes, na mesma execução, por uma etapa read com saveAs, nem
  /// os das etapas que serão puladas (skipIfField preenchido).
  List<String> missingFieldsForRun(WebRecord row, List<int> plan) {
    final available = {
      for (final entry in row.values.entries)
        if (!isBlankWebValue(entry.value)) entry.key,
    };
    final missing = <String>{};
    for (final i in plan) {
      final step = steps[i];
      if (step.skippedFor(row.values)) continue;
      if (step.action.usesValue) {
        missing.addAll(
          templateFields(
            step.usesDocumentTemplate ? documentTemplate : step.value,
          ).where((f) => !available.contains(f)),
        );
      }
      if (step.action == WebAction.read && step.saveAs.isNotEmpty) {
        available.add(step.saveAs);
      }
      missing.addAll(
        templateFields(
          step.postcondition?.text ?? '',
        ).where((f) => !available.contains(f)),
      );
    }
    return missing.toList();
  }

  /// Confere os valores das etapas de [plan] para [row] (tecla, pausa,
  /// endereço, modelo do documento). As etapas que usam um campo gravado
  /// durante a execução são conferidas na hora.
  void checkRunValues(WebRecord row, List<int> plan) {
    for (final i in plan) {
      final step = steps[i];
      if (step.skippedFor(row.values)) continue;
      final source = step.usesDocumentTemplate ? documentTemplate : step.value;
      if (step.action.usesValue &&
          templateFields(source).any((f) => isBlankWebValue(row.values[f]))) {
        continue;
      }
      step.resolve(row.values, documentTemplate: documentTemplate);
    }
  }

  /// Última etapa concluída por [row] na sequência atual (-1: nenhuma).
  int completedIndex(WebRecord row) {
    final byId = row.lastCompletedStepId.isEmpty
        ? -1
        : stepIndex(row.lastCompletedStepId);
    if (byId >= 0) return byId;
    return min(row.lastCompletedStepIndex, steps.length - 1);
  }

  /// Etapa em que [row] falhou ou foi interrompida, se conhecida.
  int? failedIndex(WebRecord row) {
    final byId = row.failedStepId.isEmpty ? -1 : stepIndex(row.failedStepId);
    if (byId >= 0) return byId;
    final index = row.failedStepIndex;
    return index >= 0 && index < steps.length ? index : null;
  }

  /// Valor já lido pela etapa read [index] para [row] (campo saveAs ou
  /// [WebRecord.extracted]), com o nome do campo, ou `null`.
  String? readEvidence(WebRecord row, int index) {
    final step = steps[index];
    if (step.action != WebAction.read) return null;
    if (step.saveAs.isNotEmpty && !isBlankWebValue(row.values[step.saveAs])) {
      return '${step.saveAs}: ${row.values[step.saveAs]!.trim()}';
    }
    for (final key in {step.extractKey, step.id, step.name}) {
      final value = row.extracted[key];
      if (key.isNotEmpty && !isBlankWebValue(value)) {
        return '${step.label}: ${value!.trim()}';
      }
    }
    return null;
  }

  /// Onde "Retomar de onde parou" começa para [row]: a etapa que falhou, a
  /// seguinte à última concluída ou, sem progresso gravado (execuções
  /// antigas), a seguinte à última etapa read cujo valor o registro já tem.
  /// `null`: nada a retomar.
  int? resumeIndex(WebRecord row) {
    final failed = failedIndex(row);
    if (failed != null) return failed;
    var last = completedIndex(row);
    if (last < 0) {
      for (var i = steps.length - 1; i >= 0; i--) {
        if (readEvidence(row, i) != null) {
          last = i;
          break;
        }
      }
    }
    return last >= 0 && last + 1 < steps.length ? last + 1 : null;
  }

  String stepTitle(int index) =>
      'etapa ${index + 1}/${steps.length} · ${steps[index].label}';

  /// Situação do registro com a etapa: "Falhou na etapa 14/24 · Incluir
  /// Documento", "Interrompido na etapa 5/24 · ...".
  String statusText(WebRecord row) {
    switch (row.status) {
      case 'failed':
        final index = failedIndex(row);
        if (index != null) return 'Falhou na ${stepTitle(index)}';
      case 'review':
        final index = row.hasProgress ? resumeIndex(row) : null;
        if (index != null) return 'Interrompido na ${stepTitle(index)}';
      case 'running':
        final index = completedIndex(row) + 1;
        if (row.hasProgress && index < steps.length) {
          return 'Em execução · ${stepTitle(index)}';
        }
    }
    return row.statusLabel;
  }

  /// Etapas que criam cadastro no site ([WebStep.createsRecord]), estão em
  /// [plan] e pelas quais [row] já passou: executá-las de novo duplicaria o
  /// cadastro. Etapas puladas por skipIfField não contam.
  List<WebDuplicateRisk> duplicateRisks(WebRecord row, List<int> plan) => [
    for (final index in plan)
      if (steps[index].createsRecord && !steps[index].skippedFor(row.values))
        if (_passedEvidence(row, index) case final evidence?)
          WebDuplicateRisk(record: row, stepIndex: index, evidence: evidence),
  ];

  String? _passedEvidence(WebRecord row, int index) {
    for (var i = index + 1; i < steps.length; i++) {
      if (readEvidence(row, i) case final evidence?) return evidence;
    }
    final completed = completedIndex(row);
    if (completed >= index) return 'concluiu a ${stepTitle(completed)}';
    final failed = failedIndex(row);
    if (failed != null && failed > index) {
      return 'parou depois, na ${stepTitle(failed)}';
    }
    return null;
  }

  /// Etapa sugerida para retomar [row] sem repetir cadastro, ou `null`.
  int? safeResumeIndex(WebRecord row) {
    final index = resumeIndex(row);
    if (index == null) return null;
    return duplicateRisks(row, runPlan(start: index)).isEmpty ? index : null;
  }

  /// Aviso de duplicidade de [risk], com a etapa sugerida para retomar.
  String duplicateMessage(WebDuplicateRisk risk) {
    final resume = safeResumeIndex(risk.record);
    return 'O registro "${risk.record.label}" já passou pela '
        '${stepTitle(risk.stepIndex)}, que cria um cadastro no site '
        '(${risk.evidence}). Executar de novo vai criar outro.'
        '${resume == null ? '' : ' Deseja retomar a partir da ${stepTitle(resume)}?'}';
  }

  WebProcess copyWith({List<WebStep>? steps, List<WebRecord>? records}) =>
      WebProcess(
        id: id,
        name: name,
        url: url,
        steps: steps ?? this.steps,
        records: records ?? this.records,
        successText: successText,
        outputDirectory: outputDirectory,
        captureArtifacts: captureArtifacts,
        delayMinMs: delayMinMs,
        delayMaxMs: delayMaxMs,
        documentTemplate: documentTemplate,
        autoApplyFixes: autoApplyFixes,
        recovery: recovery,
      );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'url': url,
    'successText': successText,
    'outputDirectory': outputDirectory,
    'captureArtifacts': captureArtifacts,
    'delayMinMs': delayMinMs,
    'delayMaxMs': delayMaxMs,
    'documentTemplate': documentTemplate,
    'autoApplyFixes': autoApplyFixes,
    'recovery': recovery.toJson(),
    'steps': steps.map((s) => s.toJson()).toList(),
    'records': records.map((r) => r.toJson()).toList(),
  };
  factory WebProcess.fromJson(Map<String, dynamic> json) => WebProcess(
    id: json['id'] as String? ?? '',
    name: json['name'] as String? ?? '',
    url: json['url'] as String? ?? '',
    successText: json['successText'] as String? ?? '',
    outputDirectory: json['outputDirectory'] as String? ?? '',
    documentTemplate: json['documentTemplate'] as String? ?? '',
    autoApplyFixes: json['autoApplyFixes'] as bool? ?? false,
    recovery: WebRecoverySettings.fromJson(
      Map<String, dynamic>.from(json['recovery'] as Map? ?? {}),
    ),
    captureArtifacts: json['captureArtifacts'] as bool? ?? true,
    delayMinMs: json['delayMinMs'] as int? ?? 1500,
    delayMaxMs: json['delayMaxMs'] as int? ?? 2800,
    steps: (json['steps'] as List? ?? [])
        .map((s) => WebStep.fromJson(Map<String, dynamic>.from(s as Map)))
        .toList(),
    records: (json['records'] as List? ?? [])
        .map((r) => WebRecord.fromJson(Map<String, dynamic>.from(r as Map)))
        .toList(),
  );

  void validate({bool forExecution = false}) {
    if (name.trim().isEmpty) {
      throw const CommandException('nome_vazio', 'Informe o nome do processo.');
    }
    validateWebUrl(url);
    if (delayMinMs < 0 || delayMaxMs < delayMinMs || delayMaxMs > 60000) {
      throw const CommandException(
        'intervalo_invalido',
        'O intervalo entre registros deve ficar entre 0 e 60 segundos.',
      );
    }
    final ids = <String>{};
    for (final step in steps) {
      if (step.postcondition case final post?) {
        if (post.selector.trim().isEmpty ||
            post.framePath.any((v) => '$v'.isEmpty)) {
          throw const CommandException(
            'etapa_invalida',
            'Informe o seletor e os quadros da pós-condição.',
          );
        }
      }
      if (step.id.isEmpty || !ids.add(step.id)) {
        throw const CommandException(
          'etapa_invalida',
          'Cada etapa precisa de um identificador único.',
        );
      }
      if (step.action.needsSelector &&
          step.selector.trim().isEmpty &&
          step.target.isEmpty) {
        throw const CommandException(
          'seletor_vazio',
          'Selecione o componente HTML da etapa.',
        );
      }
      if (step.timeoutSeconds < 1 ||
          step.timeoutSeconds > 120 ||
          step.framePath.any((i) => i is int ? i < 0 : '$i'.isEmpty)) {
        throw const CommandException(
          'etapa_invalida',
          'Confira o tempo limite e o quadro da etapa.',
        );
      }
      if (!webValueTransforms.contains(step.transform) ||
          !webValueTransforms.containsAll(templateFilters(step.value))) {
        throw const CommandException(
          'transformacao_invalida',
          'Transformação de valor não reconhecida.',
        );
      }
      if (!webStepWindows.contains(step.window)) {
        throw const CommandException(
          'janela_invalida',
          'Use window vazio (mesma aba), "nova" ou "original".',
        );
      }
      if (step.action == WebAction.key && templateFields(step.value).isEmpty) {
        _keyOrThrow(step.value);
      }
      if (step.saveAs.isNotEmpty && step.action != WebAction.read) {
        throw const CommandException(
          'etapa_invalida',
          'saveAs (guardar o valor lido no campo) só vale em etapas read (Ler texto).',
        );
      }
      for (final field in [step.saveAs, step.skipIfField]) {
        if (field.contains(RegExp(r'[{}|]'))) {
          throw CommandException(
            'etapa_invalida',
            'Nome de campo inválido: "$field". Use só o nome, como processo_sei.',
          );
        }
      }
    }
    if (!webValueTransforms.containsAll(templateFilters(documentTemplate))) {
      throw const CommandException(
        'transformacao_invalida',
        'O modelo do documento usa um ajuste {{campo|ajuste}} não reconhecido. Use digits, trim, upper ou lower.',
      );
    }
    if (forExecution && steps.isEmpty) {
      throw const CommandException(
        'sem_etapas',
        'Cadastre as etapas antes de executar.',
      );
    }
    if (records.map((r) => r.id).toSet().length != records.length) {
      throw const CommandException(
        'dados_invalidos',
        'Os registros precisam de identificadores únicos.',
      );
    }
  }
}

Uri validateWebUrl(String value) {
  final uri = Uri.tryParse(value.trim());
  if (uri == null ||
      !const ['https', 'http'].contains(uri.scheme) ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty) {
    throw const CommandException(
      'url_invalida',
      'Informe um endereço http ou https sem credenciais na URL.',
    );
  }
  return uri;
}

class PickedWebElement {
  const PickedWebElement({
    required this.selector,
    required this.label,
    required this.tag,
    this.inputType = '',
    this.role = '',
    this.framePath = const [],
    this.options = const [],
    this.target = '',
  });
  final String selector, label, tag, inputType, role;

  /// Nome visível do componente (title, aria-label, alt, texto, rótulo).
  final String target;
  final List<Object> framePath;
  final List<Map<String, String>> options;
  Map<String, Object?> toJson() => {
    'selector': selector,
    'label': label,
    'tag': tag,
    'inputType': inputType,
    'role': role,
    'framePath': framePath,
    'options': options,
    'target': target,
  };
}
