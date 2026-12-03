import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:puppeteer/puppeteer.dart';

import 'package:gestor_ufu/modules/inserir_documentos_sei/domain/rich_text_check.dart';
import 'package:gestor_ufu/modules/inserir_documentos_sei/domain/web_process.dart';
import 'package:gestor_ufu/platform/command/module_command.dart';
import 'package:gestor_ufu/platform/services/browser_service.dart';

abstract class WebBrowserDriver {
  Future<void> open(WebProcess process);
  Future<void> navigate(String url);
  Future<PickedWebElement> pick(bool Function() cancelled);
  Future<String?> perform(WebStep step, String value);

  /// Salva HTML, imagem e endereço de cada aba usada no registro atual: a
  /// original como `name.*` e as outras como `name_aba2.*`, `name_aba3.*`.
  /// Com [currentOnly], somente a aba em que as etapas estão sendo executadas.
  Future<void> capture(
    String directory,
    String name, {
    bool currentOnly = false,
  });
  Future<void> startRecording();
  Future<void> stopRecording(String directory);

  /// Início de um registro: a aba atual passa a ser a original e as abas que
  /// já estão abertas não contam como "nova".
  Future<void> beginRecord() async {}

  /// Passa a executar as etapas em outra aba ([webStepWindows]). Retorna
  /// `true` quando trocou de aba.
  Future<bool> switchWindow(String window, Duration timeout) async => false;

  /// Fim do registro: as próximas ações voltam para a aba original. As abas
  /// abertas pelo site continuam abertas para a revisão da pessoa.
  Future<void> endRecord() async {}
}

class PuppeteerWebBrowserDriver extends WebBrowserDriver {
  PuppeteerWebBrowserDriver({this.pageFactory});
  final Future<Page> Function(WebProcess)? pageFactory;
  final _pages = <String, Page>{};
  Page? _current;

  /// Aba inicial do processo e abas usadas no registro atual (a original
  /// primeiro).
  Page? _origin;
  final _recordPages = <Page>[];

  /// Abas que já existiam no início do registro (ID → endereço).
  final _knownTargets = <String, String>{};
  final _subscriptions = <StreamSubscription<Object?>>[];
  bool _recording = false;
  final _network = <Map<String, Object?>>[];

  Page get _page =>
      _current ??
      (throw const CommandException(
        'navegador_fechado',
        'Abra o site do processo.',
      ));

  @override
  Future<void> open(WebProcess process) async {
    validateWebUrl(process.url);
    var page = _pages[process.id];
    if (page == null || page.isClosed) {
      final safeId = process.id.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
      if (pageFactory != null) {
        page = await pageFactory!(process);
      } else {
        final browser = await BrowserService.open(
          profileDir: BrowserService.localProfile('AutomacaoWeb_$safeId'),
        );
        page = await BrowserService.firstPage(browser);
      }
      _pages[process.id] = page;
    }
    _current = page;
    _origin = page;
    _recordPages
      ..clear()
      ..add(page);
    if (page.url == null || page.url == 'about:blank') {
      await navigate(process.url);
    }
    await page.bringToFront();
  }

  @override
  Future<void> beginRecord() async {
    final origin = _origin ?? _page;
    _current = origin;
    _recordPages
      ..clear()
      ..add(origin);
    _knownTargets
      ..clear()
      ..addAll({
        for (final target in origin.browser.targets)
          if (target.type == 'page') target.targetID.value: target.url,
      });
  }

  @override
  Future<void> endRecord() async {
    final origin = _origin;
    if (origin == null || origin.isClosed) return;
    _current = origin;
    try {
      await origin.bringToFront();
    } catch (_) {}
  }

  @override
  Future<bool> switchWindow(String window, Duration timeout) async {
    switch (window) {
      case '':
        return false;
      case 'original':
        final origin = _origin ?? _page;
        if (identical(origin, _current)) return false;
        _current = origin;
        await origin.bringToFront();
        return true;
      case 'nova':
        final page = await _waitNewPage(timeout);
        _current = page;
        _recordPages.add(page);
        if (_recording) _listen(page);
        await page.bringToFront();
        return true;
    }
    throw const CommandException(
      'janela_invalida',
      'Use window vazio (mesma aba), "nova" ou "original".',
    );
  }

  static bool _isUserPage(Target target) {
    final url = target.url;
    return target.type == 'page' &&
        !target.isDestroyed &&
        (url.isEmpty ||
            url == 'about:blank' ||
            url.startsWith('http://') ||
            url.startsWith('https://'));
  }

  /// Aba aberta durante este registro (ou uma aba antiga que o site reabriu
  /// em outro endereço), ainda não usada pelas etapas.
  Future<Page> _waitNewPage(Duration timeout) async {
    final origin = _origin ?? _page;
    final used = {for (final page in _recordPages) page.target.targetID.value};
    final watch = Stopwatch()..start();
    while (true) {
      final candidates = origin.browser.targets
          .where((t) => _isUserPage(t) && !used.contains(t.targetID.value))
          .toList();
      final target =
          candidates
              .where((t) => !_knownTargets.containsKey(t.targetID.value))
              .lastOrNull ??
          candidates
              .where((t) => _knownTargets[t.targetID.value] != t.url)
              .lastOrNull;
      if (target != null) {
        final page = await target.page;
        while ((page.url ?? '').isEmpty || page.url == 'about:blank') {
          if (watch.elapsed >= timeout) break;
          await Future<void>.delayed(const Duration(milliseconds: 150));
        }
        return page;
      }
      if (watch.elapsed >= timeout) {
        throw CommandException(
          'janela_ausente',
          'A nova aba ou janela não abriu em ${timeout.inSeconds} s. Confira se o site a abriu (ou se bloqueou o pop-up) e, se necessário, adicione antes uma etapa que clique no botão que a abre.',
        );
      }
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }
  }

  @override
  Future<void> navigate(String url) async {
    validateWebUrl(url);
    await _page.goto(
      url,
      wait: Until.domContentLoaded,
      timeout: const Duration(seconds: 45),
    );
  }

  List<int> _pathFor(Frame frame) {
    final path = <int>[];
    var current = frame;
    while (current.parentFrame != null) {
      final parent = current.parentFrame!;
      path.insert(0, parent.childFrames.indexOf(current));
      current = parent;
    }
    return path;
  }

  @override
  Future<PickedWebElement> pick(bool Function() cancelled) async {
    final script = await rootBundle.loadString(
      'assets/web_automation/picker.js',
    );
    final armed = <Frame>{};
    final deadline = DateTime.now().add(const Duration(seconds: 90));
    await _page.bringToFront();
    try {
      while (DateTime.now().isBefore(deadline) && !cancelled()) {
        for (final frame in _page.frames) {
          try {
            if (armed.add(frame)) await frame.evaluate(script);
            final value = await frame.evaluate<Map?>(
              '() => window.__gestorWebPicker?.result || null',
            );
            if (value == null) continue;
            if (value['cancelled'] == true) {
              throw const CommandException('cancelado', 'Seleção cancelada.');
            }
            return PickedWebElement(
              selector: value['selector'] as String,
              label: value['label'] as String,
              tag: value['tag'] as String,
              inputType: value['inputType'] as String,
              role: value['role'] as String? ?? '',
              framePath: _pathFor(frame),
              options: (value['options'] as List)
                  .map((o) => Map<String, String>.from(o as Map))
                  .toList(),
            );
          } on CommandException {
            rethrow;
          } catch (_) {
            // Um quadro pode ser removido enquanto a página carrega.
          }
        }
        await Future<void>.delayed(const Duration(milliseconds: 180));
      }
      throw const CommandException('cancelado', 'Seleção encerrada.');
    } finally {
      for (final frame in armed) {
        try {
          await frame.evaluate('() => window.__gestorWebPicker?.cleanup()');
        } catch (_) {}
      }
    }
  }

  Frame _frame(WebStep step) {
    var frame = _page.mainFrame;
    for (final index in step.framePath) {
      if (index >= frame.childFrames.length) {
        throw const CommandException(
          'quadro_ausente',
          'O quadro selecionado não existe nesta página. Selecione o componente novamente.',
        );
      }
      frame = frame.childFrames[index];
    }
    return frame;
  }

  Future<String> _resolveSelector(
    Frame frame,
    String raw,
    Duration timeout,
  ) async {
    final watch = Stopwatch()..start();
    while (true) {
      try {
        return await frame.evaluate<String>(
          r'''raw => {
          const id = raw.startsWith('id=') ? raw.slice(3) : raw;
          return document.getElementById(id) ? '#' + CSS.escape(id) : raw;
        }''',
          args: [raw],
        );
      } catch (error) {
        final message = error.toString().toLowerCase();
        if (watch.elapsed >= timeout ||
            !(message.contains('context was destroyed') ||
                message.contains('cannot find context'))) {
          rethrow;
        }
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
    }
  }

  Future<void> _click(Frame frame, ElementHandle element) async {
    final navigation = frame
        .waitForNavigation(
          timeout: const Duration(seconds: 2),
          wait: Until.domContentLoaded,
        )
        .then<void>((_) {})
        .catchError((_) {});
    // O clique ocorre uma única vez; somente a espera pela navegação é tolerante.
    await element.click();
    await Future.any<void>([
      navigation,
      Future<void>.delayed(const Duration(milliseconds: 450)),
    ]);
  }

  @override
  Future<String?> perform(WebStep step, String value) async {
    final timeout = Duration(seconds: step.timeoutSeconds);
    if (step.action == WebAction.navigate) {
      await navigate(value);
      return null;
    }
    if (step.action == WebAction.pause) {
      final seconds = double.tryParse(value.replaceAll(',', '.'));
      if (seconds == null || seconds < 0 || seconds > 60) {
        throw const CommandException(
          'pausa_invalida',
          'A pausa precisa estar entre 0 e 60 segundos.',
        );
      }
      await Future<void>.delayed(
        Duration(milliseconds: (seconds * 1000).round()),
      );
      return null;
    }
    if (step.action == WebAction.fillEditor) {
      await _fillEditor(step, value, timeout);
      return null;
    }
    final frame = _frame(step);
    final selector = await _resolveSelector(frame, step.selector, timeout);
    if (step.action == WebAction.waitText) {
      final handle = await frame.waitForFunction(
        '(selector, text) => [...document.querySelectorAll(selector)].some(el => el.getClientRects().length && getComputedStyle(el).visibility !== "hidden" && (el.innerText || el.textContent || "").includes(text))',
        args: [selector, value],
        timeout: timeout,
      );
      await handle.dispose();
      return null;
    }
    // Google Forms também mantém inputs ocultos com o mesmo identificador.
    // Resolva o componente visível entre todos os resultados do seletor.
    final handle = await frame.waitForFunction(
      r'''(selector, allowHidden, editable) => [...document.querySelectorAll(selector)].find(el => {
        if (allowHidden) return true;
        const style = getComputedStyle(el);
        return el.getClientRects().length > 0 && style.visibility !== 'hidden' && style.visibility !== 'collapse' && el.type !== 'hidden'
          && (!editable || (!el.disabled && !el.readOnly && el.getAttribute('aria-disabled') !== 'true'));
      }) || false''',
      args: [
        selector,
        step.action == WebAction.upload,
        step.action == WebAction.fill,
      ],
      timeout: timeout,
    );
    final element = handle.asElement;
    if (element == null) {
      await handle.dispose();
      throw const CommandException(
        'elemento_ausente',
        'Componente HTML não encontrado.',
      );
    }
    try {
      switch (step.action) {
        case WebAction.fill:
          await element.evaluate(r'''el => {
            el.focus();
            if (el.isContentEditable) { el.textContent = ''; }
            else {
              const proto = el instanceof HTMLTextAreaElement ? HTMLTextAreaElement.prototype : HTMLInputElement.prototype;
              const setter = Object.getOwnPropertyDescriptor(proto, 'value')?.set;
              if (!setter) throw new Error('O componente não é um campo de texto.');
              setter.call(el, '');
            }
            el.dispatchEvent(new Event('input', {bubbles:true}));
            el.dispatchEvent(new Event('change', {bubbles:true}));
          }''');
          if (value.isNotEmpty) await element.type(value);
          final filled = await element.evaluate<bool>(
            '(el, value) => (el.isContentEditable ? el.textContent : el.value) === value',
            args: [value],
          );
          if (filled != true) {
            throw const CommandException(
              'preenchimento_incompleto',
              'O campo não recebeu o valor completo. O processo foi interrompido antes das próximas etapas.',
            );
          }
        case WebAction.click:
          if (value.isEmpty) {
            await _click(frame, element);
          } else {
            final buttons = await frame.$$(selector);
            var found = false;
            try {
              for (final button in buttons) {
                final visible = await button.evaluate<bool>(
                  'el => el.getClientRects().length > 0 && getComputedStyle(el).visibility !== "hidden"',
                );
                if (visible != true) continue;
                final label = await button.evaluate<String>(
                  'el => (el.innerText || el.value || el.textContent || "").trim()',
                );
                if (label == value.trim()) {
                  await _click(frame, button);
                  found = true;
                  break;
                }
              }
            } finally {
              for (final button in buttons) {
                await button.dispose();
              }
            }
            if (!found) {
              throw CommandException(
                'elemento_ausente',
                'Não encontrei o botão com o texto "$value".',
              );
            }
          }
        case WebAction.select:
          final option = await element.evaluate<String?>(
            '(el, value) => [...el.options].find(o => o.value === value || o.text.trim() === value)?.value ?? null',
            args: [value],
          );
          if (option == null) {
            throw CommandException(
              'opcao_ausente',
              'Opção "$value" não encontrada.',
            );
          }
          await element.select([option]);
        case WebAction.check:
        case WebAction.uncheck:
          final checked = await element.evaluate<bool>(
            'el => el.checked ?? (el.getAttribute("aria-checked") === "true")',
          );
          if (checked != (step.action == WebAction.check)) {
            await _click(frame, element);
          }
        case WebAction.read:
          return await element.evaluate<String>(
            'el => (el.innerText || el.textContent || el.value || "").trim()',
          );
        case WebAction.upload:
          final file = File(value);
          if (!await file.exists()) {
            throw const CommandException(
              'arquivo_nao_encontrado',
              'Arquivo para anexar não encontrado.',
            );
          }
          await element.uploadFile([file]);
        case WebAction.wait:
          break;
        case WebAction.waitText:
        case WebAction.navigate:
        case WebAction.pause:
        case WebAction.fillEditor:
          break;
      }
    } finally {
      await element.dispose();
    }
    return null;
  }

  /// Substitui o conteúdo de uma raiz do CKEditor 5 por [html], confere o
  /// que o editor guardou e, com [WebStep.save], clica em Salvar. Nunca
  /// aciona assinatura.
  Future<void> _fillEditor(WebStep step, String html, Duration timeout) async {
    final frame = _frame(step);
    // O editor pode ainda estar carregando na aba nova: o ID simples (ou
    // id=...) é resolvido dentro do script, a cada tentativa.
    final selector = step.selector.trim();
    final String state;
    try {
      final handle = await frame.waitForFunction(
        '(selector) => { $_findEditorJs const r = findEditor(selector); '
        'return r.wait ? false : (r.error || "ok:" + r.rootName); }',
        args: [selector],
        timeout: timeout,
      );
      state = '${await handle.jsonValue}';
      await handle.dispose();
    } on TimeoutException {
      throw CommandException(
        'editor_ausente',
        'O editor de texto (.ck-editor__editable) não ficou pronto em ${step.timeoutSeconds} s nesta aba.',
      );
    }
    if (state == 'editor_ambiguo') {
      throw const CommandException(
        'editor_ambiguo',
        'Há mais de uma área editável na página. Informe na etapa o seletor da raiz a preencher.',
      );
    }
    if (state == 'editor_somente_leitura') {
      throw const CommandException(
        'editor_somente_leitura',
        'A raiz escolhida do editor não é editável. Selecione a área do corpo do documento.',
      );
    }
    final root = state.substring(3);
    final result = await frame.evaluate<Map>(
      '(selector, rootName, html) => { $_findEditorJs const r = findEditor(selector); '
      'if (!r.editor || r.rootName !== rootName) return {error: true}; '
      'r.editor.setData({[rootName]: html}); '
      'return {data: r.editor.getData({rootName})}; }',
      args: [selector, root, html],
    );
    if (result['error'] == true) {
      throw const CommandException(
        'editor_ausente',
        'O editor mudou durante o preenchimento. Confira a aba do editor.',
      );
    }
    final difference = richTextDifference(html, '${result['data']}');
    if (difference != null) {
      throw CommandException(
        'formatacao_divergente',
        '$difference O documento não foi salvo; confira o editor.',
      );
    }
    if (step.save) await _saveEditor(frame, selector, root, step, timeout);
  }

  Future<void> _saveEditor(
    Frame frame,
    String selector,
    String root,
    WebStep step,
    Duration timeout,
  ) async {
    final clicked = await frame.evaluate<String>(
      _clickEditorSaveJs,
      args: [selector],
    );
    if (clicked == 'desabilitado') {
      throw const CommandException(
        'salvar_indisponivel',
        'O botão Salvar do editor está desabilitado. O texto foi preenchido; revise e salve manualmente.',
      );
    }
    if (clicked != 'ok') {
      throw const CommandException(
        'salvar_indisponivel',
        'Não encontrei o botão Salvar do editor. O texto foi preenchido; revise e salve manualmente.',
      );
    }
    try {
      final handle = await frame.waitForFunction(
        _editorSavedJs,
        args: [selector, root],
        timeout: timeout,
        polling: Polling.interval(const Duration(milliseconds: 250)),
      );
      await handle.dispose();
    } on TimeoutException {
      throw CommandException(
        'salvamento_nao_confirmado',
        'Cliquei em Salvar, mas o editor não confirmou a gravação em ${step.timeoutSeconds} s. Confira o documento antes de repetir.',
      );
    }
  }

  @override
  Future<void> capture(
    String directory,
    String name, {
    bool currentOnly = false,
  }) async {
    await Directory(directory).create(recursive: true);
    final pages = _recordPages.isEmpty ? [_page] : [..._recordPages];
    for (var i = 0; i < pages.length; i++) {
      final page = pages[i];
      if (currentOnly && !identical(page, _current)) continue;
      final file = i == 0 ? name : '${name}_aba${i + 1}';
      if (i == 0) {
        await _capturePage(page, directory, file);
        continue;
      }
      // Uma aba aberta pelo site pode ser fechada pela pessoa a qualquer
      // momento; isso não invalida as evidências das outras abas.
      try {
        if (!page.isClosed) await _capturePage(page, directory, file);
      } catch (_) {}
    }
  }

  Future<void> _capturePage(Page page, String directory, String name) async {
    await File(
      p.join(directory, '$name.html'),
    ).writeAsString(await page.content ?? '', encoding: utf8);
    await File(
      p.join(directory, '$name.url'),
    ).writeAsString(page.url ?? '', encoding: utf8);
    await File(
      p.join(directory, '$name.png'),
    ).writeAsBytes(await page.screenshot());
  }

  String _urlForLog(String value) {
    final uri = Uri.tryParse(value);
    return uri == null ? '' : '${uri.scheme}://${uri.host}${uri.path}';
  }

  void _listen(Page page) {
    final window = _recordPages.indexOf(page) + 1;
    _subscriptions.add(
      page.onRequest.listen((r) {
        if (_network.length < 5000) {
          _network.add({
            'type': 'request',
            'method': r.method,
            'url': _urlForLog(r.url),
            if (window > 1) 'aba': window,
          });
        }
      }),
    );
    _subscriptions.add(
      page.onResponse.listen((r) {
        if (_network.length < 5000) {
          _network.add({
            'type': 'response',
            'status': r.status,
            'url': _urlForLog(r.url),
            if (window > 1) 'aba': window,
          });
        }
      }),
    );
  }

  Future<void> _cancelSubscriptions() async {
    for (final subscription in _subscriptions) {
      await subscription.cancel();
    }
    _subscriptions.clear();
  }

  @override
  Future<void> startRecording() async {
    await _cancelSubscriptions();
    _network.clear();
    _recording = true;
    _listen(_page);
  }

  @override
  Future<void> stopRecording(String directory) async {
    await _cancelSubscriptions();
    _recording = false;
    await File(
      p.join(directory, 'rede.json'),
    ).writeAsString(const JsonEncoder.withIndent('  ').convert(_network));
    _network.clear();
  }
}

/// Encontra a raiz do CKEditor 5 a preencher. Com seletor, usa o elemento
/// indicado (ou a área editável que o contém). Sem seletor, usa a única área
/// `.ck-editor__editable[contenteditable="true"]` de nível superior — no
/// editor multi-root do SEI, só o corpo é editável. A raiz é a de mesmo
/// `id` do elemento ou a que o editor associa a esse elemento.
const _findEditorJs = r'''
const findEditor = (selector) => {
  const isTop = el => !el.parentElement || !el.parentElement.closest('.ck-editor__editable');
  const editorOf = el => {
    for (let n = el; n; n = n.parentElement) if (n.ckeditorInstance) return n.ckeditorInstance;
    return (window.infraEditor && window.infraEditor.editor) || null;
  };
  let el = null;
  if (selector) {
    const id = selector.startsWith('id=') ? selector.slice(3) : selector;
    el = document.getElementById(id);
    if (!el && !selector.startsWith('id=')) { try { el = document.querySelector(selector); } catch (e) { el = null; } }
    if (!el) return {wait: true};
    if (!el.classList.contains('ck-editor__editable')) {
      el = el.closest('.ck-editor__editable') || el.querySelector('.ck-editor__editable') || el;
    }
  } else {
    const all = [...document.querySelectorAll('.ck-editor__editable[contenteditable="true"]')].filter(isTop);
    if (all.length > 1) return {error: 'editor_ambiguo'};
    if (!all.length) return {wait: true};
    el = all[0];
  }
  const editor = editorOf(el);
  if (!editor || !editor.model || (editor.state && editor.state !== 'ready')) return {wait: true};
  const roots = [...editor.model.document.getRoots()];
  let root = roots.find(r => r.rootName === el.id);
  if (!root) root = roots.find(r => { try { return editor.ui.getEditableElement(r.rootName) === el; } catch (e) { return false; } });
  if (!root) return {wait: true};
  if (el.getAttribute('contenteditable') !== 'true') return {error: 'editor_somente_leitura'};
  return {editor, el, rootName: root.rootName};
};
''';

/// Clica no botão Salvar da página do editor (nunca em um botão que
/// assine). Retorna `ok`, `desabilitado` ou `ausente`.
const _clickEditorSaveJs = r'''(selector) => {
  const norm = v => (v || '').normalize('NFD').replace(/[̀-ͯ]/g, '').toLowerCase().replace(/\s+/g, ' ').trim();
  const label = b => norm([
    b.querySelector && b.querySelector('.ck-button__label') && b.querySelector('.ck-button__label').textContent,
    b.getAttribute('data-cke-tooltip-text'), b.getAttribute('aria-label'), b.title, b.value, b.innerText,
  ].find(v => v && v.trim()));
  const buttons = [...document.querySelectorAll('button, [role="button"], input[type="button"], input[type="submit"]')]
    .filter(b => /^salvar(\s|\(|$)/.test(label(b)) && !/assina/.test(label(b)));
  const button = buttons.find(b => b.getClientRects().length) || buttons[0];
  if (!button) return 'ausente';
  if (button.disabled || button.getAttribute('aria-disabled') === 'true' || button.classList.contains('ck-disabled')) return 'desabilitado';
  window.__gestorBotaoSalvar = button;
  button.click();
  return 'ok';
}''';

/// Gravação confirmada: o plugin Salvar do editor do SEI não está mais
/// salvando nem com alterações pendentes. Em outros editores, sem ações
/// pendentes e com o botão Salvar desabilitado (nada a salvar).
const _editorSavedJs =
    '(selector, rootName) => { $_findEditorJs const r = findEditor(selector); '
    r'''if (!r.editor || r.rootName !== rootName) return false;
  const plugins = r.editor.plugins;
  if (plugins.has('Salvar')) { const s = plugins.get('Salvar'); return !s.isSaving && !s.isDirty; }
  if (plugins.has('PendingActions') && plugins.get('PendingActions').hasAny) return false;
  const b = window.__gestorBotaoSalvar;
  return !b || !b.isConnected || b.disabled || b.getAttribute('aria-disabled') === 'true' || b.classList.contains('ck-disabled');
}''';
