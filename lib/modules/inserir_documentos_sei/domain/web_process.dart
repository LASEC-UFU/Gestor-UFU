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
  fillEditor('Preencher texto formatado');

  const WebAction(this.label);
  final String label;

  /// A etapa age sobre um componente HTML (mesmo que o seletor seja opcional).
  bool get usesSelector => this != navigate && this != pause;

  /// O seletor é obrigatório. Em [fillEditor] ele é opcional: sem seletor, o
  /// editor editável da página é detectado automaticamente. Em [key], sem
  /// seletor a tecla vai para o componente que estiver em foco.
  bool get needsSelector => usesSelector && this != fillEditor && this != key;
  bool get usesValue => !const [wait, read, check, uncheck].contains(this);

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
  });

  final String id, name, selector, value, transform;
  final WebAction action;
  final List<int> framePath;
  final int timeoutSeconds;

  /// Uma de [webStepWindows].
  final String window;

  /// Somente em [WebAction.fillEditor]: clicar em Salvar do editor e aguardar
  /// a confirmação. Por padrão o usuário revisa e salva.
  final bool save;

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
  };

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
      framePath: (json['framePath'] as List? ?? []).cast<int>(),
      timeoutSeconds: json['timeoutSeconds'] as int? ?? 30,
      window: json['window'] as String? ?? '',
      save: json['save'] as bool? ?? false,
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
  });
  final String id, status, message, outputPath, completedAt;
  final Map<String, String> values, extracted;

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
  }) => WebRecord(
    id: id,
    values: values,
    status: status,
    message: message,
    outputPath: outputPath,
    extracted: extracted,
    completedAt: DateTime.now().toIso8601String(),
  );
  Map<String, dynamic> toJson() => {
    'id': id,
    'values': values,
    'status': status,
    'message': message,
    'outputPath': outputPath,
    'completedAt': completedAt,
    'extracted': extracted,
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
  );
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
  });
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
  }.toList();

  /// Campos que a execução vai pedir a cada registro.
  List<String> get requiredFields => {
    for (final step in steps.where((s) => s.action.usesValue))
      ...templateFields(
        step.usesDocumentTemplate ? documentTemplate : step.value,
      ),
  }.toList();

  /// Campos de [requiredFields] (ou de [fieldsToCheck]) ausentes ou vazios
  /// em [row]: um valor vazio geraria um cadastro incompleto no site.
  List<String> missingFields(
    WebRecord row, {
    Iterable<String>? fieldsToCheck,
  }) => [
    for (final field in fieldsToCheck ?? requiredFields)
      if (isBlankWebValue(row.values[field])) field,
  ];

  bool get fillsDocument => steps.any((s) => s.action == WebAction.fillEditor);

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
      if (step.id.isEmpty || !ids.add(step.id)) {
        throw const CommandException(
          'etapa_invalida',
          'Cada etapa precisa de um identificador único.',
        );
      }
      if (step.action.needsSelector && step.selector.trim().isEmpty) {
        throw const CommandException(
          'seletor_vazio',
          'Selecione o componente HTML da etapa.',
        );
      }
      if (step.timeoutSeconds < 1 ||
          step.timeoutSeconds > 120 ||
          step.framePath.any((i) => i < 0)) {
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
  });
  final String selector, label, tag, inputType, role;
  final List<int> framePath;
  final List<Map<String, String>> options;
  Map<String, Object?> toJson() => {
    'selector': selector,
    'label': label,
    'tag': tag,
    'inputType': inputType,
    'role': role,
    'framePath': framePath,
    'options': options,
  };
}
