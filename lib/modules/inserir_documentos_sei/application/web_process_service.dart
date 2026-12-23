import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';
import 'package:gestor_ufu/platform/contracts/ai_text.dart';
import 'package:gestor_ufu/modules/inserir_documentos_sei/domain/web_recovery.dart';
import 'package:gestor_ufu/modules/inserir_documentos_sei/application/web_recovery_service.dart';

import 'package:gestor_ufu/modules/inserir_documentos_sei/application/web_browser_driver.dart';
import 'package:gestor_ufu/modules/inserir_documentos_sei/domain/web_process.dart';
import 'package:gestor_ufu/platform/command/module_command.dart';
import 'package:gestor_ufu/platform/services/gestor_paths.dart';
import 'package:gestor_ufu/platform/services/key_value_store.dart';

class WebProcessService extends ChangeNotifier {
  WebProcessService(
    this.store, {
    WebBrowserDriver? driver,
    Future<void> Function(Duration)? delay,
    this.stepGrace = const Duration(seconds: 60),
    this.captureLimit = const Duration(seconds: 90),
    this.ai,
  }) : driver = driver ?? PuppeteerWebBrowserDriver(),
       _delay = delay ?? Future<void>.delayed;

  /// Folga do vigia de cada operação no navegador além do tempo limite da
  /// etapa: sem resposta nesse prazo, a etapa falha (`navegador_sem_resposta`)
  /// em vez de deixar o registro "Em execução" para sempre.
  final Duration stepGrace;

  /// Tempo máximo de uma captura (HTML, imagem): passado, a captura fica
  /// anotada como indisponível e a execução segue.
  final Duration captureLimit;
  final AiTextService? ai;
  late final recovery = WebRecoveryService(store, driver, ai: ai);

  /// Tempo que a operação em andamento ainda tem para terminar depois de
  /// [stop] antes de ser abandonada.
  static const stopGrace = Duration(milliseconds: 300);

  static const key = 'inserir_documentos_sei.projects.v1';
  final KeyValueStore store;
  final WebBrowserDriver driver;
  final Future<void> Function(Duration) _delay;
  final _uuid = const Uuid();
  List<WebProcess> _projects = [];
  List<WebProcess> get projects => List.unmodifiable(_projects);
  bool busy = false;
  bool _cancelled = false;
  String stage = '';
  String? activeProjectId;
  double progress = 0;
  final List<String> log = [];

  /// Completado por [stop]: interrompe na hora a espera da operação atual no
  /// navegador ([_watch]).
  Completer<void>? _abort;

  /// Execução em andamento ou a última: processo, início e fim, contagens,
  /// pasta e erro. Permite acompanhar uma execução iniciada pelo agente sem
  /// esperar o fim ([status]).
  Map<String, Object?>? lastRun;

  WebProcess project(String id) =>
      _projects.where((p) => p.id == id).firstOrNull ??
      (throw const CommandException(
        'processo_nao_encontrado',
        'Processo não encontrado.',
      ));

  Future<void> load() async {
    if (busy) return;
    final raw = await store.readJson(key);
    _projects = (raw as List? ?? [])
        .map((p) => WebProcess.fromJson(Map<String, dynamic>.from(p as Map)))
        .toList();
    notifyListeners();
  }

  void _idle() {
    if (busy) {
      throw const CommandException(
        'em_execucao',
        'Aguarde a operação atual ou peça para parar.',
      );
    }
  }

  Future<void> _persist() async {
    await store.writeJson(key, _projects.map((p) => p.toJson()).toList());
    notifyListeners();
  }

  Future<WebProcess> saveProcess(Map<String, dynamic> json) async {
    _idle();
    final id = json['id'] as String? ?? _uuid.v4();
    final old = _projects.where((p) => p.id == id).firstOrNull;
    final data = <String, dynamic>{
      if (old != null) ...old.toJson(),
      ...json,
      'id': id,
    };
    final steps = (data['steps'] as List? ?? [])
        .map(
          (s) => <String, dynamic>{
            ...Map<String, dynamic>.from(s as Map),
            if (s['id'] == null || s['id'] == '') 'id': _uuid.v4(),
          },
        )
        .toList();
    var item = WebProcess.fromJson({...data, 'steps': steps});
    item.validate();
    item = _fillSavedFields(old, item);
    if (old == null) {
      _projects.add(item);
    } else {
      _projects[_projects.indexOf(old)] = item;
    }
    await _persist();
    return item;
  }

  /// Ao definir saveAs numa etapa read, os registros que já leram esse valor
  /// (em [WebRecord.extracted], de execuções anteriores) recebem o campo.
  /// Campos já preenchidos não mudam.
  WebProcess _fillSavedFields(WebProcess? old, WebProcess item) {
    final changed = [
      for (var i = 0; i < item.steps.length; i++)
        if (item.steps[i].action == WebAction.read &&
            item.steps[i].saveAs.isNotEmpty &&
            old?.steps
                    .where((s) => s.id == item.steps[i].id)
                    .firstOrNull
                    ?.saveAs !=
                item.steps[i].saveAs)
          i,
    ];
    if (changed.isEmpty) return item;
    return item.copyWith(
      records: [
        for (final row in item.records)
          row.copyWith(
            values: {
              ...row.values,
              for (final i in changed)
                if (isBlankWebValue(row.values[item.steps[i].saveAs]))
                  if (_extractedValue(row, item.steps[i]) case final value?)
                    item.steps[i].saveAs: applyWebTransform(
                      value,
                      item.steps[i].transform,
                    ).trim(),
            },
          ),
      ],
    );
  }

  static String? _extractedValue(WebRecord row, WebStep step) {
    for (final key in {step.extractKey, step.id, step.name}) {
      final value = row.extracted[key];
      if (key.isNotEmpty && !isBlankWebValue(value)) return value;
    }
    return null;
  }

  Future<WebProcess> addPalmeloTemplate() async {
    final json =
        jsonDecode(
              await rootBundle.loadString('assets/web_automation/palmelo.json'),
            )
            as Map<String, dynamic>;
    return saveProcess(json);
  }

  Future<WebProcess> duplicateProcess(
    String id, {
    String? name,
    bool includeData = false,
  }) async {
    _idle();
    final original = project(id);
    final json = original.toJson()..remove('id');
    json['name'] = name?.trim().isNotEmpty == true
        ? name!.trim()
        : '${original.name} - cópia';
    // Os campos gravados pela execução (saveAs) são resultados, não dados:
    // a cópia não os herda.
    json['records'] = includeData
        ? original.records
              .map(
                (row) => WebRecord(
                  id: _uuid.v4(),
                  values: {
                    for (final entry in row.values.entries)
                      if (!original.savedFields.contains(entry.key))
                        entry.key: entry.value,
                  },
                ).toJson(),
              )
              .toList()
        : [];
    return saveProcess(json);
  }

  Future<void> removeProcess(String id) async {
    _idle();
    project(id);
    _projects.removeWhere((p) => p.id == id);
    await _persist();
  }

  Future<void> saveSteps(String id, List<WebStep> steps) =>
      saveProcess({'id': id, 'steps': steps.map((s) => s.toJson()).toList()});

  /// Grava o modelo HTML do documento do processo (`{{campo}}` do lote).
  Future<WebProcess> saveDocumentTemplate(String id, String html) {
    project(id);
    return saveProcess({'id': id, 'documentTemplate': html});
  }

  /// Registros do lote aos quais faltam campos de [fields] (padrão: os que a
  /// execução vai pedir).
  List<({WebRecord record, List<String> fields})> missingFields(
    String id, {
    Iterable<String>? fields,
  }) {
    final item = project(id);
    return [
      for (final row in item.records)
        if (item.missingFields(row, fieldsToCheck: fields) case final missing
            when missing.isNotEmpty)
          (record: row, fields: missing),
    ];
  }

  /// HTML do modelo do documento preenchido com o registro [recordId] (ou o
  /// modelo cru, sem registro), como a ação Preencher texto formatado o
  /// enviaria ao editor. Campos ausentes ficam como `{{campo}}`.
  String documentPreview(String id, {String? recordId}) {
    final item = project(id);
    if (recordId == null) return item.documentTemplate;
    final row =
        item.records.where((r) => r.id == recordId).firstOrNull ??
        (throw const CommandException(
          'registro_nao_encontrado',
          'Registro não encontrado.',
        ));
    return fillWebTemplate(
      item.documentTemplate,
      row.values,
      html: true,
      onMissing: (field) => '{{$field}}',
    );
  }

  /// Registro revisado (e assinado) pela pessoa: sai de "Aguardando
  /// revisão/assinatura" e passa a concluído.
  Future<void> completeRecord(String id, String recordId) async {
    _idle();
    final item = project(id);
    final row = item.records.where((r) => r.id == recordId).firstOrNull;
    if (row == null) {
      throw const CommandException(
        'registro_nao_encontrado',
        'Registro não encontrado.',
      );
    }
    await _rowResult(
      id,
      row.result(
        'success',
        'Concluído após revisão no site.',
        outputPath: row.outputPath,
        extracted: row.extracted,
      ),
    );
  }

  Future<void> saveRecord(
    String processId,
    Map<String, String> values, {
    String? recordId,
  }) async {
    _idle();
    final item = project(processId);
    final records = [...item.records];
    final index = records.indexWhere((r) => r.id == recordId);
    if (index < 0) {
      records.add(WebRecord(id: recordId ?? _uuid.v4(), values: values));
    } else {
      // Editar volta a pendente, mas mantém o progresso e os valores lidos:
      // a proteção contra duplicidade continua sabendo o que já foi criado.
      records[index] = records[index].copyWith(
        values: values,
        status: 'pending',
        message: '',
        outputPath: '',
        completedAt: '',
        restartConfirmed: false,
      );
    }
    _replace(item.copyWith(records: records));
    await _persist();
  }

  void _replace(WebProcess item) =>
      _projects[_projects.indexWhere((p) => p.id == item.id)] = item;

  Future<int> importData(String id, String path) async {
    _idle();
    final item = project(id);
    final raw = jsonDecode(utf8.decode(await GestorPaths.readInput(path)));
    if (raw is! List || raw.any((r) => r is! Map)) {
      throw const CommandException(
        'dados_invalidos',
        'O arquivo precisa ser uma lista JSON de objetos, como dados.json.',
      );
    }
    final records = [
      for (final row in raw)
        WebRecord(id: _uuid.v4(), values: stringValues(row as Map)),
    ];
    _replace(item.copyWith(records: [...item.records, ...records]));
    await _persist();
    return records.length;
  }

  Future<void> removeRecord(String id, String recordId) async {
    _idle();
    final item = project(id);
    _replace(
      item.copyWith(
        records: item.records.where((r) => r.id != recordId).toList(),
      ),
    );
    await _persist();
  }

  WebRecord _record(WebProcess item, String recordId) =>
      item.records.where((r) => r.id == recordId).firstOrNull ??
      (throw const CommandException(
        'registro_nao_encontrado',
        'Registro não encontrado.',
      ));

  /// Etapas de criação que reexecutar [recordId] desde o início repetiria.
  List<WebDuplicateRisk> restartRisks(String id, String recordId) {
    final item = project(id);
    return item.duplicateRisks(_record(item, recordId), item.runPlan());
  }

  /// Reabre o registro para executar de novo desde a etapa 1. Se ele já
  /// passou por uma etapa que cria cadastro no site, exige [allowDuplicate]
  /// (senão `duplicidade`, com a etapa sugerida para retomar).
  Future<void> resetRecord(
    String id,
    String recordId, {
    bool allowDuplicate = false,
  }) async {
    _idle();
    final item = project(id);
    final row = _record(item, recordId);
    final risks = item.duplicateRisks(row, item.runPlan());
    if (risks.isNotEmpty && !allowDuplicate) {
      throw CommandException(
        'duplicidade',
        '${item.duplicateMessage(risks.first)} O registro não foi reaberto.',
      );
    }
    final records = [
      for (final r in item.records)
        if (r.id == recordId)
          WebRecord(
            id: r.id,
            values: r.values,
            restartConfirmed: risks.isNotEmpty,
          )
        else
          r,
    ];
    _replace(item.copyWith(records: records));
    await _persist();
  }

  Future<String> exportProcess(String id, String? path) async {
    final item = project(id);
    final output = await GestorPaths.outputPath(
      path,
      'processo-web.json',
      sub: 'AcoesWeb',
    );
    final json = item.toJson()..['records'] = [];
    await File(output).writeAsString(
      const JsonEncoder.withIndent(
        '  ',
      ).convert({'format': 'gestor-web-process-v1', 'process': json}),
    );
    return output;
  }

  Future<WebProcess> importProcess(String path) async {
    _idle();
    final raw = jsonDecode(utf8.decode(await GestorPaths.readInput(path)));
    if (raw is! Map ||
        raw['format'] != 'gestor-web-process-v1' ||
        raw['process'] is! Map) {
      throw const CommandException(
        'processo_invalido',
        'Selecione um processo exportado pelo Criar Ações na Web.',
      );
    }
    final json = Map<String, dynamic>.from(raw['process'] as Map)..remove('id');
    json['records'] = [];
    return saveProcess(json);
  }

  Future<String> exportData(String id, String? path) async {
    final output = await GestorPaths.outputPath(
      path,
      'dados.json',
      sub: 'AcoesWeb',
    );
    await File(output).writeAsString(
      const JsonEncoder.withIndent(
        '  ',
      ).convert(project(id).records.map((r) => r.values).toList()),
    );
    return output;
  }

  Future<void> openSite(String id) async {
    _idle();
    await driver.open(project(id));
    await driver.navigate(project(id).url);
    notifyListeners();
  }

  /// Diagnóstico no navegador do processo, sem clicar: o que casa com
  /// [selector]/[target] em cada quadro (e, sem nada, os parecidos).
  Future<Map<String, Object?>> locate(
    String id, {
    String selector = '',
    String target = '',
    List<Object> framePath = const [],
    WebAction action = WebAction.click,
  }) async {
    _idle();
    if (selector.trim().isEmpty && target.trim().isEmpty) {
      throw const CommandException(
        'entrada_invalida',
        'Informe selector, target ou os dois.',
      );
    }
    await driver.open(project(id));
    return driver.locate(
      selector: selector,
      target: target,
      framePath: framePath,
      action: action,
    );
  }

  /// Salva o HTML da página e de cada quadro e a captura de tela atuais do
  /// navegador do processo.
  Future<({String directory, List<String> files})> capturePage(
    String id, {
    String? path,
  }) async {
    _idle();
    final item = project(id);
    await driver.open(item);
    final directory = path?.trim().isNotEmpty == true
        ? path!.trim()
        : p.join(
            item.outputDirectory.isEmpty
                ? await GestorPaths.outputDir('AcoesWeb')
                : item.outputDirectory,
            'captura_${DateTime.now().millisecondsSinceEpoch}',
          );
    return (directory: directory, files: await driver.capturePage(directory));
  }

  Future<PickedWebElement> pickElement(String id) async {
    _idle();
    recovery.beginRun();
    busy = true;
    _cancelled = false;
    activeProjectId = id;
    stage = 'Clique no componente no navegador. Esc cancela.';
    notifyListeners();
    try {
      await driver.open(project(id));
      return await driver.pick(() => _cancelled);
    } finally {
      busy = false;
      stage = '';
      activeProjectId = null;
      notifyListeners();
    }
  }

  /// Interrompe a execução: a espera da etapa atual termina na hora (a ação
  /// já enviada ao site pode ter acontecido; o registro fica em "Conferir
  /// resultado"). Etapas que criam cadastro ([WebStep.createsRecord]) não são
  /// abandonadas no meio: a execução para logo depois delas, com o progresso
  /// gravado.
  void stop() {
    _cancelled = true;
    final abort = _abort;
    if (abort != null && !abort.isCompleted) abort.complete();
    if (busy) {
      stage = 'Parando…';
      notifyListeners();
    }
  }

  /// Aguarda [operation] no navegador sem deixar a execução presa: [stop]
  /// (ou o cancelamento remoto) encerra a espera na hora quando
  /// [interruptible], e sem resposta em [limit] a operação falha com
  /// `navegador_sem_resposta`. A operação abandonada não é aguardada.
  Future<T> _watch<T>(
    Future<T> operation, {
    required Duration limit,
    required String what,
    CommandExecutionContext? context,
    bool interruptible = true,
  }) async {
    final done = Completer<T>();
    void fail(Object error) {
      if (done.isCompleted) return;
      // A operação abandonada não age mais no site se o componente aparecer
      // depois (por exemplo, durante a retomada).
      driver.abandon();
      done.completeError(error);
    }

    final timer = Timer(
      limit,
      () => fail(
        CommandException(
          'navegador_sem_resposta',
          'O navegador não respondeu em ${limit.inSeconds} s ($what). Confira se a janela do navegador do processo está aberta e se o site não mostra um aviso esperando resposta; depois retome a partir desta etapa.',
        ),
      ),
    );
    Timer? poll;
    if (interruptible) {
      // Uma operação que termina junto com o pedido de parada vale: o
      // progresso registra a etapa concluída.
      void cancel() => Timer(
        stopGrace,
        () => fail(
          const CommandException(
            'cancelado',
            'Execução interrompida pelo usuário.',
          ),
        ),
      );
      if (_cancelled) cancel();
      _abort?.future.then((_) => cancel());
      if (context != null) {
        poll = Timer.periodic(const Duration(milliseconds: 300), (timer) {
          if (!context.cancellationRequested) return;
          timer.cancel();
          cancel();
        });
      }
    }
    operation.then(
      (value) {
        if (!done.isCompleted) done.complete(value);
      },
      onError: (Object error, StackTrace stack) {
        if (!done.isCompleted) done.completeError(error, stack);
      },
    );
    try {
      return await done.future;
    } finally {
      timer.cancel();
      poll?.cancel();
    }
  }

  /// Evidência (HTML, imagem, endereço) que nunca trava nem derruba o
  /// registro: sem resposta, só fica anotada no log.
  Future<void> _capture(
    String output,
    String name,
    CommandExecutionContext? context, {
    bool currentOnly = false,
    bool interruptible = true,
  }) async {
    try {
      await _watch(
        driver.capture(output, name, currentOnly: currentOnly),
        limit: captureLimit,
        what: 'capturar a página ($name)',
        context: context,
        interruptible: interruptible,
      );
    } on CommandException catch (error) {
      if (error.code == 'cancelado') rethrow;
      _stage('Captura "$name" indisponível: ${error.message}', context);
    } finally {
      for (final note in driver.takeNotes()) {
        _stage(note, context);
      }
    }
  }

  /// Espera (até [max]) a execução ou a seleção de componente terminar.
  /// `true`: nada em andamento.
  Future<bool> waitIdle(Duration max) async {
    if (!busy) return true;
    final done = Completer<void>();
    void listener() {
      if (!busy && !done.isCompleted) done.complete();
    }

    addListener(listener);
    try {
      await done.future.timeout(max);
      return true;
    } on TimeoutException {
      return !busy;
    } finally {
      removeListener(listener);
    }
  }

  /// Situação para acompanhar uma execução: em andamento, etapa atual,
  /// progresso, últimas linhas do log e a execução atual ou a última.
  Map<String, Object?> status({int logLines = 20}) => {
    'busy': busy,
    'processId': activeProjectId ?? lastRun?['processId'],
    'stage': stage,
    'progress': progress,
    'log': log.length > logLines
        ? log.sublist(log.length - logLines)
        : [...log],
    'lastRun': lastRun,
  };

  void _check(CommandExecutionContext? context) {
    if (_cancelled || (context?.cancellationRequested ?? false)) {
      throw const CommandException(
        'cancelado',
        'Execução interrompida pelo usuário.',
      );
    }
  }

  void _stage(String text, CommandExecutionContext? context) {
    stage = text;
    log.add(text);
    if (log.length > 500) log.removeAt(0);
    context?.reportProgress(text, fraction: progress);
    notifyListeners();
  }

  /// Grava o ajuste descoberto pelo localizador: como sugestão na etapa ou,
  /// com [WebProcess.autoApplyFixes], já aplicado (com os valores anteriores
  /// para desfazer). Devolve a etapa a usar dali em diante.
  Future<WebStep> _recordFix(String id, WebStep step, WebStepFix fix) async {
    final item = project(id);
    final current = item.steps.where((s) => s.id == step.id).firstOrNull;
    if (current == null) return step;
    final previous = current.fix;
    if (!item.autoApplyFixes &&
        previous != null &&
        previous.sameLocation(fix)) {
      return step;
    }
    final WebStep updated;
    if (item.autoApplyFixes) {
      // Desfazer volta ao que a pessoa configurou, mesmo após vários ajustes.
      final original = previous != null && previous.applied
          ? WebStep.fromJson({
              ...current.toJson(),
              'selector': previous.previousSelector,
              'framePath': previous.previousFramePath,
            })
          : current;
      updated = current.copyWith(
        selector: fix.selector,
        framePath: fix.framePath,
        fix: fix.appliedFrom(original),
      );
    } else {
      updated = current.copyWith(fix: fix);
    }
    _replace(
      item.copyWith(
        steps: [for (final s in item.steps) s.id == step.id ? updated : s],
      ),
    );
    await _persist();
    return item.autoApplyFixes ? updated : step;
  }

  /// Aceita ou descarta o ajuste da etapa. Sugestão: aceitar grava o novo
  /// seletor/quadro. Já aplicado: descartar desfaz (volta ao anterior).
  Future<WebStep> resolveFix(
    String id,
    String stepId, {
    required bool accept,
  }) async {
    _idle();
    final item = project(id);
    final step = item.steps.where((s) => s.id == stepId).firstOrNull;
    final fix = step?.fix;
    if (step == null || fix == null) {
      throw const CommandException(
        'ajuste_ausente',
        'Esta etapa não tem ajuste pendente.',
      );
    }
    final updated = switch ((fix.applied, accept)) {
      (false, true) => step.copyWith(
        selector: fix.selector,
        framePath: fix.framePath,
        clearFix: true,
      ),
      (true, false) => step.copyWith(
        selector: fix.previousSelector,
        framePath: fix.previousFramePath,
        clearFix: true,
      ),
      _ => step.copyWith(clearFix: true),
    };
    await saveSteps(id, [
      for (final s in item.steps) s.id == stepId ? updated : s,
    ]);
    return updated;
  }

  Future<void> _rowResult(String id, WebRecord record) async {
    final item = project(id);
    _replace(
      item.copyWith(
        records: [
          for (final row in item.records) row.id == record.id ? record : row,
        ],
      ),
    );
    await _persist();
  }

  static bool _externalEffect(WebStep s) =>
      s.createsRecord ||
      const {
        WebAction.click,
        WebAction.key,
        WebAction.upload,
        WebAction.saveEditor,
        WebAction.navigate,
        WebAction.fillEditor,
      }.contains(s.action);

  Future<bool> _postcondition(
    WebStep step,
    Map<String, String> values,
    CommandExecutionContext? context,
  ) async {
    final post = step.postcondition;
    if (post == null || post.selector.trim().isEmpty) return false;
    try {
      return await _watch(
        driver.verifyPostcondition(post, fillWebTemplate(post.text, values)),
        limit: Duration(seconds: post.timeoutSeconds + 2),
        what: 'validar pós-condição',
        context: context,
      );
    } on CommandException catch (e) {
      if (e.code == 'cancelado') rethrow;
      return false;
    }
  }

  /// One dispatcher for conventional execution and recovery: fixes become
  /// durable only after the action AND its observational postcondition pass.
  Future<({String? read, WebStep step})> _performRecovering(
    WebProcess item,
    WebStep original,
    Map<String, String> values,
    CommandExecutionContext? context,
  ) async {
    var effective = original;
    Future<String?> perform(WebStep s) async {
      effective = s;
      _check(context);
      final read = await _watch(
        driver.perform(
          s,
          s.resolve(values, documentTemplate: item.documentTemplate),
        ),
        limit: Duration(seconds: s.timeoutSeconds * 2) + stepGrace,
        what: 'etapa ${s.label}',
        context: context,
        interruptible: !s.createsRecord,
      );
      final fix = driver.takeFix();
      if (s.postcondition != null &&
          !await _postcondition(s, values, context)) {
        throw const CommandException(
          'poscondicao_nao_confirmada',
          'A ação foi enviada, mas sua pós-condição não foi confirmada. Confira o resultado antes de repetir.',
        );
      }
      if (fix != null) {
        effective = await _recordFix(item.id, s, fix);
        _stage(
          'Componente localizado por alternativa validada (${fix.reason}).',
          context,
        );
      }
      return read;
    }

    Object failure;
    try {
      final read = await perform(original);
      return (read: read, step: effective);
    } catch (e) {
      failure = e;
    }
    final initialFailure = failure;
    final settings = item.recovery;
    if (!webReadOnly(original) && original.postcondition == null) {
      throw failure;
    }
    if (!settings.enabled ||
        settings.attempts == 0 ||
        webSensitiveIntent(original)) {
      throw failure;
    }
    var code = failure is CommandException ? failure.code : 'erro_navegador';
    // Never replay an uncertain mutation. Its explicit postcondition may
    // establish success even when the browser did not return a response.
    if (!webFailureBeforeAction(code) && !webReadOnly(original)) {
      if (await _postcondition(original, values, context)) {
        await recovery.event(
          item.id,
          original.id,
          'confirmed_after_uncertainty',
          code: code,
        );
        _stage('Resultado já confirmado no site; ação não repetida.', context);
        return (read: null, step: original);
      }
      throw failure;
    }
    final deadline = DateTime.now().add(Duration(seconds: settings.seconds));
    for (var attempt = 0; attempt < settings.attempts; attempt++) {
      _check(context);
      if (DateTime.now().isAfter(deadline)) break;
      WebStep? proposed;
      // Cheap bounded retry first, without another action if the first was
      // sent. The locator itself already polls frames and loading overlays.
      if (attempt == 0) {
        _stage(
          'Recuperação automática: aguardando componente/carregamento.',
          context,
        );
        await recovery.event(
          item.id,
          original.id,
          'deterministic_retry',
          code: code,
        );
        await _delay(const Duration(milliseconds: 500));
        proposed = original;
      } else {
        try {
          proposed = await _watch(
            recovery.propose(
              cancelled: _abort?.future,
              process: item,
              step: original,
              code: code,
              values: values,
              stage: (text) => _stage(text, context),
              check: () => _check(context),
            ),
            limit: deadline.difference(DateTime.now()),
            what: 'diagnóstico de recuperação',
            context: context,
          );
        } on CommandException catch (e) {
          if (e.code == 'cancelado') rethrow;
          await recovery.event(
            item.id,
            original.id,
            'diagnosis_unavailable',
            code: e.code,
          );
          break;
        } catch (_) {
          break;
        }
      }
      if (proposed == null) break;
      try {
        final remaining = deadline.difference(DateTime.now());
        if (remaining <= Duration.zero) break;
        final read = await _watch(
          perform(proposed),
          limit: remaining,
          what: 'recuperação da etapa',
          context: context,
          interruptible: !proposed.createsRecord,
        );
        _check(context);
        if (!identical(proposed, original)) {
          try {
            // No model changes to action, values or external destinations.
            final current = project(item.id);
            await recovery.validated(item, original, proposed, values);
            if (settings.updateProcess) {
              _replace(
                current.copyWith(
                  steps: [
                    for (final s in current.steps)
                      s.id == original.id ? proposed : s,
                  ],
                ),
              );
              await _persist();
            }
            _stage(
              'Correção validada. Aprendizado registrado. Processo retomado.',
              context,
            );
          } catch (_) {
            _stage(
              'Ação validada; histórico indisponível. A ação não será repetida.',
              context,
            );
          }
        } else {
          try {
            await recovery.event(item.id, original.id, 'transient_recovered');
          } catch (_) {}
          _stage('Falha transitória recuperada. Processo retomado.', context);
        }
        return (read: read, step: effective);
      } catch (e) {
        failure = e;
        code = e is CommandException ? e.code : 'erro_navegador';
        await recovery.rejected(original);
        await recovery.event(
          item.id,
          original.id,
          'recovery_failed',
          code: code,
        );
        if (!webFailureBeforeAction(code) && !webReadOnly(original)) break;
      }
    }
    _stage(
      'Aguardando intervenção humana: progresso preservado; recuperação segura indisponível.',
      context,
    );
    if (initialFailure is CommandException && failure is CommandException) {
      final marker = initialFailure.message.indexOf(' O site mostrou:');
      if (marker >= 0 && !failure.message.contains('O site mostrou:')) {
        failure = CommandException(
          failure.code,
          '${failure.message}${initialFailure.message.substring(marker)}',
        );
      }
    }
    throw failure;
  }

  Future<WebStep> rollbackRecovery(String id, String eventId) async {
    _idle();
    final item = project(id);
    final entry = (await recovery.history(
      id,
    )).where((e) => e['id'] == eventId).firstOrNull;
    if (entry == null ||
        entry['state'] != 'validated' ||
        entry['before'] is! Map) {
      throw const CommandException(
        'ajuste_ausente',
        'Versão de recuperação não encontrada.',
      );
    }
    final step = item.steps.where((s) => s.id == entry['stepId']).firstOrNull;
    if (step == null ||
        jsonEncode(WebRecoveryService.location(step)) !=
            jsonEncode(entry['after'])) {
      throw const CommandException(
        'versao_divergente',
        'A etapa mudou depois desta correção. Reverta primeiro a versão mais recente.',
      );
    }
    final restored = WebStep.fromJson({
      ...step.toJson(),
      ...Map<String, dynamic>.from(entry['before'] as Map),
    });
    // Revoke the matching general learning before restoring the process.
    for (final key in await store.keys(
      '${WebRecoveryService.prefix}knowledge.',
    )) {
      final k = await store.readJson(key);
      if (k is Map &&
          k['selector'] == step.selector &&
          k['target'] == step.target) {
        await store.writeJson(key, {...k, 'disabled': true});
      }
    }
    await saveSteps(id, [
      for (final s in item.steps) s.id == step.id ? restored : s,
    ]);
    await recovery.event(
      id,
      step.id,
      'rolled_back',
      before: WebRecoveryService.location(step),
      after: WebRecoveryService.location(restored),
    );
    return restored;
  }

  int _stepIndexOrThrow(WebProcess item, String stepId) {
    final index = item.stepIndex(stepId);
    if (index < 0) {
      throw CommandException(
        'etapa_nao_encontrada',
        'Etapa "$stepId" não encontrada no processo.',
      );
    }
    return index;
  }

  /// Registros que uma execução escolhe: sem [recordIds], os pendentes; com
  /// eles, os pendentes da lista ou, ao começar numa etapa ([partial]),
  /// todos os da lista (retomar é uma escolha explícita). Com [restart]
  /// (executar de novo desde a etapa 1), todos os da lista ou, sem lista,
  /// todos os registros, qualquer que seja a situação.
  List<WebRecord> runRecords(
    String id, {
    List<String>? recordIds,
    bool partial = false,
    bool restart = false,
  }) => [
    for (final row in project(id).records)
      if (recordIds == null
          ? restart || row.pending
          : recordIds.contains(row.id) && (partial || restart || row.pending))
        row,
  ];

  /// Executa as etapas para os registros escolhidos ([runRecords]).
  ///
  /// [startStepId]: começa nesta etapa (as anteriores não rodam, exceto as
  /// de reposicionamento, [WebStep.runOnResume]). [resume]: cada registro
  /// começa no seu [WebProcess.resumeIndex]. [endStepId]: para depois desta
  /// etapa. Repetir uma etapa que cria cadastro pela qual o registro já
  /// passou exige [allowDuplicate] (senão `duplicidade`, nada é executado).
  /// [restart]: executa de novo desde a etapa 1 os registros de [recordIds]
  /// (ou todos, sem lista), inclusive concluídos, com falha ou aguardando.
  Future<Map<String, Object?>> run(
    String id, {
    List<String>? recordIds,
    String? startStepId,
    String? endStepId,
    bool resume = false,
    bool restart = false,
    bool allowDuplicate = false,
    CommandExecutionContext? context,
  }) async {
    _idle();
    final item = project(id);
    item.validate(forExecution: true);
    var start = startStepId == null
        ? null
        : _stepIndexOrThrow(item, startStepId);
    if (restart) {
      if (resume || (start ?? 0) != 0) {
        throw const CommandException(
          'etapa_invalida',
          'Executar desde o início começa sempre na etapa 1; não combine com retomar ou com outra etapa inicial.',
        );
      }
      start = 0;
    }
    final end = endStepId == null
        ? item.steps.length - 1
        : _stepIndexOrThrow(item, endStepId);
    final partial = start != null || resume;
    var rows = runRecords(
      id,
      recordIds: recordIds,
      partial: partial,
      restart: restart,
    );
    if (item.records.isEmpty && recordIds == null && !resume) {
      rows = [WebRecord(id: _uuid.v4(), values: const {})];
    }
    if (rows.isEmpty) {
      throw CommandException(
        'sem_pendentes',
        partial || restart
            ? 'Nenhum dos registros escolhidos foi encontrado.'
            : 'Não há registros pendentes. Para executar de novo desde a etapa 1, use "Executar todos do início" (restart), reabra o registro ou retome a partir de uma etapa.',
      );
    }
    // Validação completa antes de abrir o navegador ou alterar a página.
    final starts = <String, int>{};
    for (final row in rows) {
      final first = start ?? (resume ? item.resumeIndex(row) : 0);
      if (first == null) {
        throw CommandException(
          'sem_progresso',
          '"${row.label}" não tem etapa onde retomar (nenhuma etapa concluída ou falha gravada). Escolha a etapa inicial.',
        );
      }
      if (first > end) {
        throw CommandException(
          'etapa_invalida',
          '"${row.label}": a etapa inicial (${first + 1}) vem depois da etapa final (${end + 1}).',
        );
      }
      starts[row.id] = first;
    }
    List<int> plan(WebRecord row) =>
        item.runPlan(start: starts[row.id]!, end: end);
    if (!allowDuplicate) {
      for (final row in rows) {
        if (row.uncertainStepId.isNotEmpty &&
            !plan(row).any((i) => item.steps[i].id == row.uncertainStepId)) {
          throw const CommandException(
            'resultado_incerto',
            'Há uma operação anterior sem resultado confirmado. Retome nessa etapa e confira sua pós-condição antes de avançar.',
          );
        }
      }
    }
    final missing = [
      for (final row in rows)
        if (item.missingFieldsForRun(row, plan(row)) case final fields
            when fields.isNotEmpty)
          item.records.isEmpty
              ? 'o processo usa ${fields.map((f) => '{{$f}}').join(', ')}, mas não há lote'
              : '"${row.label}": ${fields.join(', ')}',
    ];
    if (missing.isNotEmpty) {
      throw CommandException(
        'campo_ausente',
        'Faltam campos (ausentes ou vazios) no lote. ${missing.take(10).join('; ')}${missing.length > 10 ? '; e mais ${missing.length - 10} registro(s)' : ''}. Nada foi executado.',
      );
    }
    for (final row in rows) {
      item.checkRunValues(row, plan(row));
    }
    if (!allowDuplicate) {
      final risks = [
        for (final row in rows)
          if (!(starts[row.id] == 0 && row.restartConfirmed))
            ...item.duplicateRisks(row, plan(row)),
      ];
      if (risks.isNotEmpty) {
        throw CommandException(
          'duplicidade',
          '${risks.take(5).map(item.duplicateMessage).join(' ')} Nada foi executado.',
        );
      }
    }
    if (item.records.isEmpty) {
      _replace(item.copyWith(records: rows));
      await _persist();
    }
    recovery.beginRun();
    busy = true;
    _cancelled = false;
    _abort = Completer<void>();
    activeProjectId = id;
    progress = 0;
    log.clear();
    final startedAt = DateTime.now().toIso8601String();
    lastRun = {
      'processId': id,
      'processName': item.name,
      'running': true,
      'startedAt': startedAt,
      'recordIds': [for (final row in rows) row.id],
    };
    notifyListeners();
    Object? failure;
    var success = 0;
    var awaiting = 0;
    var failed = 0;
    var paused = 0;
    var stopped = false;
    // Etapas corrigidas pelo localizador durante esta execução.
    final adjusted = <String, WebStep>{};
    var directory = '';
    try {
      final base = item.outputDirectory.isEmpty
          ? await GestorPaths.outputDir('AcoesWeb')
          : item.outputDirectory;
      directory = p.join(
        base,
        DateTime.now().microsecondsSinceEpoch.toString(),
      );
      await Directory(directory).create(recursive: true);
      await _watch(
        driver.open(item),
        limit: const Duration(seconds: 150),
        what: 'abrir o navegador do processo',
        context: context,
      );
      await _watch(
        driver.startRecording(),
        limit: const Duration(seconds: 30),
        what: 'registrar a rede',
        context: context,
      );
      for (var i = 0; i < rows.length; i++) {
        _check(context);
        final row = rows[i];
        final output = p.join(
          directory,
          'registro_${(i + 1).toString().padLeft(3, '0')}',
        );
        await Directory(output).create(recursive: true);
        final first = starts[row.id]!;
        final steps = plan(row);
        final total = item.steps.length;
        // Ao retomar, os valores lidos antes continuam valendo.
        final values = {...row.values};
        final extracted = first > 0 ? {...row.extracted} : <String, String>{};
        var current = row.copyWith(
          status: 'running',
          message: first > 0
              ? 'Retomando na etapa ${first + 1}/$total'
              : 'Iniciando',
          outputPath: output,
          completedAt: DateTime.now().toIso8601String(),
          extracted: extracted,
          lastCompletedStepId: first > 0 ? null : '',
          lastCompletedStepIndex: first > 0 ? null : -1,
          failedStepId: '',
          failedStepIndex: -1,
          restartConfirmed: false,
        );
        await _rowResult(id, current);
        var filledDocument = false;
        var savedDocument = false;
        // Etapa onde retomar se algo falhar agora; `null` depois da última.
        int? failedAt = first;
        // Etapa de reposicionamento em execução (antes da etapa inicial).
        int? repositioning;
        try {
          await _watch(
            driver.beginRecord(),
            limit: const Duration(seconds: 30),
            what: 'preparar as abas do registro',
            context: context,
          );
          await _watch(
            driver.navigate(item.url),
            limit: const Duration(seconds: 45) + stepGrace,
            what: 'abrir ${item.url}',
            context: context,
          );
          if (item.captureArtifacts) await _capture(output, 'antes', context);
          for (var n = 0; n < steps.length; n++) {
            final s = steps[n];
            var step = adjusted[item.steps[s].id] ?? item.steps[s];
            repositioning = s < first ? s : null;
            failedAt = s < first ? first : s;
            _check(context);
            progress = (i + n / steps.length) / rows.length;
            final title =
                'Registro ${i + 1}/${rows.length} · Etapa ${s + 1}/$total${repositioning != null ? ' (reposicionamento)' : ''} · ${step.label}';
            if (step.skippedFor(values)) {
              _stage(
                '$title · pulada: o campo ${step.skipIfField} já está preenchido.',
                context,
              );
            } else {
              _stage(title, context);
              final switched = await _watch(
                driver.switchWindow(
                  step.window,
                  Duration(seconds: step.timeoutSeconds),
                ),
                limit: Duration(seconds: step.timeoutSeconds) + stepGrace,
                what: 'trocar de aba na etapa ${s + 1}',
                context: context,
              );
              if (switched && step.window == 'nova') {
                _stage('Etapas seguintes na nova aba do site.', context);
                if (item.captureArtifacts) {
                  await _capture(output, 'antes', context, currentOnly: true);
                }
              }
              String? read;
              try {
                if (current.uncertainStepId == step.id && !allowDuplicate) {
                  if (!await _postcondition(step, values, context)) {
                    throw const CommandException(
                      'resultado_incerto',
                      'A etapa pode ter sido enviada antes da interrupção. Confira o site antes de repetir.',
                    );
                  }
                  _stage(
                    'Resultado anterior confirmado; ação não repetida.',
                    context,
                  );
                } else {
                  // Durable checkpoint BEFORE dispatch, including an uncertain
                  // external-effect marker that survives a killed application.
                  current = current.copyWith(
                    failedStepId: step.id,
                    failedStepIndex: s,
                    uncertainStepId: current.uncertainStepId.isNotEmpty
                        ? current.uncertainStepId
                        : _externalEffect(step)
                        ? step.id
                        : '',
                  );
                  await _rowResult(id, current);
                  final result = await _performRecovering(
                    item,
                    step,
                    values,
                    context,
                  );
                  read = result.read;
                  step = result.step;
                  adjusted[step.id] = step;
                }
              } finally {
                for (final note in driver.takeNotes()) {
                  _stage('Etapa ${s + 1}: $note.', context);
                }
              }
              if (read != null) {
                extracted[step.extractKey] = read;
                if (step.saveAs.isNotEmpty) {
                  values[step.saveAs] = applyWebTransform(
                    read,
                    step.transform,
                  ).trim();
                }
              }
              if (step.action == WebAction.fillEditor) {
                filledDocument = true;
                savedDocument = step.save;
              } else if (step.action == WebAction.saveEditor) {
                filledDocument = true;
                savedDocument = true;
              }
            }
            // Progresso gravado a cada etapa: uma falha ou o fechamento do
            // aplicativo não apagam o que já foi feito no site.
            current = current.copyWith(
              values: Map.of(values),
              extracted: Map.of(extracted),
              uncertainStepId: current.uncertainStepId == step.id
                  ? ''
                  : current.uncertainStepId,
              failedStepId: '',
              failedStepIndex: -1,
              lastCompletedStepId: s < first ? null : step.id,
              lastCompletedStepIndex: s < first ? null : s,
              message: 'Etapa ${s + 1}/$total concluída',
            );
            await _rowResult(id, current);
          }
          repositioning = null;
          failedAt = null;
          _check(context);
          final finished = end == total - 1;
          if (finished && item.successText.isNotEmpty) {
            final confirm = WebStep(
              id: 'confirmar',
              action: WebAction.waitText,
              selector: 'body',
              value: item.successText,
            );
            await _watch(
              driver.perform(confirm, item.successText),
              limit: Duration(seconds: confirm.timeoutSeconds * 2) + stepGrace,
              what: 'conferir o texto de conclusão',
              context: context,
            );
          }
          if (item.captureArtifacts) await _capture(output, 'depois', context);
          // Documento preenchido nunca é assinado pela automação: fica
          // aguardando a revisão (e a assinatura) da pessoa no site.
          await _rowResult(
            id,
            current.result(
              !finished
                  ? 'review'
                  : filledDocument
                  ? 'awaiting'
                  : 'success',
              !finished
                  ? 'Execução parada depois da ${item.stepTitle(end)}, como pedido. Para continuar, retome a partir da etapa ${end + 2}.'
                  : filledDocument
                  ? savedDocument
                        ? 'Documento preenchido e salvo, sem assinatura. Revise e assine no site.'
                        : 'Documento preenchido, sem salvar nem assinar. Revise, salve e assine no site.'
                  : item.successText.isEmpty
                  ? 'Etapas concluídas.'
                  : 'Conclusão confirmada na página.',
              outputPath: output,
              extracted: extracted,
            ),
          );
          if (!finished) {
            paused++;
          } else if (filledDocument) {
            awaiting++;
          } else {
            success++;
          }
        } catch (error) {
          final clearUncertain =
              error is CommandException &&
              webFailureBeforeAction(error.code) &&
              current.uncertainStepId == current.failedStepId;
          final cancelled =
              _cancelled || (context?.cancellationRequested ?? false);
          var message = error is CommandException
              ? error.message
              : error.toString();
          if (repositioning != null) {
            message =
                'Reposicionamento (${item.stepTitle(repositioning)}): $message';
          }
          // Sem resposta numa etapa que cria cadastro: o site pode ter criado.
          if (error is CommandException &&
              error.code == 'navegador_sem_resposta' &&
              failedAt != null &&
              item.steps[failedAt].createsRecord) {
            message =
                '$message Esta etapa cria cadastro no site: confira se ele foi criado antes de retomar.';
          }
          try {
            if (item.captureArtifacts) {
              await _capture(output, 'erro', context, interruptible: false);
            }
          } catch (_) {}
          await _rowResult(
            id,
            current
                .result(
                  cancelled ||
                          (current.uncertainStepId.isNotEmpty &&
                              !clearUncertain)
                      ? 'review'
                      : 'failed',
                  message,
                  outputPath: output,
                  extracted: extracted,
                )
                .copyWith(
                  uncertainStepId: clearUncertain
                      ? ''
                      : current.uncertainStepId,
                  values: Map.of(values),
                  failedStepId: failedAt == null ? '' : item.steps[failedAt].id,
                  failedStepIndex: failedAt ?? -1,
                ),
          );
          _stage(message, context);
          failed++;
          if (cancelled) {
            stopped = true;
            break;
          }
        } finally {
          // O próximo registro recomeça na aba original; as abas abertas
          // pelo site (por exemplo, o editor) ficam abertas para revisão.
          try {
            await _watch(
              driver.endRecord(),
              limit: const Duration(seconds: 20),
              what: 'voltar à aba original',
              interruptible: false,
            );
          } catch (_) {}
        }
        progress = (i + 1) / rows.length;
        notifyListeners();
        if (i < rows.length - 1) {
          final ms =
              item.delayMinMs +
              Random().nextInt(item.delayMaxMs - item.delayMinMs + 1);
          for (var elapsed = 0; elapsed < ms; elapsed += 100) {
            _check(context);
            await _delay(Duration(milliseconds: min(100, ms - elapsed)));
          }
        }
      }
    } on CommandException catch (error) {
      if (error.code != 'cancelado') {
        failure = error;
        rethrow;
      }
      stopped = true;
    } catch (error) {
      failure = error;
      rethrow;
    } finally {
      try {
        if (directory.isNotEmpty && await Directory(directory).exists()) {
          try {
            await _watch(
              driver.stopRecording(directory),
              limit: const Duration(seconds: 20),
              what: 'gravar o registro da rede',
              interruptible: false,
            );
          } catch (_) {}
          await File(p.join(directory, 'resumo.json')).writeAsString(
            const JsonEncoder.withIndent('  ').convert({
              'processId': id,
              'success': success,
              'awaiting': awaiting,
              'failed': failed,
              'partial': paused,
              'cancelled': stopped,
              'records': project(id).records
                  .where((r) => rows.any((row) => row.id == r.id))
                  .map((r) => r.toJson())
                  .toList(),
              'log': log,
            }),
          );
        }
      } finally {
        busy = false;
        activeProjectId = null;
        _abort = null;
        final summary = {
          'success': success,
          'awaiting': awaiting,
          'failed': failed,
          'partial': paused,
          'cancelled': stopped,
        };
        stage = failure == null
            ? runSummary(summary)
            : 'Execução não concluída: ${failure is CommandException ? failure.message : failure}';
        lastRun = {
          ...?lastRun,
          ...summary,
          'running': false,
          'finishedAt': DateTime.now().toIso8601String(),
          'outputPath': directory,
          'summary': stage,
          if (failure != null)
            'error': {
              'code': failure is CommandException ? failure.code : 'erro',
              'message': failure is CommandException
                  ? failure.message
                  : '$failure',
            },
        };
        notifyListeners();
      }
    }
    return {
      'success': success,
      'awaiting': awaiting,
      'failed': failed,
      'partial': paused,
      'cancelled': stopped,
      'outputPath': directory,
    };
  }

  /// Resumo de uma execução para a interface.
  static String runSummary(Map<String, Object?> result) {
    final awaiting = result['awaiting'] as int? ?? 0;
    final partial = result['partial'] as int? ?? 0;
    return 'Concluídos: ${result['success']}'
        '${awaiting > 0 ? ' · Aguardando revisão/assinatura: $awaiting' : ''}'
        '${partial > 0 ? ' · Parados na etapa final escolhida: $partial' : ''}'
        ' · Falhas: ${result['failed']}'
        '${result['cancelled'] == true ? ' · Interrompido' : ''}';
  }
}
