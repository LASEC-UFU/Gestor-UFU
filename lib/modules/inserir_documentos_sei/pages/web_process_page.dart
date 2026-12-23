import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import 'package:gestor_ufu/modules/inserir_documentos_sei/application/web_process_service.dart';
import 'package:gestor_ufu/modules/inserir_documentos_sei/domain/web_process.dart';
import 'package:gestor_ufu/modules/inserir_documentos_sei/domain/web_recovery.dart';
import 'package:gestor_ufu/modules/inserir_documentos_sei/pages/rich_text_preview.dart';
import 'package:gestor_ufu/platform/command/module_command.dart';
import 'package:gestor_ufu/platform/shell/module_scaffold.dart';

class WebProcessPage extends StatefulWidget {
  const WebProcessPage({required this.service, super.key});
  final WebProcessService service;
  @override
  State<WebProcessPage> createState() => _WebProcessPageState();
}

class _WebProcessPageState extends State<WebProcessPage> {
  WebProcessService get service => widget.service;
  String? _selected;
  bool _loading = true;
  final _selectedRows = <String>{};

  /// Registro usado na prévia do modelo do documento (`null`: campos).
  String? _previewRecordId;

  /// Etapas escolhidas na aba Execução (`null`: a primeira / até o fim).
  String? _startStepId;
  String? _endStepId;

  @override
  void initState() {
    super.initState();
    service.addListener(_changed);
    _guard(() async {
      await service.load();
      if (mounted) setState(() => _loading = false);
    });
  }

  @override
  void dispose() {
    service.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (!mounted) return;
    setState(() {
      if (!service.projects.any((p) => p.id == _selected)) {
        _selected = service.projects.firstOrNull?.id;
        _selectedRows.clear();
      }
      final current = service.projects
          .where((p) => p.id == _selected)
          .firstOrNull;
      _selectedRows.removeWhere(
        (id) => !(current?.records.any((r) => r.id == id) ?? false),
      );
      if (!(current?.records.any((r) => r.id == _previewRecordId) ?? false)) {
        _previewRecordId = null;
      }
      bool missing(String? id) =>
          id != null && !(current?.steps.any((s) => s.id == id) ?? false);
      if (missing(_startStepId)) _startStepId = null;
      if (missing(_endStepId)) _endStepId = null;
    });
  }

  void _message(String text) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
    }
  }

  Future<void> _guard(Future<void> Function() action) async {
    try {
      await action();
    } catch (error) {
      _message(error is CommandException ? error.message : '$error');
    }
  }

  Future<T?> _editorDialog<T>({
    required WidgetBuilder builder,
    bool barrierDismissible = true,
  }) async {
    final route = DialogRoute<T>(
      context: context,
      builder: builder,
      barrierDismissible: barrierDismissible,
    );
    final result = await Navigator.of(context, rootNavigator: true).push(route);
    // Os campos permanecem montados durante a animação de fechamento.
    await route.completed;
    return result;
  }

  Future<bool> _confirm(String title, String text) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(title),
          content: Text(text),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Confirmar'),
            ),
          ],
        ),
      ) ??
      false;

  /// Pergunta com várias saídas: devolve a chave do botão escolhido (o
  /// último em destaque) ou `null` em Cancelar.
  Future<String?> _choose(
    String title,
    String text,
    Map<String, String> options,
  ) => showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: SizedBox(
        width: 560,
        child: SingleChildScrollView(child: Text(text)),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancelar'),
        ),
        for (final entry in options.entries)
          entry.key == options.keys.last
              ? FilledButton(
                  onPressed: () => Navigator.pop(context, entry.key),
                  child: Text(entry.value),
                )
              : TextButton(
                  onPressed: () => Navigator.pop(context, entry.key),
                  child: Text(entry.value),
                ),
      ],
    ),
  );

  /// Avisa que a execução repetiria etapas que criam cadastro no site.
  /// `true`: a pessoa confirmou criar outro.
  Future<bool> _confirmDuplicate(
    WebProcess item,
    List<WebDuplicateRisk> risks,
  ) async =>
      await _choose(
        'Criar outro cadastro no site?',
        '${risks.take(5).map(item.duplicateMessage).join('\n\n')}'
            '${risks.length > 5 ? '\n\nE mais ${risks.length - 5} registro(s).' : ''}'
            '\n\nPara não duplicar, cancele e use "Retomar" no menu do registro.',
        {'duplicate': 'Executar mesmo assim (criar outro)'},
      ) ==
      'duplicate';

  String _planText(WebProcess item, List<int> plan, int start) => plan
      .map(
        (i) =>
            '${i + 1}. ${item.steps[i].label}${i < start ? ' (reposicionamento)' : ''}',
      )
      .join('\n');

  /// Executa [row] a partir da etapa [start] (as anteriores não rodam, exceto
  /// as de reposicionamento).
  Future<void> _resume(WebProcess item, WebRecord row, int start) async {
    final risks = item.duplicateRisks(row, item.runPlan(start: start));
    if (risks.isNotEmpty && !await _confirmDuplicate(item, risks)) return;
    await _guard(() async {
      final result = await service.run(
        item.id,
        recordIds: [row.id],
        startStepId: item.steps[start].id,
        allowDuplicate: risks.isNotEmpty,
      );
      _message(WebProcessService.runSummary(result));
    });
  }

  String _skippedText(WebProcess item, int start) {
    final repositioning = item
        .runPlan(start: start)
        .where((i) => i < start)
        .toList();
    if (start == 0) return 'Todas as etapas serão executadas.';
    return 'As etapas anteriores não serão executadas'
        '${repositioning.isEmpty ? '.' : ', exceto o reposicionamento:\n${_planText(item, repositioning, start)}'}';
  }

  /// "Retomar de onde parou": etapa que falhou ou a seguinte à última
  /// concluída.
  Future<void> _resumeWhereStopped(WebProcess item, WebRecord row) async {
    final start = item.resumeIndex(row);
    if (start == null) return;
    if (await _confirm(
      'Retomar ${row.label}?',
      'Começa na ${item.stepTitle(start)}. ${_skippedText(item, start)}',
    )) {
      await _resume(item, row, start);
    }
  }

  /// Escolha da etapa para retomar [row]; devolve o índice.
  Future<int?> _resumeStepDialog(WebProcess item, WebRecord row) {
    var start = item.resumeIndex(row) ?? 0;
    return showDialog<int>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, update) {
          return AlertDialog(
            title: Text('Retomar ${row.label}'),
            content: SizedBox(
              width: 560,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  DropdownButtonFormField<int>(
                    initialValue: start,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Começar na etapa',
                    ),
                    items: [
                      for (var i = 0; i < item.steps.length; i++)
                        DropdownMenuItem(
                          value: i,
                          child: Text(
                            '${i + 1}. ${item.steps[i].label}',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: (v) => update(() => start = v ?? start),
                  ),
                  const SizedBox(height: 12),
                  Text(_skippedText(item, start)),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Cancelar'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, start),
                child: const Text('Retomar'),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _projectDialog([WebProcess? item]) async {
    final name = TextEditingController(text: item?.name ?? '');
    final url = TextEditingController(text: item?.url ?? '');
    final success = TextEditingController(text: item?.successText ?? '');
    final directory = TextEditingController(text: item?.outputDirectory ?? '');
    final minDelay = TextEditingController(
      text: '${(item?.delayMinMs ?? 1500) / 1000}',
    );
    final maxDelay = TextEditingController(
      text: '${(item?.delayMaxMs ?? 2800) / 1000}',
    );
    var capture = item?.captureArtifacts ?? true;
    var autoApplyFixes = item?.autoApplyFixes ?? false;
    var recovery = item?.recovery ?? const WebRecoverySettings();
    void changeRecovery(Map<String, dynamic> change) => recovery =
        WebRecoverySettings.fromJson({...recovery.toJson(), ...change});
    final form = GlobalKey<FormState>();
    final result = await _editorDialog<Map<String, dynamic>>(
      builder: (context) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          title: Text(item == null ? 'Novo processo' : 'Configurar processo'),
          content: SizedBox(
            width: 650,
            child: SingleChildScrollView(
              child: Form(
                key: form,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextFormField(
                      controller: name,
                      decoration: const InputDecoration(
                        labelText: 'Nome do processo',
                      ),
                      validator: (v) =>
                          (v ?? '').trim().isEmpty ? 'Informe o nome.' : null,
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: url,
                      decoration: const InputDecoration(
                        labelText: 'Endereço inicial do site',
                        hintText: 'https://...',
                      ),
                      validator: (v) {
                        try {
                          validateWebUrl(v ?? '');
                          return null;
                        } catch (_) {
                          return 'Informe uma URL http ou https.';
                        }
                      },
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: success,
                      decoration: const InputDecoration(
                        labelText: 'Texto que confirma a conclusão (opcional)',
                        helperText: 'Ex.: Sua resposta foi registrada',
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: TextFormField(
                            controller: minDelay,
                            decoration: const InputDecoration(
                              labelText: 'Intervalo mínimo (segundos)',
                            ),
                            keyboardType: TextInputType.number,
                            validator: (v) =>
                                double.tryParse(
                                      (v ?? '').replaceAll(',', '.'),
                                    ) ==
                                    null
                                ? 'Número inválido'
                                : null,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: TextFormField(
                            controller: maxDelay,
                            decoration: const InputDecoration(
                              labelText: 'Intervalo máximo (segundos)',
                            ),
                            keyboardType: TextInputType.number,
                            validator: (v) =>
                                double.tryParse(
                                      (v ?? '').replaceAll(',', '.'),
                                    ) ==
                                    null
                                ? 'Número inválido'
                                : null,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: directory,
                      decoration: InputDecoration(
                        labelText: 'Pasta dos resultados (opcional)',
                        suffixIcon: IconButton(
                          icon: const Icon(Icons.folder_open),
                          onPressed: () async {
                            final path = await FilePicker.platform
                                .getDirectoryPath();
                            if (path != null) directory.text = path;
                          },
                        ),
                      ),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text(
                        'Salvar capturas antes e depois de cada registro',
                      ),
                      subtitle: const Text(
                        'Imagem da página, HTML, endereço e registro de execução.',
                      ),
                      value: capture,
                      onChanged: (v) => update(() => capture = v),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text(
                        'Aplicar ajustes automáticos dos componentes',
                      ),
                      subtitle: const Text(
                        'Quando um componente é achado em outro quadro ou pelo nome visível, a etapa é corrigida na hora (com desfazer). Desligado: o ajuste fica como sugestão na aba Etapas.',
                      ),
                      value: autoApplyFixes,
                      onChanged: (v) => update(() => autoApplyFixes = v),
                    ),
                    SwitchListTile(
                      title: const Text('Recuperação automática'),
                      subtitle: const Text(
                        'Preserva o progresso e tenta corrigir falhas operacionais com limites.',
                      ),
                      value: recovery.enabled,
                      onChanged: (v) =>
                          update(() => changeRecovery({'enabled': v})),
                    ),
                    SwitchListTile(
                      title: const Text('Acionar o agente configurado'),
                      subtitle: const Text(
                        'Usa a mesma conta e modelo do Agente de IA, com contexto reduzido e sem credenciais.',
                      ),
                      value: recovery.agent,
                      onChanged: (v) =>
                          update(() => changeRecovery({'agent': v})),
                    ),
                    SwitchListTile(
                      title: const Text('Aprender correções validadas'),
                      value: recovery.learning,
                      onChanged: (v) =>
                          update(() => changeRecovery({'learning': v})),
                    ),
                    SwitchListTile(
                      title: const Text(
                        'Atualizar etapas após validar a correção',
                      ),
                      subtitle: const Text(
                        'As versões anteriores ficam no Histórico de recuperação.',
                      ),
                      value: recovery.updateProcess,
                      onChanged: (v) =>
                          update(() => changeRecovery({'updateProcess': v})),
                    ),
                    for (final field in const {
                      'attempts': ('Tentativas por etapa', 0, 4),
                      'agentCalls': ('Chamadas à IA por execução', 0, 2),
                      'seconds': ('Tempo de recuperação (segundos)', 5, 180),
                      'contextChars': (
                        'Limite de contexto (caracteres)',
                        2000,
                        24000,
                      ),
                    }.entries)
                      TextFormField(
                        initialValue: '${recovery.toJson()[field.key]}',
                        decoration: InputDecoration(labelText: field.value.$1),
                        keyboardType: TextInputType.number,
                        validator: (v) {
                          final n = int.tryParse(v ?? '');
                          return n == null ||
                                  n < field.value.$2 ||
                                  n > field.value.$3
                              ? 'Use ${field.value.$2} a ${field.value.$3}.'
                              : null;
                        },
                        onChanged: (v) {
                          final n = int.tryParse(v);
                          if (n != null) changeRecovery({field.key: n});
                        },
                      ),
                  ],
                ),
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () {
                if (!form.currentState!.validate()) return;
                Navigator.pop(context, <String, dynamic>{
                  if (item != null) ...item.toJson(),
                  'name': name.text.trim(),
                  'url': url.text.trim(),
                  'successText': success.text.trim(),
                  'outputDirectory': directory.text.trim(),
                  'delayMinMs':
                      (double.parse(minDelay.text.replaceAll(',', '.')) * 1000)
                          .round(),
                  'delayMaxMs':
                      (double.parse(maxDelay.text.replaceAll(',', '.')) * 1000)
                          .round(),
                  'captureArtifacts': capture,
                  'autoApplyFixes': autoApplyFixes,
                  'recovery': recovery.toJson(),
                });
              },
              child: const Text('Salvar processo'),
            ),
          ],
        ),
      ),
    );
    for (final c in [name, url, success, directory, minDelay, maxDelay]) {
      c.dispose();
    }
    if (result == null) return;
    await _guard(() async {
      final saved = await service.saveProcess(result);
      if (mounted) {
        setState(() {
          _selected = saved.id;
          _selectedRows.clear();
        });
      }
    });
  }

  Future<void> _useProcessTemplate([WebProcess? source]) => _guard(() async {
    if (service.projects.isEmpty) return;
    var sourceId = source?.id ?? service.projects.first.id;
    final name = TextEditingController(
      text: '${service.project(sourceId).name} - cópia',
    );
    var includeData = false;
    final result = await _editorDialog<Map<String, dynamic>>(
      builder: (context) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          title: const Text('Usar processo como modelo'),
          content: SizedBox(
            width: 600,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: sourceId,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Processo existente',
                  ),
                  items: service.projects
                      .map(
                        (p) =>
                            DropdownMenuItem(value: p.id, child: Text(p.name)),
                      )
                      .toList(),
                  onChanged: (id) => update(() {
                    sourceId = id!;
                    name.text = '${service.project(sourceId).name} - cópia';
                  }),
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: name,
                  decoration: const InputDecoration(
                    labelText: 'Nome do novo processo',
                  ),
                ),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  value: includeData,
                  onChanged: (v) => update(() => includeData = v ?? false),
                  title: const Text('Copiar também os dados do lote'),
                  subtitle: const Text(
                    'Os registros copiados começarão como pendentes.',
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, {
                'processId': sourceId,
                'name': name.text,
                'includeData': includeData,
              }),
              child: const Text('Criar processo'),
            ),
          ],
        ),
      ),
    );
    name.dispose();
    if (result == null) return;
    final item = await service.duplicateProcess(
      result['processId'] as String,
      name: result['name'] as String,
      includeData: result['includeData'] as bool,
    );
    if (mounted) {
      setState(() {
        _selected = item.id;
        _selectedRows.clear();
      });
    }
  });

  Future<void> _importProject() => _guard(() async {
    final file = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['json'],
    );
    final path = file?.files.single.path;
    if (path == null) return;
    final item = await service.importProcess(path);
    if (mounted) {
      setState(() {
        _selected = item.id;
        _selectedRows.clear();
      });
    }
  });

  Future<void> _exportProject(WebProcess item) => _guard(() async {
    final path = await FilePicker.platform.saveFile(
      fileName: 'processo-web.json',
      type: FileType.custom,
      allowedExtensions: ['json'],
    );
    if (path != null) {
      _message(
        'Processo exportado: ${await service.exportProcess(item.id, path)}',
      );
    }
  });

  Future<void> _stepDialog(WebProcess item, [WebStep? old]) async {
    final name = TextEditingController(text: old?.name ?? '');
    final selector = TextEditingController(text: old?.selector ?? '');
    final target = TextEditingController(text: old?.target ?? '');
    final value = TextEditingController(text: old?.value ?? '');
    final timeout = TextEditingController(text: '${old?.timeoutSeconds ?? 30}');
    final saveAs = TextEditingController(text: old?.saveAs ?? '');
    final skipIf = TextEditingController(text: old?.skipIfField ?? '');
    final postSelector = TextEditingController(
      text: old?.postcondition?.selector ?? '',
    );
    final postText = TextEditingController(
      text: old?.postcondition?.text ?? '',
    );
    final postFrames = TextEditingController(
      text: (old?.postcondition?.framePath ?? []).join(' > '),
    );
    var runOnResume = old?.runOnResume ?? false;
    var createsRecord = old?.createsRecord ?? false;
    var acceptDialog = old?.acceptDialog ?? false;
    var action = old?.action ?? WebAction.fill;
    var actionWasChosen = old != null;
    var transform = old?.transform ?? 'none';
    var framePath = old?.framePath ?? <Object>[];
    var window = old?.window ?? '';
    var save = old?.save ?? false;
    var picking = false;
    String? error;
    final form = GlobalKey<FormState>();
    final result = await _editorDialog<WebStep>(
      barrierDismissible: false,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          title: Text(old == null ? 'Adicionar ação' : 'Editar ação'),
          content: SizedBox(
            width: 690,
            child: SingleChildScrollView(
              child: Form(
                key: form,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextFormField(
                      controller: name,
                      decoration: const InputDecoration(
                        labelText: 'Nome da etapa (opcional)',
                      ),
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<WebAction>(
                      initialValue: action,
                      decoration: const InputDecoration(
                        labelText: 'Tipo de ação',
                      ),
                      items: WebAction.values
                          .map(
                            (a) => DropdownMenuItem(
                              value: a,
                              child: Text(a.label),
                            ),
                          )
                          .toList(),
                      onChanged: picking
                          ? null
                          : (v) => update(() {
                              action = v!;
                              actionWasChosen = true;
                            }),
                    ),
                    if (action.usesSelector) ...[
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: selector,
                        decoration: InputDecoration(
                          labelText: switch (action) {
                            WebAction.fillEditor ||
                            WebAction.saveEditor => 'Raiz do editor (opcional)',
                            WebAction.key =>
                              'Componente que recebe a tecla (opcional)',
                            _ => 'ID ou seletor do componente HTML',
                          },
                          hintText: switch (action) {
                            WebAction.fillEditor || WebAction.saveEditor =>
                              'Vazio: detecta a área .ck-editor__editable editável',
                            WebAction.key =>
                              'Vazio: o componente que estiver em foco',
                            _ => 'Ex.: #nome, id=nome ou input[name="nome"]',
                          },
                        ),
                        validator: (v) =>
                            action.needsSelector &&
                                (v ?? '').trim().isEmpty &&
                                target.text.trim().isEmpty
                            ? 'Selecione um componente ou informe o nome visível.'
                            : null,
                      ),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton.icon(
                          icon: const Icon(Icons.ads_click),
                          label: Text(
                            picking
                                ? 'Clique no componente no navegador…'
                                : 'Selecionar componente na página',
                          ),
                          onPressed: picking
                              ? null
                              : () async {
                                  update(() {
                                    picking = true;
                                    error = null;
                                  });
                                  try {
                                    final picked = await service.pickElement(
                                      item.id,
                                    );
                                    if (!dialogContext.mounted) return;
                                    selector.text = picked.selector;
                                    if (picked.target.isNotEmpty) {
                                      target.text = picked.target;
                                    }
                                    if (name.text.isEmpty) {
                                      name.text = picked.label;
                                    }
                                    update(() {
                                      framePath = picked.framePath;
                                      if (!actionWasChosen) {
                                        action = switch (picked.role) {
                                          'button' => WebAction.click,
                                          'checkbox' => WebAction.check,
                                          _ => switch (picked.inputType) {
                                            'checkbox' => WebAction.check,
                                            'file' => WebAction.upload,
                                            _ => switch (picked.tag) {
                                              'select' => WebAction.select,
                                              'button' ||
                                              'a' => WebAction.click,
                                              _ => WebAction.fill,
                                            },
                                          },
                                        };
                                      }
                                    });
                                  } catch (e) {
                                    if (dialogContext.mounted) {
                                      update(() => error = e.toString());
                                    }
                                  } finally {
                                    if (dialogContext.mounted) {
                                      update(() => picking = false);
                                    }
                                  }
                                },
                        ),
                      ),
                      if (action != WebAction.fillEditor)
                        TextFormField(
                          controller: target,
                          decoration: const InputDecoration(
                            labelText: 'Nome visível do componente (opcional)',
                            hintText: 'Ex.: Incluir Documento, Salvar, Público',
                            helperText:
                                'Como a pessoa vê o componente (título, texto, rótulo ou dica). Usado quando o seletor falha ou está vazio.',
                            helperMaxLines: 2,
                          ),
                        ),
                      if (framePath.isNotEmpty)
                        Text(
                          'Componente em quadro interno: ${framePathLabel(framePath)} (se não estiver ali, os outros quadros também são procurados)',
                        ),
                    ],
                    const SizedBox(height: 12),
                    if (action == WebAction.key)
                      DropdownButtonFormField<String>(
                        initialValue: webKeyName(value.text) ?? 'Enter',
                        decoration: const InputDecoration(
                          labelText: 'Tecla',
                          helperText:
                              'Ex.: Seta para baixo e depois Enter para escolher a primeira sugestão de um campo de busca.',
                        ),
                        items: [
                          for (final key in webKeys.entries)
                            DropdownMenuItem(
                              value: key.key,
                              child: Text(key.value),
                            ),
                        ],
                        onChanged: (v) => value.text = v ?? 'Enter',
                      )
                    else
                      TextFormField(
                        controller: value,
                        enabled: action.usesValue,
                        minLines: 1,
                        maxLines: action == WebAction.fillEditor ? 6 : 1,
                        style: action == WebAction.fillEditor
                            ? const TextStyle(
                                fontFamily: 'Consolas',
                                fontSize: 12,
                              )
                            : null,
                        decoration: InputDecoration(
                          labelText: switch (action) {
                            WebAction.navigate => 'Endereço a abrir',
                            WebAction.pause => 'Segundos de pausa',
                            WebAction.click =>
                              'Texto exato do elemento (opcional)',
                            WebAction.type => 'Texto a digitar',
                            WebAction.upload => 'Caminho do arquivo',
                            WebAction.fillEditor =>
                              'Modelo HTML da etapa (opcional)',
                            _ => 'Valor',
                          },
                          helperText: switch (action) {
                            WebAction.fillEditor =>
                              'Vazio: usa o modelo do documento do processo (aba Configuração).',
                            WebAction.type =>
                              'Digita tecla por tecla, como uma pessoa. Use em campos de busca que mostram sugestões. Aceita {{campo}}.',
                            WebAction.click =>
                              'Com texto, aguarda até a espera máxima um elemento visível com esse texto, inclusive na lista de sugestões do último campo digitado.',
                            _ =>
                              'Texto fixo ou {{campo}} para usar um valor de cada registro.',
                          },
                          helperMaxLines: 2,
                        ),
                      ),
                    if (item.fields.isNotEmpty && action != WebAction.key)
                      Wrap(
                        spacing: 6,
                        children: [
                          for (final field in item.fields)
                            ActionChip(
                              label: Text('{{$field}}'),
                              onPressed: () => action == WebAction.fillEditor
                                  ? _insertAtCursor(value, '{{$field}}')
                                  : value.text = '{{$field}}',
                            ),
                        ],
                      ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: DropdownButtonFormField<String>(
                            initialValue: transform,
                            decoration: InputDecoration(
                              labelText: action == WebAction.fillEditor
                                  ? 'Ajuste de cada campo do lote'
                                  : 'Ajuste do valor',
                            ),
                            items: const [
                              DropdownMenuItem(
                                value: 'none',
                                child: Text('Manter como está'),
                              ),
                              DropdownMenuItem(
                                value: 'digits',
                                child: Text('Somente números'),
                              ),
                              DropdownMenuItem(
                                value: 'trim',
                                child: Text('Remover espaços nas pontas'),
                              ),
                              DropdownMenuItem(
                                value: 'upper',
                                child: Text('Letras maiúsculas'),
                              ),
                              DropdownMenuItem(
                                value: 'lower',
                                child: Text('Letras minúsculas'),
                              ),
                            ],
                            onChanged: (v) => update(() => transform = v!),
                          ),
                        ),
                        const SizedBox(width: 12),
                        SizedBox(
                          width: 150,
                          child: TextFormField(
                            controller: timeout,
                            decoration: const InputDecoration(
                              labelText: 'Espera máxima (s)',
                            ),
                            keyboardType: TextInputType.number,
                            validator: (v) {
                              final n = int.tryParse(v ?? '');
                              return n == null || n < 1 || n > 120
                                  ? 'Use 1 a 120'
                                  : null;
                            },
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      initialValue: window,
                      decoration: const InputDecoration(
                        labelText: 'Aba em que a ação acontece',
                        helperText:
                            'Nova aba: aguarda a aba/janela que o site abriu neste registro (por exemplo, o editor após Salvar). No fim do registro, volta à aba original.',
                        helperMaxLines: 2,
                      ),
                      items: const [
                        DropdownMenuItem(
                          value: '',
                          child: Text('Mesma aba da etapa anterior'),
                        ),
                        DropdownMenuItem(
                          value: 'nova',
                          child: Text('Nova aba/janela aberta pelo site'),
                        ),
                        DropdownMenuItem(
                          value: 'original',
                          child: Text('Aba original do processo'),
                        ),
                      ],
                      onChanged: (v) => update(() => window = v ?? ''),
                    ),
                    if (action == WebAction.read) ...[
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: saveAs,
                        decoration: const InputDecoration(
                          labelText: 'Guardar o valor lido no campo (opcional)',
                          hintText: 'Ex.: processo_sei',
                          helperText:
                              'O valor vira {{campo}} do registro: usado nas etapas seguintes, ao retomar e em outros processos.',
                          helperMaxLines: 2,
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: skipIf,
                      decoration: const InputDecoration(
                        labelText:
                            'Pular se este campo já estiver preenchido (opcional)',
                        hintText: 'Ex.: processo_sei',
                      ),
                    ),
                    TextFormField(
                      controller: postSelector,
                      decoration: const InputDecoration(
                        labelText: 'Pós-condição: seletor único (opcional)',
                        helperText:
                            'Confirma o resultado antes de aprender ou repetir uma ação com efeito externo.',
                      ),
                    ),
                    TextFormField(
                      controller: postText,
                      decoration: const InputDecoration(
                        labelText: 'Pós-condição: texto esperado',
                        hintText: 'Aceita {{campo}}',
                      ),
                    ),
                    TextFormField(
                      controller: postFrames,
                      decoration: const InputDecoration(
                        labelText: 'Pós-condição: quadros separados por >',
                        helperText:
                            'Vazio: página principal. A validação usa somente este quadro.',
                      ),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      value: runOnResume,
                      onChanged: (v) => update(() => runOnResume = v),
                      title: const Text('Executar também ao retomar'),
                      subtitle: const Text(
                        'Reposicionamento: ao retomar numa etapa posterior, roda antes dela para levar o navegador à tela certa (ex.: abrir o processo pelo número). Na execução normal, roda na sua posição.',
                      ),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      value: createsRecord,
                      onChanged: (v) => update(() => createsRecord = v),
                      title: const Text('Esta etapa cria um cadastro no site'),
                      subtitle: const Text(
                        'Executar de novo um registro que já passou por ela pede confirmação, para não duplicar o cadastro.',
                      ),
                    ),
                    if (_answersDialogs(action))
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        value: acceptDialog,
                        onChanged: (v) => update(() => acceptDialog = v),
                        title: const Text('Aceitar confirmação do site (OK)'),
                        subtitle: const Text(
                          'Se esta etapa abrir uma pergunta do site ("Confirma…?"), responde OK. Desligado: responde Cancelar. Avisos simples são sempre fechados com OK e anotados no log.',
                        ),
                      ),
                    if (action == WebAction.fillEditor)
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        value: save,
                        onChanged: (v) => update(() => save = v),
                        title: const Text(
                          'Clicar em Salvar do editor e aguardar a confirmação',
                        ),
                        subtitle: const Text(
                          'Desligado: o texto fica preenchido para você revisar e salvar. A automação nunca assina.',
                        ),
                      ),
                    if (error != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: Text(
                          error!,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () {
                if (picking) service.stop();
                Navigator.pop(dialogContext);
              },
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: picking
                  ? null
                  : () {
                      if (!form.currentState!.validate()) return;
                      Navigator.pop(
                        dialogContext,
                        WebStep(
                          id: old?.id ?? const Uuid().v4(),
                          name: name.text.trim(),
                          action: action,
                          selector: selector.text.trim(),
                          target: target.text.trim(),
                          value: action == WebAction.key
                              ? webKeyName(value.text) ?? 'Enter'
                              : value.text,
                          transform: transform,
                          framePath: framePath,
                          timeoutSeconds: int.parse(timeout.text),
                          window: window,
                          save: action == WebAction.fillEditor && save,
                          saveAs: action == WebAction.read
                              ? webFieldName(saveAs.text)
                              : '',
                          runOnResume: runOnResume,
                          createsRecord: createsRecord,
                          skipIfField: webFieldName(skipIf.text),
                          alternatives: old?.alternatives ?? const [],
                          postcondition: postSelector.text.trim().isEmpty
                              ? null
                              : WebPostcondition(
                                  selector: postSelector.text.trim(),
                                  text: postText.text,
                                  framePath: postFrames.text
                                      .split('>')
                                      .map((v) => v.trim())
                                      .where((v) => v.isNotEmpty)
                                      .toList(),
                                  timeoutSeconds:
                                      old?.postcondition?.timeoutSeconds ?? 5,
                                ),
                          acceptDialog: _answersDialogs(action) && acceptDialog,
                        ),
                      );
                    },
              child: const Text('Salvar ação'),
            ),
          ],
        ),
      ),
    );
    for (final c in [
      name,
      selector,
      target,
      value,
      timeout,
      saveAs,
      skipIf,
      postSelector,
      postText,
      postFrames,
    ]) {
      c.dispose();
    }
    if (result == null) return;
    await _guard(() async {
      await service.saveSteps(item.id, [
        if (old == null) ...item.steps,
        if (old == null) result,
        if (old != null)
          for (final step in item.steps) step.id == old.id ? result : step,
      ]);
      // saveAs novo: registros que já tinham lido o valor recebem o campo.
      final filled = service
          .project(item.id)
          .records
          .where(
            (r) =>
                result.saveAs.isNotEmpty &&
                !isBlankWebValue(r.values[result.saveAs]) &&
                isBlankWebValue(
                  item.records
                      .where((o) => o.id == r.id)
                      .firstOrNull
                      ?.values[result.saveAs],
                ),
          )
          .length;
      if (filled > 0) {
        _message(
          'Campo ${result.saveAs} preenchido em $filled registro(s) com o valor já lido.',
        );
      }
    });
  }

  void _insertAtCursor(TextEditingController controller, String text) {
    final selection = controller.selection;
    final start = selection.isValid ? selection.start : controller.text.length;
    final end = selection.isValid ? selection.end : controller.text.length;
    controller.value = TextEditingValue(
      text: controller.text.replaceRange(start, end, text),
      selection: TextSelection.collapsed(offset: start + text.length),
    );
  }

  Future<void> _templateDialog(WebProcess item) async {
    final html = TextEditingController(text: item.documentTemplate);
    final result = await _editorDialog<String>(
      barrierDismissible: false,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, update) {
          final used = templateFields(html.text);
          return AlertDialog(
            title: const Text('Modelo do documento'),
            content: SizedBox(
              width: 1100,
              height: 560,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(
                          child: TextField(
                            controller: html,
                            expands: true,
                            maxLines: null,
                            textAlignVertical: TextAlignVertical.top,
                            style: const TextStyle(
                              fontFamily: 'Consolas',
                              fontSize: 12,
                            ),
                            decoration: const InputDecoration(
                              labelText: 'HTML do modelo',
                              alignLabelWithHint: true,
                              border: OutlineInputBorder(),
                              hintText:
                                  '<p class="Texto_Alinhado_Esquerda"><strong>Nome:</strong> {{nome}}</p>',
                            ),
                            onChanged: (_) => update(() {}),
                          ),
                        ),
                        const SizedBox(height: 8),
                        const Text(
                          'Um <p class="..."> por parágrafo; <strong> para negrito; <p class="...">&nbsp;</p> para linha em branco. {{campo|upper}} deixa só aquele campo em maiúsculas (também trim, lower, digits).',
                        ),
                        if (item.fields.isNotEmpty) ...[
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            children: [
                              for (final field in item.fields)
                                ActionChip(
                                  label: Text('{{$field}}'),
                                  onPressed: () => update(
                                    () => _insertAtCursor(html, '{{$field}}'),
                                  ),
                                ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          'Prévia formatada',
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                        const SizedBox(height: 8),
                        Expanded(
                          child: SingleChildScrollView(
                            child: RichTextPreview(html: html.text),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          used.isEmpty
                              ? 'Nenhum {{campo}} usado.'
                              : 'Campos usados: ${used.join(', ')}',
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('Cancelar'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(dialogContext, html.text),
                child: const Text('Salvar modelo'),
              ),
            ],
          );
        },
      ),
    );
    html.dispose();
    if (result == null) return;
    await _guard(() async {
      await service.saveDocumentTemplate(item.id, result);
      _message('Modelo do documento salvo.');
    });
  }

  Widget _documentTemplateCard(WebProcess item) {
    final fields = templateFields(item.documentTemplate);
    final missing = service.missingFields(item.id, fields: fields);
    final previewRow = item.records
        .where((r) => r.id == _previewRecordId)
        .firstOrNull;
    final preview = previewRow == null
        ? item.documentTemplate
        : service.documentPreview(item.id, recordId: previewRow.id);
    final usedBy = item.steps.where((s) => s.usesDocumentTemplate).length;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Modelo do documento',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                const SizedBox(width: 12),
                // O tema do app dá largura infinita aos OutlinedButton; numa
                // Row isso espremia o título a uma letra por linha.
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 44),
                  ),
                  onPressed: service.busy ? null : () => _templateDialog(item),
                  icon: const Icon(Icons.edit_note),
                  label: Text(
                    item.documentTemplate.isEmpty
                        ? 'Criar modelo'
                        : 'Editar modelo',
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              'Texto formatado com {{campos}} do lote, usado pela ação "${WebAction.fillEditor.label}" quando a etapa não tem HTML próprio${usedBy == 0 ? '' : ' (usado por $usedBy etapa${usedBy == 1 ? '' : 's'})'}.',
            ),
            if (item.documentTemplate.isEmpty)
              const Padding(
                padding: EdgeInsets.only(top: 8),
                child: Text('Nenhum modelo cadastrado.'),
              )
            else ...[
              const SizedBox(height: 12),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  for (final field in fields)
                    Chip(
                      label: Text('{{$field}}'),
                      visualDensity: VisualDensity.compact,
                    ),
                ],
              ),
              if (missing.isNotEmpty) ...[
                const SizedBox(height: 12),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Theme.of(
                      context,
                    ).colorScheme.errorContainer.withValues(alpha: .6),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    'Registros sem campos do modelo (a execução não começa enquanto faltar campo):\n${missing.take(6).map((m) => '• ${m.record.label}: ${m.fields.join(', ')}').join('\n')}${missing.length > 6 ? '\n• e mais ${missing.length - 6} registro(s)' : ''}',
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onErrorContainer,
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 12),
              Row(
                children: [
                  const Text('Prévia com: '),
                  const SizedBox(width: 8),
                  Flexible(
                    child: DropdownButton<String?>(
                      value: previewRow?.id,
                      isExpanded: true,
                      items: [
                        const DropdownMenuItem<String?>(
                          value: null,
                          child: Text('Campos do modelo'),
                        ),
                        for (final row in item.records)
                          DropdownMenuItem<String?>(
                            value: row.id,
                            child: Text(
                              row.label,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                      ],
                      onChanged: (id) => setState(() => _previewRecordId = id),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 460),
                child: SingleChildScrollView(
                  child: RichTextPreview(html: preview),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _editRecord(WebProcess item, [WebRecord? row]) async {
    final controllers = <String, TextEditingController>{
      for (final field in {...item.fields, ...?row?.values.keys})
        field: TextEditingController(text: row?.values[field] ?? ''),
    };
    if (controllers.isEmpty) controllers['nome'] = TextEditingController();
    final newField = TextEditingController();
    final result = await _editorDialog<Map<String, String>>(
      builder: (context) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          title: Text(row == null ? 'Novo registro' : 'Editar registro'),
          content: SizedBox(
            width: 650,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final entry in controllers.entries)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: TextField(
                        controller: entry.value,
                        decoration: InputDecoration(labelText: entry.key),
                      ),
                    ),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: newField,
                          decoration: const InputDecoration(
                            labelText: 'Nome de um novo campo',
                            hintText: 'Ex.: matricula',
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Adicionar campo',
                        icon: const Icon(Icons.add),
                        onPressed: () {
                          final field = newField.text.trim();
                          if (field.isNotEmpty &&
                              !controllers.containsKey(field)) {
                            update(() {
                              controllers[field] = TextEditingController();
                              newField.clear();
                            });
                          }
                        },
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, {
                for (final entry in controllers.entries)
                  entry.key: entry.value.text,
              }),
              child: const Text('Salvar registro'),
            ),
          ],
        ),
      ),
    );
    for (final c in controllers.values) {
      c.dispose();
    }
    newField.dispose();
    if (result != null) {
      await _guard(
        () => service.saveRecord(item.id, result, recordId: row?.id),
      );
    }
  }

  Future<void> _importData(WebProcess item) => _guard(() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['json'],
    );
    final path = result?.files.single.path;
    if (path == null) return;
    final count = await service.importData(item.id, path);
    _message('$count registros importados.');
  });
  Future<void> _exportData(WebProcess item) => _guard(() async {
    final path = await FilePicker.platform.saveFile(
      fileName: 'dados.json',
      type: FileType.custom,
      allowedExtensions: ['json'],
    );
    if (path != null) {
      _message('Dados exportados: ${await service.exportData(item.id, path)}');
    }
  });
  Future<void> _dataTemplate(WebProcess item) => _guard(() async {
    final path = await FilePicker.platform.saveFile(
      fileName: 'modelo-dados.json',
      type: FileType.custom,
      allowedExtensions: ['json'],
    );
    if (path == null) return;
    final fields = item.fields.isEmpty ? ['nome'] : item.fields;
    await File(path).writeAsString(
      const JsonEncoder.withIndent('  ').convert([
        {for (final field in fields) field: ''},
      ]),
    );
    _message('Modelo JSON salvo.');
  });

  /// Reabre [row] desde a etapa 1. Se ele já criou cadastro no site,
  /// oferece retomar em vez de duplicar.
  Future<void> _reopen(WebProcess item, WebRecord row) async {
    final risks = service.restartRisks(item.id, row.id);
    if (risks.isEmpty) {
      if (await _confirm(
        'Executar este registro novamente?',
        'Confira o resultado no site antes de repetir. O registro voltará a pendente e será executado desde a etapa 1.',
      )) {
        await service.resetRecord(item.id, row.id);
      }
      return;
    }
    final resume = item.safeResumeIndex(row);
    final choice = await _choose(
      'Este registro já criou cadastro no site',
      item.duplicateMessage(risks.first),
      {
        'duplicate': 'Reabrir mesmo assim (criar outro)',
        if (resume != null) 'resume': 'Retomar a partir da etapa ${resume + 1}',
      },
    );
    if (choice == 'duplicate') {
      await service.resetRecord(item.id, row.id, allowDuplicate: true);
    } else if (choice == 'resume') {
      await _resume(item, row, resume!);
    }
  }

  int _stepAt(WebProcess item, String? id, int fallback) {
    final index = id == null ? -1 : item.stepIndex(id);
    return index < 0 ? fallback : index;
  }

  Future<void> _execute(WebProcess item) async {
    final start = _stepAt(item, _startStepId, 0);
    final end = _stepAt(item, _endStepId, item.steps.length - 1);
    if (start > end) {
      _message('A etapa final vem antes da etapa inicial.');
      return;
    }
    final partial = start > 0;
    final ids = _selectedRows.isEmpty ? null : _selectedRows.toList();
    final rows = service.runRecords(item.id, recordIds: ids, partial: partial);
    final count = item.records.isEmpty ? 1 : rows.length;
    if (count == 0) {
      _message(
        ids == null
            ? 'Não há registros pendentes. Para executar de novo, use "Executar todos do início".'
            : 'Os registros selecionados já foram executados. Para executar de novo, use "Executar seleção do início".',
      );
      return;
    }
    final plan = item.runPlan(start: start, end: end);
    if (!await _confirm(
      'Executar ${item.name}?',
      'Serão executadas ${plan.length} etapas para $count registro(s) em:\n${item.url}\n\n'
          '${partial ? 'As etapas antes da ${start + 1} não serão executadas.\n' : ''}'
          '${_planText(item, plan, start)}'
          '${item.fillsDocument ? '\n\nO documento é preenchido no editor e fica aguardando a sua revisão. A automação nunca assina.' : ''}',
    )) {
      return;
    }
    final risks = [
      for (final row in rows)
        if (!(start == 0 && row.restartConfirmed))
          ...item.duplicateRisks(row, plan),
    ];
    if (risks.isNotEmpty && !await _confirmDuplicate(item, risks)) return;
    await _guard(() async {
      final result = await service.run(
        item.id,
        recordIds: ids,
        startStepId: partial ? item.steps[start].id : null,
        endStepId: end < item.steps.length - 1 ? item.steps[end].id : null,
        allowDuplicate: risks.isNotEmpty,
      );
      _message(WebProcessService.runSummary(result));
    });
  }

  /// Executa de novo, desde a etapa 1, a seleção ou todos os registros,
  /// inclusive os concluídos, com falha ou aguardando revisão.
  Future<void> _restart(WebProcess item) async {
    final end = _stepAt(item, _endStepId, item.steps.length - 1);
    final ids = _selectedRows.isEmpty ? null : _selectedRows.toList();
    final rows = service.runRecords(item.id, recordIds: ids, restart: true);
    if (rows.isEmpty) {
      _message('Não há registros no lote.');
      return;
    }
    final done = rows.where((r) => !r.pending).length;
    final plan = item.runPlan(start: 0, end: end);
    if (!await _confirm(
      'Executar ${item.name} desde o início?',
      'Serão executadas ${plan.length} etapas, desde a etapa 1, para ${rows.length} registro(s) em:\n${item.url}\n\n'
          '${done > 0 ? '$done registro(s) já executado(s) (concluídos, com falha ou aguardando) serão executados de novo: o que eles já enviaram ao site será enviado outra vez.\n\n' : ''}'
          '${_planText(item, plan, 0)}'
          '${item.fillsDocument ? '\n\nO documento é preenchido no editor e fica aguardando a sua revisão. A automação nunca assina.' : ''}',
    )) {
      return;
    }
    final risks = [
      for (final row in rows)
        if (!row.restartConfirmed) ...item.duplicateRisks(row, plan),
    ];
    if (risks.isNotEmpty && !await _confirmDuplicate(item, risks)) return;
    await _guard(() async {
      final result = await service.run(
        item.id,
        recordIds: ids,
        restart: true,
        endStepId: end < item.steps.length - 1 ? item.steps[end].id : null,
        allowDuplicate: risks.isNotEmpty,
      );
      _message(WebProcessService.runSummary(result));
    });
  }

  Widget _stepPicker(
    WebProcess item, {
    required String label,
    required String? value,
    required ValueChanged<String?> onChanged,
    String? emptyLabel,
  }) => SizedBox(
    width: 320,
    child: DropdownButtonFormField<String?>(
      // Recria o campo quando as etapas mudam (o valor precisa existir).
      key: ValueKey('$label:$value:${item.steps.map((s) => s.id).join(',')}'),
      initialValue: value,
      isExpanded: true,
      decoration: InputDecoration(labelText: label),
      items: [
        if (emptyLabel != null)
          DropdownMenuItem(value: null, child: Text(emptyLabel)),
        for (var i = 0; i < item.steps.length; i++)
          DropdownMenuItem(
            value: item.steps[i].id,
            child: Text(
              '${i + 1}. ${item.steps[i].label}',
              overflow: TextOverflow.ellipsis,
            ),
          ),
      ],
      onChanged: service.busy ? null : onChanged,
    ),
  );

  Widget _configuration(WebProcess item) => ListView(
    padding: const EdgeInsets.all(20),
    children: [
      Card(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(item.name, style: Theme.of(context).textTheme.headlineSmall),
              const SizedBox(height: 8),
              SelectableText(item.url),
              const SizedBox(height: 16),
              Text(
                'Confirmação: ${item.successText.isEmpty ? 'Somente conclusão das etapas' : item.successText}',
              ),
              Text(
                'Intervalo entre registros: ${item.delayMinMs / 1000} a ${item.delayMaxMs / 1000} segundos',
              ),
              Text(
                'Resultados: ${item.outputDirectory.isEmpty ? 'Documentos / GestorUFU Agente / AcoesWeb' : item.outputDirectory}',
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 12,
                runSpacing: 8,
                children: [
                  FilledButton.icon(
                    onPressed: service.busy
                        ? null
                        : () => _guard(() => service.openSite(item.id)),
                    icon: const Icon(Icons.open_in_browser),
                    label: const Text('Abrir site / fazer login'),
                  ),
                  OutlinedButton.icon(
                    onPressed: service.busy ? null : () => _projectDialog(item),
                    icon: const Icon(Icons.settings),
                    label: const Text('Configurar processo'),
                  ),
                  OutlinedButton.icon(
                    onPressed: service.busy ? null : () => _exportProject(item),
                    icon: const Icon(Icons.download),
                    label: const Text('Exportar processo'),
                  ),
                  OutlinedButton.icon(
                    onPressed: service.busy
                        ? null
                        : () => _useProcessTemplate(item),
                    icon: const Icon(Icons.copy_outlined),
                    label: const Text('Usar processo como modelo'),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              const Text(
                'Cada processo usa seu próprio navegador. Faça login nele quando necessário; a sessão fica salva neste computador.',
              ),
            ],
          ),
        ),
      ),
      const SizedBox(height: 16),
      _documentTemplateCard(item),
      OutlinedButton.icon(
        onPressed: () => _recoveryHistory(item),
        icon: const Icon(Icons.history),
        label: const Text('Histórico de recuperação'),
      ),
      const SizedBox(height: 16),
      const Text(
        '1. Configure as etapas na ordem desejada.\n2. Importe ou cadastre os dados do lote.\n3. Confira e execute os registros pendentes.',
      ),
    ],
  );

  Future<void> _recoveryHistory(WebProcess item) async {
    final events = await service.recovery.history(item.id);
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Histórico de recuperação'),
        content: SizedBox(
          width: 750,
          height: 450,
          child: events.isEmpty
              ? const Text('Nenhuma recuperação registrada.')
              : ListView(
                  children: [
                    for (final event in events)
                      ListTile(
                        title: Text('${event['stepId']} · ${event['state']}'),
                        subtitle: Text(
                          '${event['at']}\n${event['code'] ?? ''}\n${event['before'] ?? ''}\n${event['after'] ?? ''}',
                        ),
                        trailing: event['state'] == 'validated'
                            ? TextButton(
                                onPressed: service.busy
                                    ? null
                                    : () async {
                                        Navigator.pop(dialogContext);
                                        await _guard(() async {
                                          await service.rollbackRecovery(
                                            item.id,
                                            event['id'] as String,
                                          );
                                          _message(
                                            'Versão anterior restaurada e aprendizado revogado.',
                                          );
                                        });
                                      },
                                child: const Text('Restaurar versão'),
                              )
                            : null,
                      ),
                  ],
                ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Fechar'),
          ),
        ],
      ),
    );
  }

  String _stepOptions(WebStep step) => [
    if (step.postcondition != null) ' · valida pós-condição',
    if (step.window == 'nova') ' · nova aba',
    if (step.window == 'original') ' · aba original',
    if (step.action == WebAction.fillEditor)
      step.save ? ' · salva no editor' : ' · sem salvar',
    if (step.action == WebAction.saveEditor) ' · nunca assina',
    if (step.saveAs.isNotEmpty) ' · grava {{${step.saveAs}}}',
    if (step.runOnResume) ' · reposicionamento',
    if (step.createsRecord) ' · cria cadastro',
    if (step.acceptDialog) ' · aceita confirmação do site',
    if (step.skipIfField.isNotEmpty)
      ' · pula se {{${step.skipIfField}}} preenchido',
  ].join();

  String _stepValue(WebStep step) {
    if (step.usesDocumentTemplate) return '\nModelo do documento do processo';
    if (step.value.isEmpty) return '';
    return '\n${step.value.replaceAll(RegExp(r'\s+'), ' ')}';
  }

  /// Aviso de ajuste automático do componente: aceitar/descartar (sugestão)
  /// ou aceitar/desfazer (já aplicado).
  Widget _fixBanner(WebProcess item, WebStep step, WebStepFix fix) {
    final when = DateTime.tryParse(fix.at)?.toLocal();
    final date = when == null
        ? ''
        : ' em ${when.day.toString().padLeft(2, '0')}/${when.month.toString().padLeft(2, '0')} ${when.hour.toString().padLeft(2, '0')}:${when.minute.toString().padLeft(2, '0')}';
    final location = [
      if (fix.selector.isNotEmpty) 'seletor ${fix.selector}',
      fix.framePath.isEmpty
          ? 'página principal'
          : 'quadro ${framePathLabel(fix.framePath)}',
    ].join(' · ');
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.amber.withValues(alpha: .16),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            fix.applied
                ? 'Etapa ajustada automaticamente$date: $location'
                : 'Ajuste sugerido$date: $location',
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          if (fix.reason.isNotEmpty) Text(fix.reason),
          Wrap(
            spacing: 8,
            children: [
              TextButton(
                onPressed: service.busy
                    ? null
                    : () => _guard(
                        () =>
                            service.resolveFix(item.id, step.id, accept: true),
                      ),
                child: const Text('Aceitar'),
              ),
              TextButton(
                onPressed: service.busy
                    ? null
                    : () => _guard(
                        () =>
                            service.resolveFix(item.id, step.id, accept: false),
                      ),
                child: Text(fix.applied ? 'Desfazer' : 'Descartar'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _steps(WebProcess item) => Column(
    children: [
      Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            FilledButton.icon(
              onPressed: service.busy ? null : () => _stepDialog(item),
              icon: const Icon(Icons.add),
              label: const Text('Adicionar ação'),
            ),
            const SizedBox(width: 16),
            const Expanded(
              child: Text(
                'As ações serão executadas nesta ordem. Use as setas para reordenar.',
              ),
            ),
          ],
        ),
      ),
      Expanded(
        child: item.steps.isEmpty
            ? const Center(
                child: Text(
                  'Adicione a primeira ação e selecione um componente na página.',
                ),
              )
            : ListView.builder(
                itemCount: item.steps.length,
                itemBuilder: (context, index) {
                  final step = item.steps[index];
                  return Card(
                    margin: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 4,
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        ListTile(
                          leading: CircleAvatar(child: Text('${index + 1}')),
                          title: Text(
                            step.name.isEmpty ? step.action.label : step.name,
                          ),
                          subtitle: Text(
                            '${step.action.label}${step.selector.isEmpty ? '' : ' · ${step.selector}'}${step.target.isEmpty ? '' : ' · "${step.target}"'}${step.framePath.isEmpty ? '' : ' · quadro ${framePathLabel(step.framePath)}'}${_stepOptions(step)}${_stepValue(step)}',
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                          ),
                          isThreeLine: _stepValue(step).isNotEmpty,
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                tooltip: 'Mover para cima',
                                icon: const Icon(Icons.arrow_upward),
                                onPressed: service.busy || index == 0
                                    ? null
                                    : () => _guard(() async {
                                        final steps = [...item.steps];
                                        steps.insert(
                                          index - 1,
                                          steps.removeAt(index),
                                        );
                                        await service.saveSteps(item.id, steps);
                                      }),
                              ),
                              IconButton(
                                tooltip: 'Mover para baixo',
                                icon: const Icon(Icons.arrow_downward),
                                onPressed:
                                    service.busy ||
                                        index == item.steps.length - 1
                                    ? null
                                    : () => _guard(() async {
                                        final steps = [...item.steps];
                                        steps.insert(
                                          index + 1,
                                          steps.removeAt(index),
                                        );
                                        await service.saveSteps(item.id, steps);
                                      }),
                              ),
                              IconButton(
                                tooltip: 'Editar ação',
                                icon: const Icon(Icons.edit_outlined),
                                onPressed: service.busy
                                    ? null
                                    : () => _stepDialog(item, step),
                              ),
                              IconButton(
                                tooltip: 'Remover ação',
                                icon: const Icon(Icons.delete_outline),
                                onPressed: service.busy
                                    ? null
                                    : () async {
                                        if (await _confirm(
                                          'Remover ação?',
                                          'A ação será retirada desta sequência.',
                                        )) {
                                          await _guard(
                                            () => service.saveSteps(
                                              item.id,
                                              item.steps
                                                  .where((s) => s.id != step.id)
                                                  .toList(),
                                            ),
                                          );
                                        }
                                      },
                              ),
                            ],
                          ),
                        ),
                        if (step.fix != null) _fixBanner(item, step, step.fix!),
                      ],
                    ),
                  );
                },
              ),
      ),
    ],
  );

  Widget _data(WebProcess item) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Padding(
        padding: const EdgeInsets.all(16),
        child: Wrap(
          spacing: 10,
          runSpacing: 8,
          children: [
            FilledButton.icon(
              onPressed: service.busy ? null : () => _editRecord(item),
              icon: const Icon(Icons.add),
              label: const Text('Novo registro'),
            ),
            OutlinedButton.icon(
              onPressed: service.busy || _selectedRows.length != 1
                  ? null
                  : () {
                      final selectedId = _selectedRows.single;
                      final row = item.records
                          .where((record) => record.id == selectedId)
                          .firstOrNull;
                      if (row != null) _editRecord(item, row);
                    },
              icon: const Icon(Icons.edit_outlined),
              label: const Text('Editar selecionado'),
            ),
            OutlinedButton.icon(
              onPressed: service.busy ? null : () => _importData(item),
              icon: const Icon(Icons.upload_file),
              label: const Text('Importar JSON'),
            ),
            OutlinedButton(
              onPressed: service.busy ? null : () => _exportData(item),
              child: const Text('Exportar dados'),
            ),
            TextButton(
              onPressed: service.busy ? null : () => _dataTemplate(item),
              child: const Text('Salvar modelo JSON'),
            ),
            Text(
              '${item.records.length} registros · ${item.records.where((r) => r.pending).length} pendentes',
            ),
          ],
        ),
      ),
      Expanded(
        child: item.records.isEmpty
            ? const Center(
                child: Text(
                  'Importe uma lista JSON ou cadastre registros.\nSem lote, o processo executa uma única vez usando valores fixos.',
                  textAlign: TextAlign.center,
                ),
              )
            : SingleChildScrollView(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: DataTable(
                    onSelectAll: service.busy
                        ? null
                        : (checked) => setState(() {
                            if (checked == true) {
                              _selectedRows.addAll(
                                item.records.map((r) => r.id),
                              );
                            } else {
                              _selectedRows.clear();
                            }
                          }),
                    columns: [
                      const DataColumn(label: Text('Situação')),
                      for (final field in item.fields)
                        DataColumn(label: Text(field)),
                      const DataColumn(label: Text('Ações')),
                    ],
                    rows: [
                      for (final row in item.records)
                        DataRow(
                          selected: _selectedRows.contains(row.id),
                          onSelectChanged: service.busy
                              ? null
                              : (selected) => setState(() {
                                  if (selected == true) {
                                    _selectedRows.add(row.id);
                                  } else {
                                    _selectedRows.remove(row.id);
                                  }
                                }),
                          cells: [
                            DataCell(
                              Tooltip(
                                message: row.message,
                                child: Chip(
                                  label: ConstrainedBox(
                                    constraints: const BoxConstraints(
                                      maxWidth: 340,
                                    ),
                                    child: Text(
                                      item.statusText(row),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  backgroundColor: switch (row.status) {
                                    'success' => Colors.green.withValues(
                                      alpha: .16,
                                    ),
                                    'failed' => Colors.red.withValues(
                                      alpha: .16,
                                    ),
                                    'review' => Colors.orange.withValues(
                                      alpha: .16,
                                    ),
                                    'awaiting' => Colors.blue.withValues(
                                      alpha: .16,
                                    ),
                                    _ => null,
                                  },
                                ),
                              ),
                            ),
                            for (final field in item.fields)
                              DataCell(
                                ConstrainedBox(
                                  constraints: const BoxConstraints(
                                    maxWidth: 220,
                                  ),
                                  child: Tooltip(
                                    message: row.values[field] ?? '',
                                    child: Text(
                                      row.values[field] ?? '',
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ),
                              ),
                            DataCell(
                              PopupMenuButton<String>(
                                enabled: !service.busy,
                                onSelected: (action) => _guard(() async {
                                  if (action == 'edit') {
                                    await _editRecord(item, row);
                                  }
                                  if (action == 'remove' &&
                                      await _confirm(
                                        'Remover registro?',
                                        row.label,
                                      )) {
                                    await service.removeRecord(item.id, row.id);
                                  }
                                  if (action == 'reset') {
                                    await _reopen(item, row);
                                  }
                                  if (action == 'resume') {
                                    await _resumeWhereStopped(item, row);
                                  }
                                  if (action == 'resumeFrom') {
                                    final start = await _resumeStepDialog(
                                      item,
                                      row,
                                    );
                                    if (start != null) {
                                      await _resume(item, row, start);
                                    }
                                  }
                                  if (action == 'complete') {
                                    await service.completeRecord(
                                      item.id,
                                      row.id,
                                    );
                                  }
                                }),
                                itemBuilder: (context) => [
                                  const PopupMenuItem(
                                    value: 'edit',
                                    child: Text('Editar registro'),
                                  ),
                                  if (row.awaiting)
                                    const PopupMenuItem(
                                      value: 'complete',
                                      child: Text(
                                        'Marcar como concluído (revisado e assinado)',
                                      ),
                                    ),
                                  if (!row.pending &&
                                      item.resumeIndex(row) != null)
                                    PopupMenuItem(
                                      value: 'resume',
                                      child: Text(
                                        'Retomar de onde parou (etapa ${item.resumeIndex(row)! + 1})',
                                      ),
                                    ),
                                  if (item.steps.isNotEmpty)
                                    const PopupMenuItem(
                                      value: 'resumeFrom',
                                      child: Text(
                                        'Retomar a partir da etapa...',
                                      ),
                                    ),
                                  if (!row.pending)
                                    const PopupMenuItem(
                                      value: 'reset',
                                      child: Text(
                                        'Reabrir (executar desde a etapa 1)',
                                      ),
                                    ),
                                  const PopupMenuItem(
                                    value: 'remove',
                                    child: Text('Remover registro'),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                    ],
                  ),
                ),
              ),
      ),
    ],
  );

  Widget _execution(WebProcess item) => Padding(
    padding: const EdgeInsets.all(20),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 12,
          runSpacing: 8,
          children: [
            FilledButton.icon(
              onPressed: service.busy ? null : () => _execute(item),
              icon: const Icon(Icons.play_arrow),
              label: Text(
                _selectedRows.isEmpty
                    ? 'Executar pendentes'
                    : 'Executar seleção',
              ),
            ),
            if (item.records.isNotEmpty)
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(minimumSize: const Size(0, 44)),
                onPressed: service.busy ? null : () => _restart(item),
                icon: const Icon(Icons.replay),
                label: Text(
                  _selectedRows.isEmpty
                      ? 'Executar todos do início'
                      : 'Executar seleção do início',
                ),
              ),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(minimumSize: const Size(0, 44)),
              onPressed: service.busy ? service.stop : null,
              icon: const Icon(Icons.stop),
              label: const Text('Parar'),
            ),
            if (item.steps.isNotEmpty) ...[
              _stepPicker(
                item,
                label: 'Começar na etapa:',
                value: _startStepId ?? item.steps.first.id,
                onChanged: (id) => setState(
                  () => _startStepId = id == item.steps.first.id ? null : id,
                ),
              ),
              _stepPicker(
                item,
                label: 'Parar na etapa:',
                value: _endStepId,
                emptyLabel: 'Até o fim',
                onChanged: (id) => setState(() => _endStepId = id),
              ),
            ],
          ],
        ),
        const SizedBox(height: 16),
        Text(service.stage.isEmpty ? 'Pronto para executar.' : service.stage),
        const SizedBox(height: 8),
        if (service.busy) LinearProgressIndicator(value: service.progress),
        const SizedBox(height: 16),
        Expanded(
          child: Card(
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [for (final line in service.log) SelectableText(line)],
            ),
          ),
        ),
        for (final row
            in item.records.where((r) => r.outputPath.isNotEmpty).take(3))
          SelectableText('Resultado de ${row.label}: ${row.outputPath}'),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final item = service.projects.where((p) => p.id == _selected).firstOrNull;
    return ModuleScaffold(
      moduleId: 'inserir-documentos-sei',
      actions: [
        FilledButton.icon(
          onPressed: service.busy ? null : () => _projectDialog(),
          icon: const Icon(Icons.add),
          label: const Text('Novo processo'),
        ),
        PopupMenuButton<String>(
          enabled: !service.busy,
          onSelected: (action) => _guard(() async {
            if (action == 'template') await _useProcessTemplate();
            if (action == 'import') await _importProject();
            if (action == 'remove' &&
                item != null &&
                await _confirm('Remover processo?', item.name)) {
              await service.removeProcess(item.id);
            }
          }),
          itemBuilder: (context) => [
            PopupMenuItem(
              value: 'template',
              enabled: service.projects.isNotEmpty,
              child: const Text('Usar processo como modelo'),
            ),
            const PopupMenuItem(
              value: 'import',
              child: Text('Importar processo'),
            ),
            if (item != null)
              const PopupMenuItem(
                value: 'remove',
                child: Text('Remover processo'),
              ),
          ],
        ),
      ],
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : service.projects.isEmpty
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.touch_app_rounded, size: 56),
                  const SizedBox(height: 16),
                  const Text(
                    'Crie uma sequência de ações para executar em um site.',
                  ),
                  const SizedBox(height: 20),
                  Wrap(
                    spacing: 12,
                    children: [
                      FilledButton(
                        onPressed: () => _projectDialog(),
                        child: const Text('Novo processo'),
                      ),
                      OutlinedButton(
                        onPressed: _importProject,
                        child: const Text('Importar processo'),
                      ),
                    ],
                  ),
                ],
              ),
            )
          : Column(
              children: [
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: DropdownButtonFormField<String>(
                    key: ValueKey(_selected),
                    initialValue: _selected,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Processo'),
                    items: service.projects
                        .map(
                          (p) => DropdownMenuItem(
                            value: p.id,
                            child: Text(p.name),
                          ),
                        )
                        .toList(),
                    onChanged: service.busy
                        ? null
                        : (id) {
                            setState(() {
                              _selected = id;
                              _selectedRows.clear();
                              _startStepId = null;
                              _endStepId = null;
                            });
                          },
                  ),
                ),
                if (item != null)
                  Expanded(
                    child: DefaultTabController(
                      key: ValueKey(item.id),
                      length: 4,
                      child: Column(
                        children: [
                          const TabBar(
                            isScrollable: true,
                            tabAlignment: TabAlignment.start,
                            tabs: [
                              Tab(text: 'Configuração'),
                              Tab(text: 'Etapas'),
                              Tab(text: 'Dados do lote'),
                              Tab(text: 'Execução'),
                            ],
                          ),
                          Expanded(
                            child: TabBarView(
                              children: [
                                _configuration(item),
                                _steps(item),
                                _data(item),
                                _execution(item),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
    );
  }
}

/// Ações que mexem num componente e podem fazer o site abrir uma
/// confirmação ("Confirma…?"): só nelas a etapa oferece responder OK.
bool _answersDialogs(WebAction action) => const {
  WebAction.click,
  WebAction.key,
  WebAction.fill,
  WebAction.type,
  WebAction.select,
  WebAction.check,
  WebAction.uncheck,
  WebAction.upload,
}.contains(action);
