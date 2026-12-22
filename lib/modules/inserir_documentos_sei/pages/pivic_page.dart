import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:uuid/uuid.dart';

import '../application/web_process_service.dart';
import '../domain/pivic.dart';

class PivicPage extends StatefulWidget {
  const PivicPage({super.key, required this.service});
  final WebProcessService service;
  @override
  State<PivicPage> createState() => _PivicPageState();
}

class _PivicPageState extends State<PivicPage> {
  List<Map<String, dynamic>> proposals = [];
  bool loading = true;
  bool saving = false;
  String? error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final raw = await widget.service.store.readJson(pivicKey);
      if (!mounted) return;
      setState(() {
        proposals = (raw as List? ?? [])
            .map((p) => Map<String, dynamic>.from(p as Map))
            .toList();
        loading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          error = '$e';
          loading = false;
        });
      }
    }
  }

  Future<void> _save(Map<String, dynamic> value) async {
    if (saving) return;
    setState(() => saving = true);
    try {
      final next = [...proposals];
      final index = next.indexWhere((p) => p['id'] == value['id']);
      if (index < 0) {
        next.add(value);
      } else {
        next[index] = value;
      }
      await widget.service.store.writeJson(pivicKey, next);
      if (mounted) {
        setState(() {
          proposals = next;
          error = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => error = 'Não foi possível salvar: $e');
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Future<void> _edit([Map<String, dynamic>? old]) async {
    final fields = <String, String>{
      'title': 'Título da proposta *',
      'coordinator': 'Coordenador / orientador *',
      'call': 'Chamada / edital *',
      'unit': 'Unidade do orientador *',
      'students': 'Alunos voluntários (um por linha, até 3) *',
      'pdf': 'Proposta de atividade de pesquisa — PDF *',
      'sender': 'Remetente do documento',
      'documentDate': 'Data do documento (dd/mm/aaaa)',
      'sei': 'Número do processo SEI',
      'directorDate': 'Recebido pela diretoria (dd/mm/aaaa)',
      'secdirpeDate': 'Recebido pela SECDIRPE (dd/mm/aaaa)',
      'registration': 'Número de registro PIVIC da declaração',
      'declaration': 'Arquivo da declaração baixada',
    };
    final inputs = {
      for (final k in fields.keys)
        k: TextEditingController(text: '${old?[k] ?? ''}'),
    };
    var postgraduate = old?['postgraduate'] == true;
    String? validation;
    final route = DialogRoute<Map<String, dynamic>>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          title: Text(
            old == null ? 'Nova proposta PIVIC' : 'Editar proposta PIVIC',
          ),
          content: SizedBox(
            width: 650,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    'Até 5 propostas por coordenador em cada chamada. O plano de trabalho integra o Formulário PIVIC.',
                  ),
                  SwitchListTile(
                    title: const Text('Orientador é aluno de pós-graduação'),
                    value: postgraduate,
                    onChanged: (v) => update(() => postgraduate = v),
                  ),
                  for (final entry in fields.entries)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: TextField(
                        controller: inputs[entry.key],
                        maxLines: entry.key == 'students' ? 3 : 1,
                        decoration: InputDecoration(
                          labelText: entry.value,
                          border: const OutlineInputBorder(),
                          suffixIcon: ['pdf', 'declaration'].contains(entry.key)
                              ? IconButton(
                                  icon: const Icon(Icons.attach_file),
                                  onPressed: () async {
                                    final file = await FilePicker.platform
                                        .pickFiles(
                                          type: FileType.custom,
                                          allowedExtensions: ['pdf'],
                                        );
                                    if (file?.files.single.path != null &&
                                        context.mounted) {
                                      inputs[entry.key]!.text =
                                          file!.files.single.path!;
                                    }
                                  },
                                )
                              : null,
                        ),
                      ),
                    ),
                  if (validation != null)
                    Text(
                      validation!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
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
              onPressed: () async {
                final data = <String, dynamic>{
                  ...?old,
                  'id': old?['id'] ?? const Uuid().v4(),
                  'postgraduate': postgraduate,
                  for (final e in inputs.entries) e.key: e.value.text.trim(),
                };
                final issue = validatePivic(data, proposals);
                if (issue != null) {
                  update(() => validation = issue);
                  return;
                }
                if (!await File('${data['pdf']}').exists()) {
                  if (context.mounted) {
                    update(
                      () => validation =
                          'O PDF não foi encontrado neste computador.',
                    );
                  }
                  return;
                }
                for (final key in [
                  'documentDate',
                  'directorDate',
                  'secdirpeDate',
                ]) {
                  final text = '${data[key]}';
                  if (text.isNotEmpty && _date(text) == null) {
                    update(() => validation = 'Data inválida: use dd/mm/aaaa.');
                    return;
                  }
                }
                if (old?['postgraduate'] != null &&
                    old!['postgraduate'] != postgraduate) {
                  data['done'] = <int>[];
                }
                if (context.mounted) Navigator.pop(context, data);
              },
              child: const Text('Salvar proposta'),
            ),
          ],
        ),
      ),
    );
    final result = await Navigator.of(context).push(route);
    await route.completed;
    for (final c in inputs.values) {
      c.dispose();
    }
    if (result != null) await _save(result);
  }

  static DateTime? _date(String text) {
    final match = RegExp(r'^(\d{2})/(\d{2})/(\d{4})$').firstMatch(text);
    if (match == null) return null;
    final day = int.parse(match[1]!),
        month = int.parse(match[2]!),
        year = int.parse(match[3]!);
    final date = DateTime(year, month, day);
    return date.day == day && date.month == month && date.year == year
        ? date
        : null;
  }

  Widget _deadline(Map<String, dynamic> p, String key, String label) {
    final date = _date('${p[key] ?? ''}');
    if (date == null) return const SizedBox.shrink();
    final due = date.add(const Duration(days: 30));
    return Text(
      '$label: prazo até ${due.day.toString().padLeft(2, '0')}/${due.month.toString().padLeft(2, '0')}/${due.year}',
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Proposição de PIVIC'),
      actions: [
        TextButton.icon(
          onPressed: loading || saving || error != null ? null : () => _edit(),
          icon: const Icon(Icons.add),
          label: const Text('Nova proposta'),
        ),
      ],
    ),
    body: loading
        ? const Center(child: CircularProgressIndicator())
        : ListView(
            padding: const EdgeInsets.all(20),
            children: [
              const Text(
                'Roteiro de preparação e acompanhamento no SEI. Marque cada etapa após realizá-la no sistema. As assinaturas são feitas pelos respectivos responsáveis.',
              ),
              const SelectableText(
                'SEI / cadastro de usuário externo: https://ufu.br/sei',
              ),
              if (error != null)
                Text(
                  error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              if (proposals.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(24),
                  child: Text(
                    'Cadastre a primeira proposta e selecione o PDF correspondente.',
                  ),
                ),
              for (final p in proposals)
                Card(
                  child: ExpansionTile(
                    title: Text('${p['title']}'),
                    subtitle: Text(
                      '${p['coordinator']} • ${p['call']} • Processo: ${p['sei'] ?? ''}',
                    ),
                    childrenPadding: const EdgeInsets.all(16),
                    children: [
                      SelectableText(
                        'Unidade: ${p['unit']}\nAlunos: ${p['students']}\nPDF: ${p['pdf']}',
                      ),
                      _deadline(p, 'directorDate', 'Manifestação da diretoria'),
                      _deadline(p, 'secdirpeDate', 'Devolução pela SECDIRPE'),
                      if ('${p['registration'] ?? ''}'.isNotEmpty)
                        SelectableText('Registro PIVIC: ${p['registration']}'),
                      Wrap(
                        spacing: 12,
                        children: [
                          OutlinedButton(
                            onPressed: saving ? null : () => _edit(p),
                            child: const Text('Editar / registrar andamento'),
                          ),
                          OutlinedButton(
                            onPressed: () async {
                              final steps = pivicSteps(
                                p['postgraduate'] == true,
                              );
                              await Clipboard.setData(
                                ClipboardData(
                                  text:
                                      '${p['title']}\nCoordenador: ${p['coordinator']}\nUnidade: ${p['unit']}\nAlunos: ${p['students']}\nPDF: ${p['pdf']}\n\n${steps.map((s) => '${s.$1}\n${s.$2}').join('\n\n')}',
                                ),
                              );
                              if (context.mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text('Dados e roteiro copiados.'),
                                  ),
                                );
                              }
                            },
                            child: const Text('Copiar dados e roteiro'),
                          ),
                        ],
                      ),
                      for (final entry in pivicSteps(
                        p['postgraduate'] == true,
                      ).asMap().entries)
                        CheckboxListTile(
                          title: Text('${entry.key + 1}. ${entry.value.$1}'),
                          subtitle: Text(entry.value.$2),
                          value: (p['done'] as List? ?? []).contains(entry.key),
                          onChanged: saving
                              ? null
                              : (checked) {
                                  final done = Set<int>.from(
                                    p['done'] as List? ?? [],
                                  );
                                  if (checked == true) {
                                    done.add(entry.key);
                                  } else {
                                    done.remove(entry.key);
                                  }
                                  _save({...p, 'done': done.toList()});
                                },
                        ),
                    ],
                  ),
                ),
            ],
          ),
  );
}
