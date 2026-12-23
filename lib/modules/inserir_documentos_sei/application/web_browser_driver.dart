import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:puppeteer/puppeteer.dart';

import 'package:gestor_ufu/modules/inserir_documentos_sei/domain/rich_text_check.dart';
import 'package:gestor_ufu/modules/inserir_documentos_sei/domain/web_process.dart';
import 'package:gestor_ufu/modules/inserir_documentos_sei/domain/web_recovery.dart';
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

  /// Ajuste da última etapa: o componente foi achado por outro caminho
  /// (outro quadro, nome visível). Devolvido uma única vez.
  WebStepFix? takeFix() => null;

  /// Privacy-limited DOM/accessibility observation. Never returns input
  /// values, document text, cookies, query strings or password fields.
  Future<Map<String, Object?>> recoveryObservation(WebStep step) async => {};

  Future<bool> verifyPostcondition(WebPostcondition post, String text) async {
    await perform(
      WebStep(
        id: 'verify_postcondition',
        action: text.isEmpty ? WebAction.wait : WebAction.waitText,
        selector: post.selector,
        framePath: post.framePath,
        timeoutSeconds: post.timeoutSeconds,
      ),
      text,
    );
    return true;
  }

  /// Observações da última etapa para o log da execução.
  List<String> takeNotes() => const [];

  /// A execução deixou de esperar a etapa em andamento (Parar ou navegador
  /// sem resposta): ela não pode mais agir no site (clicar, digitar, preencher)
  /// quando o componente aparecer depois.
  void abandon() {}

  /// Diagnóstico sem clicar: elementos que casam com [selector]/[target] em
  /// cada quadro da página aberta e, sem nenhum, os parecidos.
  Future<Map<String, Object?>> locate({
    String selector = '',
    String target = '',
    List<Object> framePath = const [],
    WebAction action = WebAction.click,
  }) => throw const CommandException(
    'indisponivel',
    'Este navegador não oferece diagnóstico.',
  );

  /// Salva o HTML da página e de cada quadro e a captura de tela atuais em
  /// [directory]; devolve os arquivos.
  Future<List<String>> capturePage(String directory) =>
      throw const CommandException(
        'indisponivel',
        'Este navegador não oferece captura.',
      );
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

  /// Último campo (com `id`) que recebeu texto por fill/type: um click com
  /// texto também procura na lista de sugestões dele.
  ({Frame frame, String id})? _typedField;

  /// Intervalo entre as teclas da ação Digitar, como uma pessoa digitando.
  static const typingDelay = Duration(milliseconds: 80);
  final _subscriptions = <StreamSubscription<Object?>>[];

  /// Abas cujos avisos do site já são respondidos ([_watchDialogs]).
  final _dialogWatched = Expando<bool>();

  /// Etapa em execução: decide a resposta às confirmações do site.
  WebStep? _activeStep;

  /// Ficha da etapa atual: trocada a cada etapa e por [abandon]. Uma etapa
  /// cuja ficha mudou para antes da próxima ação no site ([_alive]).
  Object _token = Object();

  /// Avisos do site respondidos e capturas que falharam desde a última
  /// [takeNotes] (não são apagados no início de cada etapa).
  final _eventNotes = <String>[];

  /// Mensagens dos avisos desta etapa e da anterior: vão para a mensagem de
  /// erro (um aviso de validação depois de Salvar explica a falha seguinte).
  var _stepDialogs = <String>[];
  var _previousDialogs = <String>[];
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
    // Janela fechada pela pessoa ou navegador encerrado: a conexão antiga não
    // responde mais (as chamadas ficariam esperando para sempre).
    if (page == null || page.isClosed || !page.browser.isConnected) {
      final safeId = process.id.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
      if (pageFactory != null) {
        page = await pageFactory!(process);
      } else {
        final browser = await BrowserService.open(
          profileDir: BrowserService.localProfile('AutomacaoWeb_$safeId'),
        );
        page = await _bounded<Page>(
          BrowserService.firstPage(browser),
          'abrir a primeira aba',
          limit: const Duration(seconds: 30),
        );
      }
      _pages[process.id] = page;
    }
    _watchDialogs(page);
    _current = page;
    _origin = page;
    _recordPages
      ..clear()
      ..add(page);
    if (page.url == null || page.url == 'about:blank') {
      await navigate(process.url);
    }
    await _bounded(page.bringToFront(), 'trazer a aba para frente');
  }

  /// Chamada ao navegador que não pode deixar a execução esperando para
  /// sempre (abrir aba, trazer para frente, capturas). Sem resposta em
  /// [limit]: `navegador_sem_resposta`.
  static Future<T> _bounded<T>(
    Future<T> future,
    String what, {
    Duration limit = const Duration(seconds: 15),
  }) => future.timeout(
    limit,
    onTimeout: () => throw CommandException(
      'navegador_sem_resposta',
      'O navegador não respondeu em ${limit.inSeconds} s ($what). Confira se a janela do navegador do processo está aberta e se o site não mostra um aviso esperando resposta.',
    ),
  );

  /// Avisos do site (alert, confirm, prompt, beforeunload) ficam abertos até
  /// alguém responder e, enquanto isso, a aba não executa nada: cliques,
  /// leituras e capturas esperariam para sempre. Cada aba usada pela
  /// automação passa a ter os avisos respondidos na hora ([_answerDialog]).
  void _watchDialogs(Page page) {
    if (_dialogWatched[page] == true) return;
    _dialogWatched[page] = true;
    page.onDialog.listen(_answerDialog);
  }

  /// Aviso (alert): OK. Sair da página (beforeunload): Sair. Confirmação
  /// (confirm/prompt): OK só se a etapa em execução pede
  /// ([WebStep.acceptDialog]); senão Cancelar, que não altera nada no site.
  /// A resposta vai para o log e, se a etapa falhar, para a mensagem de erro.
  Future<void> _answerDialog(Dialog dialog) async {
    final message = (dialog.message ?? '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    final step = _activeStep;
    final (accept, note) = switch (dialog.type) {
      DialogType.alert => (
        true,
        'o site mostrou o aviso "$message" (fechei com OK)',
      ),
      DialogType.beforeunload => (
        true,
        'o site perguntou se pode sair da página (respondi Sair)',
      ),
      _ when step?.acceptDialog ?? false => (
        true,
        'o site pediu confirmação "$message" (respondi OK, como a etapa pede)',
      ),
      _ => (
        false,
        'o site pediu confirmação "$message" e respondi Cancelar; para responder OK, marque "Aceitar confirmação do site" na etapa',
      ),
    };
    _eventNotes.add(note);
    if (message.isNotEmpty) _stepDialogs.add(message);
    try {
      if (accept) {
        await dialog.accept();
      } else {
        await dialog.dismiss();
      }
    } catch (_) {
      // Já respondido (por exemplo, pela pessoa ou por outra conexão).
    }
  }

  @override
  Future<void> beginRecord() async {
    final origin = _origin ?? _page;
    _current = origin;
    // Eventos de mouse e teclado podem ser descartados numa aba em segundo
    // plano. Cada registro começa na aba efetivamente ativa do navegador.
    await _bounded(origin.bringToFront(), 'ativar a aba do registro');
    _typedField = null;
    _stepDialogs = [];
    _previousDialogs = [];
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
      await _bounded(origin.bringToFront(), 'voltar à aba original');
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
        await _bounded(origin.bringToFront(), 'voltar à aba original');
        return true;
      case 'nova':
        final page = await _waitNewPage(timeout);
        _watchDialogs(page);
        _current = page;
        _recordPages.add(page);
        if (_recording) _listen(page);
        await _bounded(page.bringToFront(), 'trazer a nova aba para frente');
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
    final token = _token;
    final watch = Stopwatch()..start();
    while (true) {
      _alive(token);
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
        final page = await _bounded(target.page, 'conectar à nova aba');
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

  /// id (ou name) do iframe de cada quadro, lido de dentro dele.
  final _frameNames = Expando<String>();

  /// Ajuste e observações da última etapa ([takeFix], [takeNotes]).
  WebStepFix? _fix;
  final _notes = <String>[];

  /// Última busca sem resultado: vai para `erro_candidatos.json`.
  Map<String, Object?>? _lastFailure;

  @override
  WebStepFix? takeFix() {
    final fix = _fix;
    _fix = null;
    return fix;
  }

  @override
  List<String> takeNotes() {
    final notes = [..._notes, ..._eventNotes];
    _notes.clear();
    _eventNotes.clear();
    return notes;
  }

  /// id/name do iframe de [frame] ('' na página principal ou sem nome).
  Future<String> _frameName(Frame frame) async {
    if (frame.parentFrame == null) return '';
    final cached = _frameNames[frame];
    if (cached != null) return cached;
    try {
      final name = await frame
          .evaluate<String>(_frameNameJs)
          .timeout(const Duration(seconds: 2));
      _frameNames[frame] = name;
      return name;
    } catch (_) {
      // Quadro carregando: tenta de novo na próxima vez.
      return frame.name ?? '';
    }
  }

  /// Caminho até [frame]: o id/name de cada iframe ou, sem nome, o índice.
  Future<List<Object>> _pathFor(Frame frame) async {
    final path = <Object>[];
    var current = frame;
    while (current.parentFrame != null) {
      final parent = current.parentFrame!;
      final name = await _frameName(current);
      path.insert(
        0,
        name.isNotEmpty ? name : parent.childFrames.indexOf(current),
      );
      current = parent;
    }
    return path;
  }

  /// Quadro de [path] neste momento. Nunca é guardado: sites como o SEI
  /// recriam os quadros depois de salvar. Nomes são procurados entre os
  /// filhos e, se não estiverem ali, em qualquer nível; índices são o formato
  /// antigo. `null`: o quadro ainda não existe.
  Future<Frame?> _resolvePath(List<Object> path) async {
    var frame = _page.mainFrame;
    for (final part in path) {
      final children = frame.childFrames.where((f) => !f.isDetached).toList();
      Frame? next;
      if (part is int) {
        next = part < children.length ? children[part] : null;
      } else {
        for (final child in children) {
          if (await _frameName(child) == part) {
            next = child;
            break;
          }
        }
        if (next == null) {
          for (final other in _page.frames) {
            if (other.parentFrame != null &&
                !other.isDetached &&
                await _frameName(other) == part) {
              next = other;
              break;
            }
          }
        }
      }
      if (next == null) return null;
      frame = next;
    }
    return frame;
  }

  @override
  Future<PickedWebElement> pick(bool Function() cancelled) async {
    final script = await rootBundle.loadString(
      'assets/web_automation/picker.js',
    );
    final armed = <Frame>{};
    final deadline = DateTime.now().add(const Duration(seconds: 90));
    await _bounded(_page.bringToFront(), 'trazer a aba para frente');
    try {
      while (DateTime.now().isBefore(deadline) && !cancelled()) {
        for (final frame in _page.frames) {
          try {
            if (armed.add(frame)) {
              await frame.evaluate(script).timeout(const Duration(seconds: 3));
            }
            final value = await frame
                .evaluate<Map?>(
                  '() => window.__gestorWebPicker?.result || null',
                )
                .timeout(const Duration(seconds: 3));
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
              target: value['target'] as String? ?? '',
              framePath: await _pathFor(frame),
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
          await frame
              .evaluate('() => window.__gestorWebPicker?.cleanup()')
              .timeout(const Duration(seconds: 3));
        } catch (_) {}
      }
    }
  }

  /// Quadro da etapa (editor de texto, tecla sem componente). Quadros
  /// internos carregam depois da página: aguarda até o tempo limite.
  Future<Frame> _frame(WebStep step, Duration timeout) async {
    final token = _token;
    final watch = Stopwatch()..start();
    while (true) {
      _alive(token);
      final frame = await _resolvePath(step.framePath);
      if (frame != null) return frame;
      if (watch.elapsed >= timeout) {
        throw CommandException(
          'quadro_ausente',
          'O quadro ${framePathLabel(step.framePath)} não apareceu nesta página em ${timeout.inSeconds} s.',
        );
      }
      await Future<void>.delayed(const Duration(milliseconds: 150));
    }
  }

  /// Clique de verdade (mouse) no elemento; sem área clicável (coberto ou
  /// de tamanho zero), clique pelo DOM.
  Future<void> _click(Frame frame, ElementHandle element) async {
    final beforeUrl = frame.url;
    final link =
        await element.evaluate<Map>(r'''el => {
      const a = el.closest('a[href]');
      return a ? {href: a.href, rawHref: (a.getAttribute('href') || '').trim(), target: (a.target || '').trim().toLowerCase()} : {};
    }''') ??
        {};
    final href = '${link['href'] ?? ''}';
    final rawHref = '${link['rawHref'] ?? ''}';
    final target = '${link['target'] ?? ''}';
    await _actAndSettle(frame, () async {
      try {
        await element.click();
      } catch (error) {
        final message = '$error';
        if (!message.contains('not visible') &&
            !message.contains('HTMLElement') &&
            !message.contains('clickable point')) {
          rethrow;
        }
        await element.evaluate('el => el.click()');
      }
    });
    // Alguns sites (incluindo o menu lateral do SEI) expõem links comuns,
    // mas a ação sintética pode não disparar a navegação. Se o clique deixou
    // a aba principal exatamente na URL anterior, segue o href real do link.
    final uri = Uri.tryParse(href);
    final sameTab = target.isEmpty || target == '_self';
    if (identical(frame, _page.mainFrame) &&
        rawHref.isNotEmpty &&
        !rawHref.startsWith('#') &&
        sameTab &&
        beforeUrl.isNotEmpty &&
        frame.url == beforeUrl &&
        href != beforeUrl &&
        uri != null &&
        (uri.scheme == 'http' || uri.scheme == 'https')) {
      await _bounded(
        _page.goto(
          uri.toString(),
          wait: Until.domContentLoaded,
          timeout: const Duration(seconds: 20),
        ),
        'seguir o destino do link',
        limit: const Duration(seconds: 22),
      );
      _notes.add('navegação concluída pelo destino do link');
    }
  }

  /// Executa [action] (clique ou tecla) uma única vez e dá tempo para uma
  /// navegação que ela dispare. Se algum quadro navegou ou foi recriado (o
  /// SEI recarrega a árvore e a visualização depois de Salvar), aguarda os
  /// quadros terminarem de carregar antes da próxima etapa. Somente essas
  /// esperas são tolerantes a falhas.
  Future<void> _actAndSettle(
    Frame frame,
    Future<void> Function() action,
  ) async {
    var changed = false;
    final subscriptions = [
      _page.onFrameNavigated.listen((_) => changed = true),
      _page.onFrameAttached.listen((_) => changed = true),
    ];
    try {
      final navigation = frame
          .waitForNavigation(
            timeout: const Duration(seconds: 2),
            wait: Until.domContentLoaded,
          )
          .then<void>((_) {})
          .catchError((_) {});
      await action();
      await Future.any<void>([
        navigation,
        Future<void>.delayed(const Duration(milliseconds: 450)),
      ]);
      if (changed) await _waitFramesLoaded(const Duration(seconds: 10));
    } finally {
      for (final subscription in subscriptions) {
        await subscription.cancel();
      }
    }
  }

  /// Aguarda (até [max]) nenhum quadro estar com o documento carregando.
  Future<void> _waitFramesLoaded(Duration max) async {
    final watch = Stopwatch()..start();
    while (watch.elapsed < max) {
      var loading = false;
      for (final frame in _page.frames.where((f) => !f.isDetached)) {
        try {
          final state = await frame
              .evaluate<String>('() => document.readyState')
              .timeout(const Duration(seconds: 1));
          if (state == 'loading') loading = true;
        } on TimeoutException {
          loading = true;
        } catch (_) {
          // Quadro trocando de documento: conferido na próxima volta.
        }
        if (loading) break;
      }
      if (!loading) return;
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }
  }

  /// Digita [value] tecla a tecla, com eventos reais de teclado (keydown,
  /// keypress, input e keyup) e [typingDelay] entre as teclas. Campos de
  /// busca com sugestões (como o autocompletar do SEI) só consultam o
  /// servidor nesses eventos. O conteúdo anterior é selecionado e apagado
  /// com Backspace, como faria uma pessoa.
  Future<void> _type(ElementHandle element, String value) async {
    final hadText = await element.evaluate<bool>(r'''el => {
      el.focus();
      if (el.isContentEditable) {
        const range = document.createRange();
        range.selectNodeContents(el);
        const selection = getSelection();
        selection.removeAllRanges();
        selection.addRange(range);
        return (el.textContent || '').length > 0;
      }
      if (!(el instanceof HTMLInputElement || el instanceof HTMLTextAreaElement)) {
        throw new Error('O componente não é um campo de texto.');
      }
      el.select();
      return el.value.length > 0;
    }''');
    final token = _token;
    final keyboard = _page.keyboard;
    if (hadText == true) await keyboard.press(Key.backspace);
    for (final rune in value.runes) {
      _alive(token);
      final char = String.fromCharCode(rune);
      if (rune < 0x80) {
        await keyboard.type(char);
      } else {
        // Letras acentuadas não têm tecla própria no teclado americano do
        // puppeteer (que só inseriria o texto, sem keydown/keyup).
        final input = _page.devTools.input;
        await input.dispatchKeyEvent(
          'keyDown',
          key: char,
          text: char,
          unmodifiedText: char,
        );
        await input.dispatchKeyEvent('keyUp', key: char);
      }
      await Future<void>.delayed(typingDelay);
    }
  }

  Future<void> _checkTyped(ElementHandle element, String value) async {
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
  }

  Future<void> _rememberTypedField(Frame frame, ElementHandle element) async {
    final id = await element.evaluate<String>('el => el.id || ""') ?? '';
    _typedField = id.isEmpty ? null : (frame: frame, id: id);
  }

  /// Pressiona a tecla [name] (de [webKeys]) no componente da etapa ou, sem
  /// seletor, no que estiver em foco.
  Future<void> _pressKey(Frame frame, ElementHandle? element, String name) {
    final key =
        _keys[webKeyName(name)] ??
        (throw CommandException(
          'tecla_invalida',
          'Tecla "$name" não reconhecida.',
        ));
    return _actAndSettle(
      frame,
      element == null
          ? () => _page.keyboard.press(key)
          : () => element.press(key),
    );
  }

  static String _need(WebAction action) => switch (action) {
    WebAction.fill || WebAction.type => 'fill',
    WebAction.select => 'select',
    WebAction.check || WebAction.uncheck => 'check',
    WebAction.click => 'click',
    WebAction.key => 'key',
    WebAction.upload => 'upload',
    WebAction.waitText => 'text',
    _ => 'show',
  };

  /// Procura em [frame] pelo seletor e/ou pelo nome visível ([_locateJs]).
  /// `null`: o quadro está trocando de documento ou foi removido.
  Future<({Map<String, Object?> meta, _Found? found})?> _probe(
    Frame frame, {
    required String selector,
    required String target,
    required String need,
    required bool preferred,
    String text = '',
    String exact = '',
    String fieldId = '',
    bool ignoreBusy = false,
  }) async {
    JsHandle? handle;
    try {
      handle = await frame
          .evaluateHandle(
            _locateJs,
            args: [
              selector,
              target,
              need,
              text,
              exact,
              fieldId,
              ignoreBusy,
              false,
            ],
          )
          .timeout(const Duration(seconds: 3));
      final meta = Map<String, Object?>.from(
        await handle.propertyValue<Map>('meta'),
      );
      final element = (await handle.property('el')).asElement;
      if (element == null) return (meta: meta, found: null);
      return (
        meta: meta,
        found: _Found(
          frame,
          element,
          (await handle.property('alt')).asElement,
          (await handle.property('label')).asElement,
          meta,
          preferred: preferred,
        ),
      );
    } catch (_) {
      return null;
    } finally {
      try {
        await handle?.dispose();
      } catch (_) {}
    }
  }

  /// Localizador usado por todas as ações que procuram um componente.
  ///
  /// A cada tentativa (a cada 250 ms, até o tempo limite) os quadros são
  /// resolvidos de novo, porque o site pode recriá-los. Primeiro só o quadro
  /// da etapa (framePath, por nome ou índice); passado um tempo de
  /// tolerância, ou se esse quadro não existe, todos os quadros da página,
  /// inclusive os aninhados. Em cada quadro: elementos do seletor que também
  /// têm o nome visível ([WebStep.target]); senão o seletor; senão o nome.
  /// Quadros carregando e telas de "Aguarde" são esperados (até 60% do
  /// tempo). Elemento oculto num clique ou marcação usa o rótulo ou o
  /// ancestral clicável visível.
  Future<_Found> _locate(
    WebStep step, {
    required Duration timeout,
    String text = '',
    String exact = '',
  }) async {
    final selector = step.selector.trim();
    final need = _need(step.action);
    final typed = exact.isEmpty ? null : _typedField;
    final grace = Duration(
      milliseconds: (timeout.inMilliseconds * 0.4).clamp(1500, 8000).round(),
    );
    final token = _token;
    final watch = Stopwatch()..start();
    var invalid = false;
    while (true) {
      _alive(token);
      final elapsed = watch.elapsed;
      final ignoreBusy = elapsed > timeout * 0.6;
      // A tela de "Aguarde" da página cobre também os quadros internos.
      if (!ignoreBusy && await _busy(_page.mainFrame)) {
        await Future<void>.delayed(const Duration(milliseconds: 250));
        continue;
      }
      final preferred = await _resolvePath(step.framePath);
      final frames = [
        ?preferred,
        if (preferred == null || elapsed >= grace)
          for (final frame in _page.frames)
            if (!frame.isDetached && !identical(frame, preferred)) frame,
      ];
      for (final frame in frames) {
        final probe = await _probe(
          frame,
          selector: selector,
          target: step.target,
          need: need,
          preferred: identical(frame, preferred),
          text: text,
          exact: exact,
          fieldId: typed != null && identical(typed.frame, frame)
              ? typed.id
              : '',
          ignoreBusy: ignoreBusy,
        );
        if (probe == null) continue;
        if (probe.meta['invalid'] == true) invalid = true;
        if (probe.found != null) return probe.found!;
        // Tela de "Aguarde" no quadro da etapa: espera ela sumir antes de
        // procurar nos outros. Em outro quadro, só aquele fica para depois.
        if (probe.meta['busy'] == true && identical(frame, preferred)) break;
      }
      if (invalid && step.target.isEmpty) {
        throw CommandException(
          'seletor_invalido',
          'O seletor "$selector" não é um seletor CSS válido.',
        );
      }
      if (watch.elapsed >= timeout) {
        throw await _notFound(step, need, text: text, exact: exact);
      }
      await Future<void>.delayed(const Duration(milliseconds: 250));
    }
  }

  /// Uma tela de "Aguarde" cobre [frame] ([_busyJs]).
  Future<bool> _busy(Frame frame) async {
    try {
      return await frame
              .evaluate<bool>(_busyCheckJs)
              .timeout(const Duration(seconds: 2)) ==
          true;
    } catch (_) {
      return false;
    }
  }

  /// Registra como o componente foi achado. Achado em outro quadro ou só
  /// pelo nome visível: gera o ajuste da etapa ([takeFix]).
  Future<void> _report(WebStep step, _Found found) async {
    final meta = found.meta;
    final path = await _pathFor(found.frame);
    final where = path.isEmpty
        ? 'na página principal'
        : 'no quadro ${framePathLabel(path)}';
    final byTarget = meta['how'] == 'target';
    final diverged = meta['diverged'] == true;
    if (byTarget) {
      _notes.add(
        'localizado por target "${step.target}" $where${step.selector.isEmpty
            ? ''
            : diverged
            ? ' (o seletor apontava para outro elemento)'
            : ' (o seletor não achou o componente)'}',
      );
    }
    if (!found.preferred && !byTarget) {
      _notes.add('componente achado em outro quadro: $where');
    }
    final via = '${meta['via'] ?? ''}';
    if (via.isNotEmpty) {
      _notes.add('o componente está oculto: cliquei no $via dele');
    }
    final selectorFailed = byTarget && step.selector.isNotEmpty;
    if (!found.preferred || selectorFailed) {
      _fix = WebStepFix(
        selector: selectorFailed ? '${meta['selector']}' : step.selector,
        framePath: path,
        reason: [
          if (selectorFailed)
            diverged
                ? 'o seletor "${step.selector}" apontava para outro elemento; achado pelo nome "${step.target}"'
                : 'o seletor "${step.selector}" não achou o componente; achado pelo nome "${step.target}"',
          if (!found.preferred)
            '${step.framePath.isEmpty ? 'a página principal' : 'o quadro ${framePathLabel(step.framePath)}'} não tinha o componente; achado $where',
        ].join('; '),
        at: DateTime.now().toIso8601String(),
      );
    }
  }

  /// Elementos parecidos com [wanted]/[selector] em todos os quadros.
  Future<List<Map<String, Object?>>> _candidates(
    String selector,
    String wanted,
  ) async {
    final candidates = <Map<String, Object?>>[];
    for (final frame in _page.frames.where((f) => !f.isDetached)) {
      try {
        final list = await frame
            .evaluate<List>(_candidatesJs, args: [selector, wanted])
            .timeout(const Duration(seconds: 3));
        final path = await _pathFor(frame);
        for (final item in list) {
          candidates.add({
            ...Map<String, Object?>.from(item as Map),
            'framePath': path,
            'quadro': path.isEmpty ? 'página' : framePathLabel(path),
          });
        }
      } catch (_) {}
    }
    candidates.sort((a, b) => (b['score'] as num).compareTo(a['score'] as num));
    return candidates.take(25).toList();
  }

  Future<CommandException> _notFound(
    WebStep step,
    String need, {
    String text = '',
    String exact = '',
  }) async {
    final selector = step.selector.trim();
    final candidates = await _candidates(
      selector,
      exact.isNotEmpty ? exact : step.target,
    );
    _lastFailure = {
      'etapa': step.toJson(),
      'selector': selector,
      'target': step.target,
      if (text.isNotEmpty) 'texto': text,
      if (exact.isNotEmpty) 'textoExato': exact,
      'candidatos': candidates,
    };
    final similar = candidates
        .take(3)
        .map(
          (c) =>
              '"${c['name']}" (${c['selector']}${(c['framePath'] as List).isEmpty ? '' : ' no quadro ${c['quadro']}'})',
        )
        .join('; ');
    final what = [
      if (selector.isNotEmpty) 'seletor "$selector"',
      if (step.target.isNotEmpty) 'nome "${step.target}"',
    ].join(' e ');
    final seconds = step.timeoutSeconds;
    final typed = _typedField;
    final message = exact.isNotEmpty
        ? 'Não encontrei em $seconds s um elemento visível com o texto exato "$exact"${typed == null ? '' : ' (procurei também nas sugestões do campo ${typed.id})'}. Se a lista vem de uma busca do site, digite antes o termo com a ação "${WebAction.type.label}".'
        : need == 'text'
        ? 'O texto "$text" não apareceu em $seconds s ($what) em nenhum quadro da página.'
        : 'Não encontrei o componente ($what) em nenhum quadro da página em $seconds s.';
    return CommandException(
      'elemento_ausente',
      '$message${similar.isEmpty ? '' : ' Parecidos: $similar.'} A pasta do registro guarda o HTML de cada quadro (erro_frame_*.html) e os candidatos (erro_candidatos.json).',
    );
  }

  /// Marca ou desmarca e confere: se o estado não mudar, tenta o rótulo.
  Future<void> _setChecked(_Found found, bool want) async {
    Future<bool?> state() async {
      try {
        return await found.element.evaluate<bool>(
          'el => el.checked ?? (el.getAttribute("aria-checked") === "true")',
        );
      } catch (_) {
        return null; // A página mudou depois do clique.
      }
    }

    if (await state() == want) return;
    await _click(found.frame, found.substitute ?? found.element);
    var now = await state();
    if (now == null || now == want) return;
    if (found.label != null) {
      _notes.add('a marcação não mudou com o clique: cliquei no rótulo');
      await _click(found.frame, found.label!);
      now = await state();
      if (now == null || now == want) return;
    }
    throw CommandException(
      'marcacao_nao_aplicada',
      want
          ? 'Cliquei, mas o componente não ficou marcado.'
          : 'Cliquei, mas o componente continua marcado.',
    );
  }

  @override
  Future<Map<String, Object?>> locate({
    String selector = '',
    String target = '',
    List<Object> framePath = const [],
    WebAction action = WebAction.click,
  }) async {
    final need = _need(action);
    final preferred = await _resolvePath(framePath);
    final found = <Map<String, Object?>>[];
    for (final frame in _page.frames.where((f) => !f.isDetached)) {
      try {
        final list = await frame
            .evaluate<List>(
              _locateJs,
              args: [
                selector.trim(),
                target.trim(),
                need,
                '',
                '',
                '',
                true,
                true,
              ],
            )
            .timeout(const Duration(seconds: 5));
        final path = await _pathFor(frame);
        for (final item in list) {
          found.add({
            ...Map<String, Object?>.from(item as Map),
            'framePath': path,
            'quadro': path.isEmpty ? 'página' : framePathLabel(path),
            'quadroDaEtapa': identical(frame, preferred),
          });
        }
      } catch (_) {}
    }
    return {
      'url': _page.url,
      'frames': [
        for (final frame in _page.frames.where((f) => !f.isDetached))
          {'framePath': await _pathFor(frame), 'url': frame.url},
      ],
      'framePathFound': preferred != null,
      'found': found,
      if (found.isEmpty)
        'candidates': await _candidates(selector.trim(), target.trim()),
    };
  }

  @override
  Future<List<String>> capturePage(String directory) async {
    await Directory(directory).create(recursive: true);
    await _capturePage(_page, directory, 'pagina', frames: true);
    return [
      for (final entry in Directory(directory).listSync())
        if (entry is File) entry.path,
    ]..sort();
  }

  @override
  Future<Map<String, Object?>> recoveryObservation(WebStep step) async {
    final candidates = <Map<String, Object?>>[];
    var authentication = false;
    for (final frame in _page.frames.where((f) => !f.isDetached)) {
      final data = await frame
          .evaluate<Map>(_recoveryObservationJs, args: [step.target])
          .timeout(const Duration(seconds: 3));
      authentication |= data['authentication'] == true;
      final path = await _pathFor(frame);
      for (final item in data['candidates'] as List? ?? []) {
        candidates.add({
          ...Map<String, Object?>.from(item as Map),
          'framePath': path,
        });
      }
    }
    final uri = Uri.parse(_page.url ?? 'about:blank');
    return {
      'url': uri
          .replace(
            userInfo: '',
            queryParameters: {'acao': ?uri.queryParameters['acao']},
            fragment: '',
          )
          .toString(),
      'authentication': authentication,
      'candidates': candidates.take(60).toList(),
    };
  }

  @override
  Future<bool> verifyPostcondition(WebPostcondition post, String text) async {
    final token = _token;
    final deadline = DateTime.now().add(Duration(seconds: post.timeoutSeconds));
    do {
      _alive(token);
      final frame = await _resolvePath(post.framePath);
      if (frame != null) {
        final valid = await frame.evaluate<bool>(
          '(selector, text) => {'
          '$_helpersJs'
          r'''
          const items = [...document.querySelectorAll(selector)];
          return items.length === 1 && shown(items[0]) &&
            (!text || collapse(items[0].innerText || '').includes(collapse(text)));
        }''',
          args: [post.selector, text],
        );
        if (valid) return true;
      }
      await Future<void>.delayed(const Duration(milliseconds: 200));
    } while (DateTime.now().isBefore(deadline));
    return false;
  }

  @override
  void abandon() => _token = Object();

  /// A etapa dona de [token] ainda vale; senão `cancelado` (foi abandonada
  /// ou outra etapa começou).
  void _alive(Object token) {
    if (!identical(token, _token)) {
      throw const CommandException(
        'cancelado',
        'Etapa abandonada: a execução foi interrompida.',
      );
    }
  }

  @override
  Future<String?> perform(WebStep step, String value) async {
    _token = Object();
    _activeStep = step;
    _previousDialogs = _stepDialogs;
    _stepDialogs = [];
    try {
      return await _perform(step, value);
    } on CommandException catch (error) {
      final shown = {..._previousDialogs, ..._stepDialogs};
      if (shown.isEmpty) rethrow;
      throw CommandException(
        error.code,
        '${error.message} O site mostrou: ${shown.map((m) => '"$m"').join('; ')}.',
      );
    } finally {
      _activeStep = null;
    }
  }

  Future<String?> _perform(WebStep step, String value) async {
    _fix = null;
    _notes.clear();
    _lastFailure = null;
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
    if (step.action == WebAction.saveEditor) {
      await _saveEditorStep(step, timeout);
      return null;
    }
    if (step.action == WebAction.key &&
        step.selector.trim().isEmpty &&
        step.target.isEmpty) {
      final token = _token;
      final frame = await _frame(step, timeout);
      _alive(token);
      await _pressKey(frame, null, value);
      return null;
    }
    // Clique com texto: o elemento com aquele texto exato, inclusive na
    // lista de sugestões do último campo digitado.
    final exact = step.action == WebAction.click && value.trim().isNotEmpty
        ? value
        : '';
    final token = _token;
    final found = await _locate(
      step,
      timeout: timeout,
      text: step.action == WebAction.waitText ? value : '',
      exact: exact,
    );
    try {
      _alive(token);
      await _report(step, found);
      final frame = found.frame;
      final element = found.element;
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
          await _checkTyped(element, value);
          await _rememberTypedField(frame, element);
        case WebAction.type:
          await _type(element, value);
          await _checkTyped(element, value);
          await _rememberTypedField(frame, element);
        case WebAction.key:
          await _pressKey(frame, element, value);
        case WebAction.click:
          await _click(frame, found.substitute ?? element);
        case WebAction.select:
          final option = await element.evaluate<String?>(
            '(el, value) => [...(el.options || [])].find(o => o.value === value || o.text.trim() === value)?.value ?? null',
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
          await _setChecked(found, step.action == WebAction.check);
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
        case WebAction.waitText:
        case WebAction.navigate:
        case WebAction.pause:
        case WebAction.fillEditor:
        case WebAction.saveEditor:
          break;
      }
    } finally {
      await found.dispose();
    }
    return null;
  }

  /// Substitui o conteúdo de uma raiz do CKEditor 5 por [html], confere o
  /// que o editor guardou e, com [WebStep.save], clica em Salvar. Nunca
  /// aciona assinatura.
  Future<void> _fillEditor(WebStep step, String html, Duration timeout) async {
    final token = _token;
    final frame = await _frame(step, timeout);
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
    _alive(token);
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
    _alive(token);
    if (step.save) await _saveEditor(frame, selector, root, step, timeout);
  }

  /// Ação "Salvar editor": clica em Salvar do editor (nunca em Assinar) e
  /// aguarda a confirmação. Sem alterações pendentes (já salvo), não há o que
  /// salvar e a etapa conclui; assim retomar a partir dela é seguro.
  Future<void> _saveEditorStep(WebStep step, Duration timeout) async {
    final token = _token;
    final frame = await _frame(step, timeout);
    final selector = step.selector.trim();
    final String state;
    try {
      final handle = await frame.waitForFunction(
        '(selector) => { $_findEditorJs const r = findEditor(selector); '
        'if (r.wait) return false; if (r.error) return r.error; '
        'const s = r.editor.plugins.has("Salvar") ? r.editor.plugins.get("Salvar") : null; '
        'return (s && !s.isDirty && !s.isSaving ? "salvo:" : "ok:") + r.rootName; }',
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
        'Há mais de uma área editável na página. Informe na etapa o seletor da raiz a salvar.',
      );
    }
    if (state == 'editor_somente_leitura') {
      throw const CommandException(
        'editor_somente_leitura',
        'A raiz escolhida do editor não é editável. Selecione a área do corpo do documento.',
      );
    }
    _alive(token);
    if (state.startsWith('salvo:')) {
      _notes.add('o editor não tinha alterações: nada a salvar');
      return;
    }
    await _saveEditor(frame, selector, state.substring(3), step, timeout);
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
      // No erro, também o HTML de cada quadro: o da página não mostra o
      // conteúdo dos iframes.
      final frames = name == 'erro';
      if (i == 0) {
        await _capturePage(page, directory, file, frames: frames);
        continue;
      }
      // Uma aba aberta pelo site pode ser fechada pela pessoa a qualquer
      // momento; isso não invalida as evidências das outras abas.
      try {
        if (!page.isClosed) {
          await _capturePage(page, directory, file, frames: frames);
        }
      } catch (_) {}
    }
    final failure = _lastFailure;
    if (name == 'erro' && failure != null) {
      _lastFailure = null;
      await File(
        p.join(directory, 'erro_candidatos.json'),
      ).writeAsString(const JsonEncoder.withIndent('  ').convert(failure));
    }
  }

  /// HTML, endereço e imagem de [page]. É evidência, não etapa: cada parte
  /// tem tempo limite e uma falha (aba sem resposta, janela minimizada) só
  /// fica anotada, sem interromper o registro.
  Future<void> _capturePage(
    Page page,
    String directory,
    String name, {
    bool frames = false,
  }) async {
    // A text-type password such as SEI #pwdSenha must be protected too.
    // Inspect only structural attributes; never read a credential's value.
    for (final frame in page.frames.where((f) => !f.isDetached)) {
      final credentials = await frame
          .evaluate<bool>(r'''() =>
        [...document.querySelectorAll('input')].some(e => e.type === 'password' ||
          /senha|password|passwd|pwd|token|secret/i.test(e.id + ' ' + e.name))
      ''')
          .timeout(const Duration(seconds: 3));
      if (credentials) {
        _eventNotes.add('captura omitida: formulário com credenciais');
        return;
      }
    }
    await File(
      p.join(directory, '$name.url'),
    ).writeAsString(page.url ?? '', encoding: utf8);
    try {
      String? html;
      try {
        html = await _bounded(
          page.content,
          'ler o HTML da página',
          limit: const Duration(seconds: 8),
        );
      } catch (_) {
        // A página pode estar trocando de documento (redirecionamento logo
        // depois de abrir): uma segunda leitura usa o documento novo.
        await Future<void>.delayed(const Duration(milliseconds: 500));
        html = await _bounded(
          page.content,
          'ler o HTML da página',
          limit: const Duration(seconds: 8),
        );
      }
      await File(
        p.join(directory, '$name.html'),
      ).writeAsString(html ?? '', encoding: utf8);
    } catch (error) {
      _eventNotes.add('captura $name: HTML indisponível ($error)');
    }
    try {
      final png = await _bounded(
        page.screenshot(),
        'capturar a tela',
        limit: const Duration(seconds: 20),
      );
      await File(p.join(directory, '$name.png')).writeAsBytes(png);
    } catch (error) {
      _eventNotes.add('captura $name: imagem indisponível ($error)');
    }
    if (!frames) return;
    for (final frame in page.frames) {
      if (frame.parentFrame == null || frame.isDetached) continue;
      try {
        final label = (await _pathFor(frame))
            .map((part) => part is int ? 'quadro${part + 1}' : '$part')
            .join('_')
            .replaceAll(RegExp(r'[^\w.-]'), '_');
        final html = await frame.content.timeout(const Duration(seconds: 5));
        await File(
          p.join(directory, '${name}_frame_$label.html'),
        ).writeAsString(html ?? '', encoding: utf8);
      } catch (_) {}
    }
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

const _recoveryObservationJs =
    '(wanted) => {'
    '$_helpersJs'
    r'''
  const secret = /senha|password|passwd|pwd|captcha|token|secret|credential/i;
  const controls = [...document.querySelectorAll('button,a,input,textarea,select,[role="button"],[role="status"],[role="alert"],output')];
  const authentication = controls.some(el => shown(el) && (el.type === 'password' || secret.test(el.id + ' ' + el.name)));
  const candidates = [];
  for (const el of controls) {
    if (el.type === 'password' || secret.test(el.id + ' ' + (el.name || ''))) continue;
    const tag = el.tagName.toLowerCase();
    // Input values (even text-type passwords) and arbitrary surrounding text
    // are never part of a diagnostic. Labels/names are enough for recovery.
    const label = el.labels?.[0]?.innerText || '';
    const name = collapse(el.getAttribute('aria-label') || el.getAttribute('title') || label ||
      (['button','a'].includes(tag) ? el.innerText : el.getAttribute('placeholder')) || '').slice(0,100);
    if (secret.test(name)) continue;
    const selector = cssFor(el);
    let unique = false;
    try { unique = document.querySelectorAll(selector).length === 1; } catch (_) {}
    const visible = shown(el) || (['checkbox','radio'].includes(el.type) && el.labels?.length && shown(el.labels[0]));
    if (!visible || el.disabled || el.getAttribute('aria-disabled') === 'true') continue;
    const form = el.closest('form');
    const tokens = fold(wanted).split(/\W+/).filter(x=>x.length>2);
    const score = tokens.filter(x=>fold(name).includes(x)).length;
    candidates.push({selector, name, tag, type: el.type || '', role: el.getAttribute('role') || '',
      form: form?.id || form?.getAttribute('name') || '', visible: true, unique, sensitive: false, score});
  }
  return {authentication, candidates: candidates.sort((a,b)=>b.score-a.score).slice(0,40)};
}''';

const _keys = {
  'Enter': Key.enter,
  'Tab': Key.tab,
  'Escape': Key.escape,
  'ArrowDown': Key.arrowDown,
  'ArrowUp': Key.arrowUp,
  'ArrowLeft': Key.arrowLeft,
  'ArrowRight': Key.arrowRight,
  'Backspace': Key.backspace,
  'Delete': Key.delete,
  'Home': Key.home,
  'End': Key.end,
  'PageUp': Key.pageUp,
  'PageDown': Key.pageDown,
  'Space': Key.space,
};

/// Componente achado por [PuppeteerWebBrowserDriver._locate]: o elemento da
/// ação, o substituto visível para clicar (rótulo ou ancestral) quando ele
/// está oculto, e o rótulo para uma segunda tentativa de marcação.
class _Found {
  _Found(
    this.frame,
    this.element,
    this.substitute,
    this.label,
    this.meta, {
    required this.preferred,
  });
  final Frame frame;
  final ElementHandle element;
  final ElementHandle? substitute, label;
  final Map<String, Object?> meta;

  /// Achado no quadro da etapa (framePath).
  final bool preferred;

  Future<void> dispose() async {
    for (final handle in [element, substitute, label]) {
      try {
        await handle?.dispose();
      } catch (_) {}
    }
  }
}

/// id (ou name) do iframe deste quadro, visto de dentro dele.
const _frameNameJs = r'''() => {
  try { const f = window.frameElement; if (f) return f.id || f.getAttribute('name') || ''; } catch (e) {}
  return window.name || '';
}''';

/// `cssFor(el)`: seletor único do elemento (id, name, title ou caminho a
/// partir do ancestral com id) e `names(el)`: nomes que a pessoa vê, com o
/// peso de cada fonte (menor é melhor).
const _helpersBaseJs = r'''
const cssFor = el => {
  const unique = sel => { try { return document.querySelectorAll(sel).length === 1; } catch (e) { return false; } };
  if (el.id && unique('#' + CSS.escape(el.id))) return '#' + CSS.escape(el.id);
  const tag = el.tagName.toLowerCase();
  for (const attr of ['name', 'title', 'aria-label']) {
    const value = el.getAttribute(attr);
    if (value && unique(tag + '[' + attr + '=' + JSON.stringify(value) + ']')) return tag + '[' + attr + '=' + JSON.stringify(value) + ']';
  }
  const path = [];
  for (let n = el; n && n.nodeType === 1 && n !== document.documentElement; n = n.parentElement) {
    let segment = n.tagName.toLowerCase();
    const siblings = n.parentElement ? [...n.parentElement.children].filter(x => x.tagName === n.tagName) : [];
    if (siblings.length > 1) segment += ':nth-of-type(' + (siblings.indexOf(n) + 1) + ')';
    path.unshift(segment);
    const parent = n.parentElement;
    if (parent && parent.id && unique('#' + CSS.escape(parent.id))) {
      const sel = '#' + CSS.escape(parent.id) + ' > ' + path.join(' > ');
      if (unique(sel)) return sel;
    }
    if (unique(path.join(' > '))) return path.join(' > ');
  }
  return path.join(' > ');
};
const names = el => {
  const out = [];
  const add = (v, w) => { if (v && String(v).trim()) out.push([String(v), w]); };
  add(el.getAttribute('title'), 0);
  add(el.getAttribute('aria-label'), 1);
  if (el.matches('a, button, [role="button"], [role="link"], [role="menuitem"]')) {
    for (const img of el.querySelectorAll('img, svg, [role="img"]')) {
      add(img.getAttribute('alt'), 2); add(img.getAttribute('title'), 2); add(img.getAttribute('aria-label'), 2);
    }
  }
  if (el.tagName === 'IMG') add(el.getAttribute('alt'), 2);
  if ((el.textContent || '').length <= 300) add(el.innerText, 3);
  if (el.labels) for (const l of el.labels) add(l.innerText, 4);
  add(el.getAttribute('placeholder'), 5);
  if (el.tagName === 'INPUT' && /^(button|submit|reset)$/i.test(el.type)) add(el.value, 6);
  for (const a of ['data-original-title', 'data-bs-original-title', 'data-title', 'data-tooltip', 'data-cke-tooltip-text']) add(el.getAttribute(a), 7);
  return out;
};
const fold = v => (v || '').normalize('NFD').replace(/[̀-ͯ]/g, '').replace(/\s+/g, ' ').trim().toLowerCase();
const collapse = v => (v || '').replace(/\s+/g, ' ').trim();
const shown = el => {
  if (!el || !el.isConnected || !el.getClientRects().length) return false;
  const s = getComputedStyle(el);
  return s.visibility !== 'hidden' && s.visibility !== 'collapse' && el.type !== 'hidden';
};
''';

const _helpersJs = '$_helpersBaseJs$_busyJs';

const _busyCheckJs = '() => { $_busyJs return isBusy(); }';

/// `isBusy()`: uma tela de "Aguarde"/carregando (posicionada, visível e
/// cobrindo ao menos metade da janela) está sobre a página, como o
/// #divInfraAvisoFundo do SEI.
const _busyJs = r'''
const isBusy = () => {
  const busyName = /(loading|carregando|aguarde|spinner|blockui|processando)/i;
  for (const el of document.querySelectorAll('#divInfraAvisoFundo, .blockOverlay, [aria-busy="true"], [id], [class]')) {
    if (el === document.body || el === document.documentElement) continue;
    const label = (el.id || '') + ' ' + (el.getAttribute('class') || '');
    if (el.id !== 'divInfraAvisoFundo' && !el.matches('.blockOverlay, [aria-busy="true"]') && !busyName.test(label)) continue;
    if (!el.getClientRects().length) continue;
    const style = getComputedStyle(el);
    if (style.visibility === 'hidden' || (style.position !== 'fixed' && style.position !== 'absolute')) continue;
    const r = el.getBoundingClientRect();
    if (r.width >= innerWidth * 0.5 && r.height >= innerHeight * 0.5) return true;
  }
  return false;
};
''';

/// Procura o componente neste quadro. [need]: fill, select, check, click,
/// key, upload, text (waitText com [text]) ou show (wait/read). Com [exact],
/// o elemento visível com aquele texto exato (clique numa sugestão), também
/// na lista de sugestões do campo [fieldId]. Devolve `{el, alt, label,
/// meta}`; com [all], a lista de tudo o que casa (diagnóstico).
/// meta.how: selector, selector+target, target ou texto; meta.busy: tela de
/// "Aguarde" cobrindo a página; meta.loading: documento carregando.
const _locateJs =
    '(selector, target, need, text, exact, fieldId, ignoreBusy, all) => {'
    '$_helpersJs'
    r'''
  const clickable = el => {
    if (!shown(el)) return false;
    const r = el.getBoundingClientRect(), s = getComputedStyle(el);
    return r.width >= 2 && r.height >= 2 && s.pointerEvents !== 'none' && Number(s.opacity) > 0.05;
  };
  const editable = el => !el.disabled && !el.readOnly && el.getAttribute('aria-disabled') !== 'true';
  const describe = (el, how, via) => ({
    how, via: via || '', selector: cssFor(el), tag: el.tagName.toLowerCase(), id: el.id || '',
    text: collapse(el.innerText || el.value || '').slice(0, 120),
    title: el.getAttribute('title') || el.getAttribute('aria-label') || '',
    visible: shown(el), clickable: clickable(el),
  });
  if (document.readyState === 'loading') return all ? [] : {el: null, meta: {loading: true}};
  if (!ignoreBusy && !all && isBusy()) return {el: null, meta: {busy: true}};
  let pool = [], invalid = false;
  if (selector) {
    try {
      const id = selector.startsWith('id=') ? selector.slice(3) : selector;
      const byId = document.getElementById(id);
      pool = byId ? [byId] : selector.startsWith('id=') ? [] : [...document.querySelectorAll(selector)];
    } catch (e) { invalid = true; }
  }
  if (exact) {
    const lists = [];
    const field = fieldId ? document.getElementById(fieldId) : null;
    if (field) {
      for (const id of [field.getAttribute('aria-controls'), field.getAttribute('aria-owns'), 'divInfraAjax' + fieldId].join(' ').split(/\s+/)) {
        const list = id && document.getElementById(id);
        if (list && !lists.includes(list)) lists.push(list);
      }
    }
    const wanted = collapse(exact);
    const candidates = [...lists.flatMap(list => [...list.querySelectorAll('*')]), ...pool];
    const matches = candidates.filter(el => shown(el) && collapse(el.innerText || el.value || el.textContent) === wanted);
    if (all) return matches.map(el => describe(el, 'texto'));
    const el = matches.find(el => !matches.some(other => other !== el && el.contains(other)));
    return el ? {el, alt: null, label: null, meta: describe(el, 'texto')} : {el: null, meta: {invalid}};
  }
  const ACTION = 'a, button, input, select, textarea, label, summary, option, [role="button"], [role="link"], [role="menuitem"], [role="tab"], [role="option"], [role="checkbox"], [role="radio"], [onclick]';
  const isControl = el => el.matches('input, textarea, select, [contenteditable="true"], [role="checkbox"], [role="radio"], [role="switch"], [role="textbox"], [role="combobox"]');
  const actionable = el => {
    if (need === 'fill' || need === 'select' || need === 'upload' || need === 'check') {
      if (el.tagName === 'LABEL') return el.control || el.querySelector('input, textarea, select') || null;
      if (isControl(el)) return el;
      const label = el.closest('label');
      if (label && label.control) return label.control;
      // Um bloco com o nome só vale pelo campo se tiver um único campo.
      const inner = el.querySelectorAll('input:not([type="hidden"]), textarea, select, [contenteditable="true"]');
      return inner.length === 1 ? inner[0] : null;
    }
    if (need === 'click' || need === 'key') {
      for (let n = el, d = 0; n && d < 4; n = n.parentElement, d++) if (n.matches(ACTION)) return n;
    }
    return el;
  };
  const labelOf = el => (el.labels && el.labels[0])
    || (el.id && document.querySelector('label[for="' + CSS.escape(el.id) + '"]'))
    || el.closest('label') || null;
  const substitute = el => {
    if (clickable(el)) return null;
    const label = labelOf(el);
    if (label && clickable(label)) return {el: label, via: 'rótulo'};
    for (let n = el.parentElement, d = 0; n && d < 3; n = n.parentElement, d++) {
      if (clickable(n) && (n.matches(ACTION) || /(radio|check|switch|toggle|option)/i.test(n.getAttribute('class') || ''))) return {el: n, via: 'ancestral clicável'};
    }
    for (const sibling of [el.nextElementSibling, el.previousElementSibling]) {
      if (sibling && clickable(sibling) && (sibling.matches('label, span, i, div') && (sibling.innerText || '').length <= 80)) return {el: sibling, via: 'vizinho visível'};
    }
    return null;
  };
  const usable = el => {
    switch (need) {
      case 'fill': return shown(el) && editable(el);
      case 'select': return el.tagName === 'SELECT' || shown(el);
      case 'upload': return true;
      case 'click': case 'check': return shown(el) || !!substitute(el);
      case 'text': return shown(el) && collapse(el.innerText || el.textContent).includes(collapse(text));
      default: return shown(el);
    }
  };
  const result = (el, how, extra) => {
    const sub = (need === 'click' || need === 'check') && !clickable(el) ? substitute(el) : null;
    const label = need === 'check' ? labelOf(el) : null;
    return {
      el, alt: sub ? sub.el : null, label: label && (!sub || label !== sub.el) ? label : null,
      meta: Object.assign(describe(el, how, sub && sub.via), extra),
    };
  };
  const wanted = fold(target);
  const matches = [];
  if (wanted && document.body) {
    const depth = el => { let d = 0; for (let n = el; n; n = n.parentElement) d++; return d; };
    for (const el of document.body.querySelectorAll('*')) {
      if (/^(SCRIPT|STYLE|NOSCRIPT|TEMPLATE|PATH)$/i.test(el.tagName)) continue;
      let score = 0;
      for (const [raw, weight] of names(el)) {
        const value = fold(raw);
        if (!value) continue;
        if (value === wanted) score = Math.max(score, 100 - weight);
        else if (wanted.length >= 3 && value.includes(wanted) && value.length <= wanted.length * 2 + 20) {
          score = Math.max(score, 60 - weight - Math.min(20, (value.length - wanted.length) / 3));
        }
      }
      const act = score > 0 && actionable(el);
      if (act) matches.push({el, act, score, depth: depth(el)});
    }
    const rank = m => [m.score, (need === 'click' || need === 'key') && m.act.matches(ACTION) ? 1 : 0, m.depth];
    matches.sort((a, b) => { const x = rank(a), y = rank(b); for (let i = 0; i < 3; i++) if (x[i] !== y[i]) return y[i] - x[i]; return 0; });
  }
  const usablePool = pool.filter(usable);
  if (all) {
    const seen = new Set();
    return [
      ...usablePool.map(el => { seen.add(el); return describe(el, 'selector'); }),
      ...matches.filter(m => usable(m.act) && !seen.has(m.act) && seen.add(m.act)).slice(0, 10)
        .map(m => Object.assign(describe(m.act, 'target'), {score: Math.round(m.score)})),
    ];
  }
  if (wanted) {
    let best = null;
    for (const p of usablePool) {
      const m = matches.find(m => m.act === p || m.el === p || p.contains(m.el));
      if (m && (!best || m.score > best.m.score)) best = {p, m};
    }
    if (best) return result(best.p, 'selector+target', {invalid});
    const byTarget = matches.find(m => usable(m.act));
    // Seletor e nome discordam: vale o nome quando ele casa exatamente.
    if (usablePool.length && (!byTarget || byTarget.score < 90)) return result(usablePool[0], 'selector', {invalid});
    if (byTarget) return result(byTarget.act, 'target', {invalid, diverged: usablePool.length > 0});
    return {el: null, meta: {invalid}};
  }
  if (usablePool.length) return result(usablePool[0], 'selector', {invalid});
  return {el: null, meta: {invalid}};
}''';

/// Elementos parecidos com o nome/seletor procurado, para o diagnóstico de
/// uma busca sem resultado (texto, title, id ou name próximos).
const _candidatesJs =
    '(selector, wanted) => {'
    '$_helpersJs'
    r'''
  const split = v => fold((v || '').replace(/([a-z])([A-Z])/g, '$1 $2')).split(/[^a-z0-9]+/).filter(w => w.length >= 3);
  const want = fold(wanted);
  const tokens = new Set([...split(wanted), ...split(selector).filter(w => !['div', 'span', 'input', 'href', 'nth', 'type', 'class'].includes(w))]);
  const out = [];
  if (!document.body) return out;
  for (const el of document.body.querySelectorAll('a, button, input, select, textarea, label, img, [title], [aria-label], [role], [onclick]')) {
    const labels = [...names(el).map(n => n[0]), el.id, el.getAttribute('name') || ''].filter(Boolean);
    let score = 0, name = labels[0] || '';
    for (const raw of labels) {
      const value = fold(raw);
      if (!value) continue;
      let s = 0;
      if (want && value === want) s = 100;
      else if (want && value.length >= 3 && (value.includes(want) || want.includes(value))) s = 70;
      else if (tokens.size) {
        const common = split(raw).filter(w => tokens.has(w)).length;
        if (common) s = 30 + 30 * common / tokens.size;
      }
      if (s > score) { score = s; name = raw; }
    }
    if (score > 0) {
      out.push({
        name: collapse(name).slice(0, 120), selector: cssFor(el), tag: el.tagName.toLowerCase(),
        id: el.id || '', title: el.getAttribute('title') || '', visible: shown(el), score: Math.round(score),
      });
    }
  }
  return out.sort((a, b) => b.score - a.score).slice(0, 15);
}''';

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
