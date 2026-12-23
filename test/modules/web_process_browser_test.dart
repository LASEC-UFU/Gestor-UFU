import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart';
import 'package:puppeteer/puppeteer.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:gestor_ufu/modules/inserir_documentos_sei/application/web_browser_driver.dart';
import 'package:gestor_ufu/modules/inserir_documentos_sei/application/web_process_commands.dart';
import 'package:gestor_ufu/modules/inserir_documentos_sei/application/web_process_service.dart';
import 'package:gestor_ufu/modules/inserir_documentos_sei/domain/web_process.dart';
import 'package:gestor_ufu/platform/command/module_command.dart';
import 'package:gestor_ufu/platform/services/browser_service.dart';
import 'package:gestor_ufu/platform/services/key_value_store.dart';

/// Página parecida com o processo do SEI: o botão Salvar abre o editor do
/// documento numa nova janela, como o SEI faz depois de Gerar Documento.
const _seiPage = '''<!doctype html><html><body>
<p id="arvore">Requerimento</p>
<button id="btnSalvar" onclick="window.open('/editor?d=' + Date.now(), 'editor_' + Date.now())">Salvar</button>
</body></html>''';

/// Editor CKEditor 5 multi-root como o do SEI: quatro raízes txaEditor_N, só
/// o corpo editável, estilos de parágrafo, plugin Salvar (isDirty/isSaving)
/// e um botão Assinar na barra, antes do Salvar.
const _editorPage =
    '''<!doctype html><html><head><meta charset="utf-8"></head><body>
<div id="barra"></div>
<div id="txaEditor_1532"><p>Cabeçalho fixo</p></div>
<div id="txaEditor_1533"><p>Título fixo</p></div>
<div id="txaEditor_1535"><p>Corpo do modelo</p></div>
<div id="txaEditor_1537"><p>Rodapé fixo</p></div>
<script src="/ckeditor5.umd.js"></script>
<script>
const C = window.CKEDITOR;
class Salvar extends C.Plugin {
  static get pluginName() { return 'Salvar'; }
  init() {
    const editor = this.editor;
    this.set('isDirty', false);
    this.set('isSaving', false);
    editor.model.document.on('change:data', () => { this.isDirty = true; });
    editor.ui.componentFactory.add('salvar', () => {
      const b = new C.ButtonView();
      b.set({label: 'Salvar', withText: true});
      b.bind('isEnabled').to(this, 'isDirty');
      b.on('execute', async () => {
        this.isSaving = true;
        await fetch('/salvar', {method: 'POST', body: editor.getData({rootName: 'txaEditor_1535'})});
        setTimeout(() => { this.isSaving = false; this.isDirty = false; }, 300);
      });
      return b;
    });
    editor.ui.componentFactory.add('assinar', () => {
      const b = new C.ButtonView();
      b.set({label: 'Assinar', withText: true});
      b.on('execute', () => { window.assinou = true; });
      return b;
    });
  }
}
const roots = {};
for (const id of ['txaEditor_1532', 'txaEditor_1533', 'txaEditor_1535', 'txaEditor_1537']) roots[id] = document.getElementById(id);
C.MultiRootEditor.create(roots, {
  licenseKey: 'GPL',
  plugins: [C.Essentials, C.Paragraph, C.Bold, C.GeneralHtmlSupport, C.Style, Salvar],
  toolbar: ['assinar', 'salvar', 'bold'],
  htmlSupport: {allow: [{name: 'p', classes: true}]},
  style: {definitions: [
    {name: 'Justificado', element: 'p', classes: ['Texto_Justificado_Recuo_Primeira_Linha']},
    {name: 'Esquerda', element: 'p', classes: ['Texto_Alinhado_Esquerda']},
    {name: 'Centralizado', element: 'p', classes: ['Texto_Centralizado']},
  ]},
}).then(editor => {
  document.getElementById('barra').appendChild(editor.ui.view.toolbar.element);
  for (const id of ['txaEditor_1532', 'txaEditor_1533', 'txaEditor_1537']) editor.disableRoot(id);
  window.editor = editor;
});
</script></body></html>''';

/// Formulário parecido com Iniciar Processo do SEI (dentro de um quadro):
/// campos com autocompletar que, como o InfraAjaxAutoCompletar, só buscam no
/// servidor em eventos reais de teclado (keyup), com no mínimo 3 caracteres e
/// um pequeno atraso. A lista aparece em `#divInfraAjax<campo>`, com o termo
/// em `<b>`; clicar (ou Seta + Enter) leva a escolha à lista de destino.
const _seiFormPage =
    '''<!doctype html><html><head><meta charset="utf-8"></head><body>
<input id="txtInteressadoProcedimento" class="infraText infraAutoCompletar" autocomplete="off">
<input type="hidden" id="hdnIdInteressadoProcedimento">
<div id="divInfraAjaxtxtInteressadoProcedimento" class="infraAjaxAutoCompletar" style="display:none"></div>
<select id="selInteressadosProcedimento" size="3" multiple></select>
<input id="txtUnidade" class="infraText infraAutoCompletar" autocomplete="off">
<input type="hidden" id="hdnIdUnidade">
<div id="divInfraAjaxtxtUnidade" class="infraAjaxAutoCompletar" style="display:none"></div>
<select id="selUnidades" size="3" multiple></select>
<input id="txtObservacao">
<script>
window.teclas = 0; window.teclasObservacao = 0; window.buscas = [];
document.getElementById('txtObservacao').addEventListener('keyup', ev => { if (ev.isTrusted) window.teclasObservacao++; });
function autoCompletar(campo, hidden, lista, destino) {
  const txt = document.getElementById(campo), div = document.getElementById(lista);
  let timer = null, itens = [], atual = -1;
  const escolher = item => {
    document.getElementById(hidden).value = item.id;
    document.getElementById(destino).add(new Option(item.texto, item.id));
    txt.value = ''; div.style.display = 'none'; div.innerHTML = '';
  };
  const mostrar = dados => {
    itens = dados; atual = -1;
    div.innerHTML = '<ul>' + dados.map((d, i) => '<li data-i="' + i + '"><a href="#">' + d.html + '</a></li>').join('') + '</ul>';
    div.style.display = dados.length ? 'block' : 'none';
    div.querySelectorAll('li').forEach(li => li.onclick = ev => { ev.preventDefault(); escolher(itens[+li.dataset.i]); });
  };
  txt.addEventListener('keydown', ev => {
    if (!ev.isTrusted) return;
    if (ev.key === 'ArrowDown') atual = Math.min(atual + 1, itens.length - 1);
    if (ev.key === 'Enter' && atual >= 0) escolher(itens[atual]);
  });
  txt.addEventListener('keyup', ev => {
    if (!ev.isTrusted || ['ArrowDown', 'Enter', 'Escape'].includes(ev.key)) return;
    window.teclas++;
    clearTimeout(timer);
    const termo = txt.value;
    if (termo.length < 3) { div.style.display = 'none'; return; }
    timer = setTimeout(async () => {
      window.buscas.push(termo);
      mostrar(await (await fetch('/ajax_contato?palavra=' + encodeURIComponent(termo))).json());
    }, 300);
  });
}
autoCompletar('txtInteressadoProcedimento', 'hdnIdInteressadoProcedimento', 'divInfraAjaxtxtInteressadoProcedimento', 'selInteressadosProcedimento');
autoCompletar('txtUnidade', 'hdnIdUnidade', 'divInfraAjaxtxtUnidade', 'selUnidades');
</script></body></html>''';

/// Processo aberto no SEI (procedimento_trabalhar): árvore e visualização em
/// quadros com nome. Salvar mostra a tela "Aguarde" (#divInfraAvisoFundo)
/// e recria o quadro da visualização, que demora a carregar; o aviso some
/// depois do quadro novo aparecer.
const _procedimentoPage =
    '''<!doctype html><html><head><meta charset="utf-8"></head><body>
<div id="divInfraAvisoFundo" style="display:none;position:fixed;left:0;top:0;width:100%;height:100%;background:rgba(0,0,0,.3);z-index:10"><div>Aguarde...</div></div>
<button id="btnSalvar" onclick="salvar()">Salvar</button>
<iframe id="ifrArvore" name="ifrArvore" src="/arvore_lista" width="250" height="300"></iframe>
<div id="divConteudo"><iframe id="ifrConteudoVisualizacao" name="ifrConteudoVisualizacao" src="/acoes" width="600" height="300"></iframe></div>
<script>
function salvar() {
  document.getElementById('divInfraAvisoFundo').style.display = 'block';
  setTimeout(() => {
    document.getElementById('ifrConteudoVisualizacao').remove();
    setTimeout(() => {
      const f = document.createElement('iframe');
      f.id = f.name = 'ifrConteudoVisualizacao'; f.src = '/acoes?lento=1'; f.width = 600; f.height = 300;
      document.getElementById('divConteudo').appendChild(f);
      setTimeout(() => document.getElementById('divInfraAvisoFundo').style.display = 'none', 700);
    }, 600);
  }, 100);
}
</script></body></html>''';

/// Árvore do processo: também tem links, nenhum é o de Incluir Documento.
const _arvorePage =
    '''<!doctype html><html><head><meta charset="utf-8"></head><body>
<a id="anchor1" href="#" title="Requerimento 123">Requerimento</a>
<a id="anchor2" href="#" title="Abrir todas as pastas">Abrir</a>
</body></html>''';

/// Barra de ícones da visualização (#divArvoreAcoes): links só com imagem
/// (nome no title/alt) e os rádios do nível de acesso escondidos pelo
/// estilo, como no SEI, com o rótulo visível no lugar.
const _gif =
    'data:image/gif;base64,R0lGODlhAQABAIAAAP///wAAACH5BAEAAAAALAAAAAABAAEAAAICRAEAOw==';
const _acoesPage =
    '''<!doctype html><html><head><meta charset="utf-8"></head><body>
<div id="divArvoreAcoes">
<a href="#" onclick="top.enviou = true; return false;"><img src="$_gif" width="24" height="24" title="Enviar Processo" alt="Enviar Processo"></a>
<a href="controlador.php?acao=documento_escolher_tipo&amp;id_procedimento=1" onclick="top.incluiu = (top.incluiu || 0) + 1; top.comAviso = top.document.getElementById('divInfraAvisoFundo').style.display !== 'none'; return false;"><img src="$_gif" width="24" height="24" title="Incluir Documento" alt="Incluir Documento"></a>
</div>
<div id="divNivelAcesso">
<input type="radio" name="rdoNivelAcesso" id="optRestrito" value="1" style="opacity:0;position:absolute;width:0;height:0"><label for="optRestrito" class="infraLabelRadio">Restrito</label>
<input type="radio" name="rdoNivelAcesso" id="optPublico" value="0" style="display:none"><label for="optPublico" class="infraLabelRadio">Público</label>
</div>
</body></html>''';

/// Avisos do site, como os do SEI: alert de validação ao salvar, confirm
/// antes de excluir e, com ?inicio=1, um aviso logo ao abrir a página.
const _avisoPage =
    '''<!doctype html><html><head><meta charset="utf-8"></head><body>
<button id="salvar" onclick="alert('Informe o nível de acesso.'); document.getElementById('r').textContent = 'depois do aviso'">Salvar</button>
<button id="excluir" onclick="document.getElementById('r').textContent = confirm('Confirma a exclusão?') ? 'excluído' : 'mantido'">Excluir</button>
<button id="validar" onclick="alert('Preencha o campo Especificação.')">Validar</button>
<p id="r"></p>
<script>if (location.search.includes('inicio')) setTimeout(() => alert('Sessão: aviso ao abrir'), 50);</script>
</body></html>''';

/// Processo do SEI depois da pesquisa rápida: a árvore manda o MESMO quadro
/// da visualização navegar para a barra de ícones (o iframe não é recriado).
/// No puppeteer 3.16 o contexto antigo do quadro ficava valendo e tudo nele
/// falhava com "Execution context was destroyed".
const _visualizacaoPage =
    '''<!doctype html><html><head><meta charset="utf-8"></head><body>
<iframe id="ifrConteudoVisualizacao" name="ifrConteudoVisualizacao" src="/carregando" width="600" height="300"></iframe>
<script>setTimeout(() => { document.getElementById('ifrConteudoVisualizacao').src = '/acoes'; }, 1500);</script>
</body></html>''';

/// Resultado que só aparece depois de alguns segundos (busca lenta do site).
const _lentoPage =
    '''<!doctype html><html><head><meta charset="utf-8"></head><body>
<p id="r">Aguarde...</p>
<script>setTimeout(() => document.getElementById('r').textContent = 'pronto', 3000);</script>
</body></html>''';

/// Botão que só aparece depois de alguns segundos: clicar nele marca
/// window.clicou.
const _tardioPage =
    '''<!doctype html><html><head><meta charset="utf-8"></head><body>
<script>setTimeout(() => { const b = document.createElement('button'); b.id = 'tardio'; b.textContent = 'Enviar'; b.onclick = () => window.clicou = true; document.body.appendChild(b); }, 4000);</script>
</body></html>''';

/// Sugestões do autocompletar: a primeira só começa como a desejada.
const _contatos = {
  '101':
      'Coordenação do Curso de Graduação em Engenharia de Controle e Automação (COCCA) - Arquivo',
  '100':
      'Coordenação do Curso de Graduação em Engenharia de Controle e Automação (COCCA)',
  '102': 'Secretaria da COCCA',
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late HttpServer server;
  late Browser browser;
  late Page page;
  late Directory directory;
  late String url;
  late String base;
  final posted = <Map<String, String>>[];
  final savedDocuments = <String>[];
  var available = false;

  setUpAll(() async {
    final executable = await BrowserService.findExecutable();
    if (executable == null) return;
    directory = await Directory.systemTemp.createTemp(
      'gestor_web_browser_test_',
    );
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    base = 'http://127.0.0.1:${server.port}';
    url = '$base/form';
    final ckeditor = await File(
      'assets/parecer_editor/ckeditor5.umd.js',
    ).readAsBytes();
    server.listen((request) async {
      request.response.headers.contentType = ContentType(
        'text',
        'html',
        charset: 'utf-8',
      );
      if (request.uri.path == '/ckeditor5.umd.js') {
        request.response.headers.contentType = ContentType(
          'application',
          'javascript',
          charset: 'utf-8',
        );
        request.response.add(ckeditor);
      } else if (request.uri.path == '/sei') {
        request.response.write(_seiPage);
      } else if (request.uri.path == '/iniciar') {
        request.response.write(
          '<!doctype html><html><body><iframe id="ifrVisualizacao" src="/iniciar_form" width="900" height="600"></iframe></body></html>',
        );
      } else if (request.uri.path == '/iniciar_form') {
        request.response.write(_seiFormPage);
      } else if (request.uri.path == '/route') {
        request.response.write(
          '<!doctype html><html><body><a id="iniciar" href="/destination" onclick="event.preventDefault()">Start process</a></body></html>',
        );
      } else if (request.uri.path == '/destination') {
        request.response.write(
          '<!doctype html><html><body><h1 id="opened">Form opened</h1></body></html>',
        );
      } else if (request.uri.path == '/unit-panel') {
        request.response.write('''<!doctype html><html><body>
<a id="unit" href="#" onclick="document.getElementById('units').hidden=false; return false;">FEELT</a>
<div id="units" hidden><input id="feelt" type="radio" name="unit" value="FEELT"><label for="feelt">FEELT</label></div>
</body></html>''');
      } else if (request.uri.path == '/ajax_contato') {
        // A busca do SEI leva algum tempo: a lista chega depois da digitação.
        await Future<void>.delayed(const Duration(milliseconds: 500));
        final term = request.uri.queryParameters['palavra'] ?? '';
        final bold = RegExp(RegExp.escape(term), caseSensitive: false);
        request.response.headers.contentType = ContentType.json;
        request.response.write(
          jsonEncode([
            for (final entry in _contatos.entries)
              if (bold.hasMatch(entry.value))
                {
                  'id': entry.key,
                  'texto': entry.value,
                  'html': entry.value.replaceAllMapped(
                    bold,
                    (m) => '<b>${m[0]}</b>',
                  ),
                },
          ]),
        );
      } else if (request.uri.path == '/procedimento') {
        request.response.write(_procedimentoPage);
      } else if (request.uri.path == '/arvore_lista') {
        request.response.write(_arvorePage);
      } else if (request.uri.path == '/acoes') {
        if (request.uri.queryParameters['lento'] == '1') {
          await Future<void>.delayed(const Duration(milliseconds: 400));
        }
        request.response.write(_acoesPage);
      } else if (request.uri.path == '/aviso') {
        request.response.write(_avisoPage);
      } else if (request.uri.path == '/inicio') {
        // Como sei.ufu.br: a página entra e redireciona por script.
        request.response.write(
          '<!doctype html><html><body>Entrando...<script>setTimeout(() => location.replace("/sei"), 200)</script></body></html>',
        );
      } else if (request.uri.path == '/visualizacao') {
        request.response.write(_visualizacaoPage);
      } else if (request.uri.path == '/carregando') {
        request.response.write(
          '<!doctype html><html><body><p id="aviso">Carregando...</p></body></html>',
        );
      } else if (request.uri.path == '/tardio') {
        request.response.write(_tardioPage);
      } else if (request.uri.path == '/lento') {
        request.response.write(_lentoPage);
      } else if (request.uri.path == '/editor') {
        request.response.write(_editorPage);
      } else if (request.method == 'POST' && request.uri.path == '/salvar') {
        savedDocuments.add(await utf8.decoder.bind(request).join());
        request.response.write('ok');
      } else if (request.method == 'POST' && request.uri.path == '/enviado') {
        final body = await utf8.decoder.bind(request).join();
        final values = Uri.splitQueryString(body);
        posted.add(values);
        request.response.write(
          '<html><body><p id="confirmacao">Resposta registrada</p><p id="resultado">${values['nome']}</p></body></html>',
        );
      } else {
        request.response.write('''<!doctype html><html><body>
          <form action="/enviado" method="post">
          <label for="nome">Nome completo</label><input id="nome" name="nome">
          <input id="telefone" name="telefone">
          <select id="pais" name="pais"><option value="">Escolher</option><option value="BR">Brasil</option></select>
          <input id="aceito" name="aceito" type="checkbox" value="sim">
          <input id="anexo" type="file" style="display:none">
          <button id="enviar" type="submit">Enviar</button>
          <div id="acao-div" role="button" onclick="window.disparou=true">Ação</div>
          </form><iframe srcdoc='<input id="interno"><button id="botao" onclick="window.executou=true">Botão</button>'></iframe>
          </body></html>''');
      }
      await request.response.close();
    });
    browser = await puppeteer.launch(
      executablePath: executable,
      headless: true,
      userDataDir: '${directory.path}/profile',
      defaultViewport: DeviceViewport(width: 1000, height: 750),
    );
    page = await browser.newPage();
    available = true;
  });
  tearDownAll(() async {
    if (!available) return;
    await browser.close();
    await server.close(force: true);
    for (var i = 0; i < 20; i++) {
      try {
        await directory.delete(recursive: true);
        break;
      } on FileSystemException {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
    }
  });
  test(
    'modelo Palmelo preenche campos visíveis mesmo com inputs ocultos primeiro',
    () async {
      if (!available) {
        markTestSkipped('Edge/Chrome não instalado.');
        return;
      }
      final raw =
          jsonDecode(
                await rootBundle.loadString(
                  'assets/web_automation/palmelo.json',
                ),
              )
              as Map<String, dynamic>;
      final steps = (raw['steps'] as List)
          .take(7)
          .map((s) => WebStep.fromJson(Map<String, dynamic>.from(s as Map)))
          .toList();
      final html = steps.map((s) {
        final id = RegExp(r'entry\.(\d+)').firstMatch(s.selector)![1];
        return '<input type="hidden" name="entry.$id" value="oculto">'
            '<section data-params="%.@.[[$id,null,true]]">'
            '<input type="text" style="display:none" value="invisível">'
            '<input type="text" readonly></section>';
      }).join();
      await page.evaluate(
        '(html) => { document.body.innerHTML = html; setTimeout(() => document.querySelectorAll("input[readonly]").forEach(e => e.readOnly = false), 200); }',
        args: [html],
      );
      final driver = PuppeteerWebBrowserDriver(
        pageFactory: (_) => Future.value(page),
      );
      await driver.open(
        WebProcess(id: 'palmelo-local', name: 'Campos locais', url: url),
      );
      for (var i = 0; i < steps.length; i++) {
        await driver.perform(steps[i], 'valor $i');
      }
      expect(
        await page.evaluate<List>(
          '() => [...document.querySelectorAll("section input:not([style])")].map(e=>e.value)',
        ),
        List.generate(7, (i) => 'valor $i'),
      );
      expect(
        await page.evaluate<List>(
          '() => [...document.querySelectorAll("input[type=hidden]")].map(e=>e.value)',
        ),
        List.filled(7, 'oculto'),
      );
      expect(posted, isEmpty);
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );

  test(
    'modelo Palmelo envia e confere a resposta com a página em inglês',
    () async {
      if (!available) {
        markTestSkipped('Edge/Chrome não instalado.');
        return;
      }
      final raw =
          jsonDecode(
                await rootBundle.loadString(
                  'assets/web_automation/palmelo.json',
                ),
              )
              as Map<String, dynamic>;
      final steps = (raw['steps'] as List)
          .skip(7)
          .map((s) => WebStep.fromJson(Map<String, dynamic>.from(s as Map)))
          .toList();
      // Como o Google Forms em inglês: "Clear form" também é role=button;
      // o envio troca a página pela confirmação com "Submit another response".
      await page.evaluate('''() => {
          document.documentElement.lang = "en";
          document.body.innerHTML =
            '<div role="button" aria-label="Back">Back</div>' +
            '<div role="button" jsname="M2UYVd" aria-label="Submit"><span>Submit</span></div>' +
            '<div role="button" aria-label="Clear form">Clear form</div>';
          document.querySelector('[jsname="M2UYVd"]').addEventListener('click', () => {
            setTimeout(() => {
              document.body.innerHTML =
                '<div>Your response has been recorded.</div>' +
                '<a href="https://docs.google.com/forms/d/e/x/viewform?hl=pt_BR&usp=form_confirm">Submit another response</a>';
            }, 300);
          });
        }''');
      final driver = PuppeteerWebBrowserDriver(
        pageFactory: (_) => Future.value(page),
      );
      await driver.open(
        WebProcess(id: 'palmelo-en', name: 'Envio em inglês', url: url),
      );
      expect(steps.map((s) => s.id), ['enviar', 'conferir_envio']);
      for (final step in steps) {
        await driver.perform(step, step.value);
      }
      expect(
        await page.evaluate<String>('() => document.body.innerText'),
        contains('Your response has been recorded'),
      );
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    posted.clear();
    savedDocuments.clear();
    if (available) await page.goto(url);
  });

  test(
    'follows a same-tab link href when click does not navigate',
    () async {
      if (!available) {
        markTestSkipped('Edge/Chrome not installed.');
        return;
      }
      final driver = PuppeteerWebBrowserDriver(
        pageFactory: (_) => Future.value(page),
      );
      await page.goto('$base/route');
      await driver.open(
        WebProcess(id: 'navigation', name: 'Navigation', url: '$base/route'),
      );
      await driver.perform(
        const WebStep(
          id: 'start',
          action: WebAction.click,
          selector: '#iniciar',
          timeoutSeconds: 5,
        ),
        '',
      );
      expect(page.url, '$base/destination');
      expect(
        await page.evaluate<String>('() => document.body.innerText'),
        contains('Form opened'),
      );
      expect(driver.takeNotes().join(' '), contains('destino do link'));
    },
    timeout: const Timeout(Duration(minutes: 1)),
  );

  test(
    'link fragmento abre painel sem voltar a URL inicial',
    () async {
      if (!available) {
        markTestSkipped('Edge/Chrome não instalado.');
        return;
      }
      final driver = PuppeteerWebBrowserDriver(
        pageFactory: (_) => Future.value(page),
      );
      await page.goto('$base/unit-panel');
      await driver.open(
        WebProcess(id: 'unit', name: 'Unit', url: '$base/unit-panel'),
      );
      await driver.beginRecord();
      await driver.perform(
        const WebStep(id: 'open', action: WebAction.click, selector: '#unit'),
        '',
      );
      expect(page.url, '$base/unit-panel');
      expect(
        await page.evaluate<bool>(
          '() => !document.getElementById("units").hidden',
        ),
        isTrue,
      );
      await driver.perform(
        const WebStep(
          id: 'choose',
          action: WebAction.check,
          selector: '#feelt',
        ),
        '',
      );
      // Repetir a escolha da unidade já ativa mantém o rádio marcado.
      await driver.perform(
        const WebStep(
          id: 'choose-again',
          action: WebAction.check,
          selector: '#feelt',
        ),
        '',
      );
      expect(
        await page.evaluate<bool>(
          '() => document.getElementById("feelt").checked',
        ),
        isTrue,
      );
      expect(driver.takeNotes().join(' '), isNot(contains('destino do link')));
    },
    timeout: const Timeout(Duration(minutes: 1)),
  );

  group('texto formatado no editor multi-root em nova janela', () {
    const template =
        '<p class="Texto_Justificado_Recuo_Primeira_Linha">Eu, Prof.(a) Dr(a) {{orientador}}, venho requerer a constituição de banca.</p>\n'
        '<p class="Texto_Alinhado_Esquerda">&nbsp;</p>\n'
        '<p class="Texto_Alinhado_Esquerda"><strong>Nome do discente:</strong> {{nome_completo}}&nbsp;&nbsp;&nbsp;&nbsp;<strong>Matrícula:</strong> {{matricula}}</p>\n'
        '<p class="Texto_Alinhado_Esquerda"><strong>Título do Projeto:</strong> {{titulo|upper}}</p>\n'
        '<p class="Texto_Centralizado"><strong>Prof. Dr. {{orientador}}</strong></p>';
    const values = {
      'orientador': 'Ana & Bia',
      'nome_completo': 'Carlos <Teste>',
      'matricula': '12345',
      'titulo': 'controle ótimo de processos',
    };

    Future<(WebProcessService, WebProcess)> create({
      required bool save,
      String selector = '',
    }) async {
      final driver = PuppeteerWebBrowserDriver(
        pageFactory: (_) => Future.value(page),
      );
      final service = WebProcessService(KeyValueStore(), driver: driver);
      final process = await service.saveProcess({
        'name': 'Documento local',
        'url': '$base/sei',
        'outputDirectory': directory.path,
        'delayMinMs': 0,
        'delayMaxMs': 0,
        'documentTemplate': template,
        'steps': [
          {'id': 'salvar', 'action': 'click', 'selector': '#btnSalvar'},
          {
            'id': 'texto',
            'action': 'fillEditor',
            'selector': selector,
            'window': 'nova',
            'save': save,
          },
        ],
      });
      await service.saveRecord(process.id, values);
      return (service, process);
    }

    Future<Page> lastEditor() async => (await browser.pages).lastWhere(
      (p) => (p.url ?? '').contains('/editor'),
    );

    Future<String> root(Page editor, String name) => editor.evaluate<String>(
      '(name) => window.editor.getData({rootName: name})',
      args: [name],
    );

    test(
      'etapa Salvar editor salva sem assinar e, sem alterações, não salva de novo',
      () async {
        if (!available) {
          markTestSkipped('Edge/Chrome não instalado.');
          return;
        }
        final service = WebProcessService(
          KeyValueStore(),
          driver: PuppeteerWebBrowserDriver(
            pageFactory: (_) => Future.value(page),
          ),
        );
        final process = await service.saveProcess({
          'name': 'Documento com etapa de salvar',
          'url': '$base/sei',
          'outputDirectory': directory.path,
          'delayMinMs': 0,
          'delayMaxMs': 0,
          'documentTemplate': template,
          'steps': [
            {'id': 'salvar', 'action': 'click', 'selector': '#btnSalvar'},
            {'id': 'texto', 'action': 'fillEditor', 'window': 'nova'},
            {'id': 'salvar_editor', 'action': 'saveEditor'},
            {'id': 'salvar_de_novo', 'action': 'saveEditor'},
          ],
        });
        await service.saveRecord(process.id, values);
        final before = savedDocuments.length;
        final result = await service.run(process.id);
        final row = service.project(process.id).records.single;
        expect(result['awaiting'], 1, reason: row.message);
        expect(row.message, contains('salvo'));
        expect(savedDocuments.length, before + 1);
        expect(savedDocuments.last, contains('Nome do discente'));
        expect(service.log.join(' '), contains('nada a salvar'));
        final editor = await lastEditor();
        expect(
          await editor.evaluate<bool>('() => window.assinou === true'),
          isFalse,
        );
        service.dispose();
      },
      timeout: const Timeout(Duration(minutes: 2)),
    );

    test(
      'preenche só o corpo, mantém formatação, salva sem assinar e registra as duas abas',
      () async {
        if (!available) {
          markTestSkipped('Edge/Chrome não instalado.');
          return;
        }
        final (service, process) = await create(save: true);
        final result = await service.run(process.id);
        final row = service.project(process.id).records.single;
        expect(result['awaiting'], 1, reason: row.message);
        expect(row.status, 'awaiting');
        expect(row.message, contains('salvo'));
        final saved = savedDocuments.single;
        expect(saved, contains('Prof.(a) Dr(a) Ana &amp; Bia'));
        expect(saved, contains('Carlos &lt;Teste&gt;'));
        expect(saved, contains('CONTROLE ÓTIMO DE PROCESSOS'));
        expect(
          saved,
          contains(
            '<p class="Texto_Alinhado_Esquerda"><strong>Nome do discente:</strong>',
          ),
        );
        expect(
          saved,
          contains(
            '<p class="Texto_Centralizado"><strong>Prof. Dr. Ana &amp; Bia</strong></p>',
          ),
        );
        expect(saved, contains('Texto_Justificado_Recuo_Primeira_Linha'));
        final editor = await lastEditor();
        expect(await root(editor, 'txaEditor_1532'), '<p>Cabeçalho fixo</p>');
        expect(await root(editor, 'txaEditor_1537'), '<p>Rodapé fixo</p>');
        expect(
          await editor.evaluate<bool>('() => window.assinou === true'),
          isFalse,
        );
        for (final file in [
          'antes.png',
          'antes.html',
          'antes_aba2.png',
          'depois.png',
          'depois.html',
          'depois_aba2.html',
          'depois_aba2.url',
        ]) {
          expect(
            await File('${row.outputPath}/$file').exists(),
            isTrue,
            reason: file,
          );
        }
        expect(
          await File('${row.outputPath}/depois_aba2.url').readAsString(),
          contains('/editor'),
        );
        expect(
          await File('${row.outputPath}/depois.url').readAsString(),
          contains('/sei'),
        );
        service.dispose();
      },
      timeout: const Timeout(Duration(minutes: 2)),
    );

    test(
      'sem salvar, deixa o texto no editor novo e não toca no editor anterior',
      () async {
        if (!available) {
          markTestSkipped('Edge/Chrome não instalado.');
          return;
        }
        final before = (await browser.pages).length;
        final (service, process) = await create(
          save: false,
          selector: 'txaEditor_1535',
        );
        final result = await service.run(process.id);
        final row = service.project(process.id).records.single;
        expect(result['awaiting'], 1, reason: row.message);
        expect(row.message, contains('sem salvar'));
        expect(savedDocuments, isEmpty);
        final pages = await browser.pages;
        expect(pages.length, before + 1);
        final body = await root(await lastEditor(), 'txaEditor_1535');
        expect(body, contains('Carlos &lt;Teste&gt;'));
        expect(body, contains('class="Texto_Centralizado"'));
        // A aba original continua sendo a do processo para o próximo registro.
        expect(page.url, contains('/sei'));
        service.dispose();
      },
      timeout: const Timeout(Duration(minutes: 2)),
    );
  });

  group('autocompletar do SEI', () {
    Future<Frame> form() async {
      for (var i = 0; i < 100; i++) {
        final frame = page.mainFrame.childFrames.firstOrNull;
        if (frame != null &&
            await frame.evaluate<bool>(
                  '() => !!document.getElementById("txtUnidade")',
                ) ==
                true) {
          return frame;
        }
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      fail('O quadro do formulário não carregou.');
    }

    test(
      'digita com teclado real e clica na sugestão exata quando a lista chega',
      () async {
        if (!available) {
          markTestSkipped('Edge/Chrome não instalado.');
          return;
        }
        final driver = PuppeteerWebBrowserDriver(
          pageFactory: (_) => Future.value(page),
        );
        final service = WebProcessService(KeyValueStore(), driver: driver);
        const lista = '#divInfraAjaxtxtInteressadoProcedimento';
        final process = await service.saveProcess({
          'name': 'Iniciar processo local',
          'url': '$base/iniciar',
          'outputDirectory': directory.path,
          'delayMinMs': 0,
          'delayMaxMs': 0,
          'steps': [
            {
              'id': 'interessado_busca',
              'action': 'type',
              'selector': '#txtInteressadoProcedimento',
              'value': '{{busca}}',
              'framePath': [0],
            },
            {
              'id': 'interessado_escolher',
              'action': 'click',
              'selector': '$lista li, $lista a, $lista div',
              'value': '{{interessado}}',
              'framePath': [0],
            },
            {
              'id': 'interessado_conferir',
              'action': 'waitText',
              'selector': '#selInteressadosProcedimento',
              'value': '(COCCA)',
              'framePath': [0],
            },
            // Seletor = a própria lista (ID simples): o item é procurado
            // dentro dela, nas sugestões do campo digitado.
            {
              'id': 'unidade_busca',
              'action': 'type',
              'selector': 'txtUnidade',
              'value': '{{unidade}}',
              'framePath': [0],
            },
            {
              'id': 'unidade_escolher',
              'action': 'click',
              'selector': 'divInfraAjaxtxtUnidade',
              'value': 'Secretaria da COCCA',
              'framePath': [0],
            },
          ],
        });
        await service.saveRecord(process.id, {
          'nome': 'Pessoa de teste',
          'busca': 'cocca',
          'interessado': _contatos['100']!,
          'unidade': 'COCCA',
        });
        final result = await service.run(process.id);
        expect(
          result['success'],
          1,
          reason: service.project(process.id).records.single.message,
        );
        final frame = await form();
        expect(
          await frame.evaluate<Map>('''() => ({
              interessado: document.getElementById('hdnIdInteressadoProcedimento').value,
              interessados: [...document.getElementById('selInteressadosProcedimento').options].map(o => o.text),
              unidade: document.getElementById('hdnIdUnidade').value,
              buscas: window.buscas,
              teclas: window.teclas,
            })'''),
          {
            'interessado': '100',
            'interessados': [_contatos['100']],
            'unidade': '102',
            'buscas': ['cocca', 'COCCA'],
            'teclas': 10,
          },
        );
        service.dispose();
      },
      timeout: const Timeout(Duration(minutes: 2)),
    );

    test(
      'teclas escolhem a sugestão e acentos geram eventos de teclado',
      () async {
        if (!available) {
          markTestSkipped('Edge/Chrome não instalado.');
          return;
        }
        final driver = PuppeteerWebBrowserDriver(
          pageFactory: (_) => Future.value(page),
        );
        await page.goto('$base/iniciar');
        await driver.open(
          WebProcess(id: 'teclas', name: 'Teclas', url: '$base/iniciar'),
        );
        final frame = await form();
        Future<void> run(String action, String selector, String value) =>
            driver.perform(
              WebStep.fromJson({
                'id': action,
                'action': action,
                'selector': selector,
                'value': value,
                'framePath': [0],
                'timeoutSeconds': 10,
              }),
              value,
            );
        await run('type', '#txtUnidade', 'cocca');
        await run('wait', '#divInfraAjaxtxtUnidade li', '');
        await run('key', '#txtUnidade', 'ArrowDown');
        await run('key', '', 'ArrowDown');
        await run('key', '', 'Enter');
        expect(
          await frame.evaluate<String>(
            '() => document.getElementById("hdnIdUnidade").value',
          ),
          '100',
        );
        await run('type', '#txtObservacao', 'texto antigo');
        await run('type', '#txtObservacao', 'Automação');
        expect(
          await frame.evaluate<List>(
            '() => [document.getElementById("txtObservacao").value, window.teclasObservacao]',
          ),
          // "texto antigo" (12) + Backspace (1) + "Automação" (9).
          ['Automação', 22],
        );
      },
      timeout: const Timeout(Duration(minutes: 2)),
    );
  });

  group('localizador robusto (SEI)', () {
    const incluir = '#divArvoreAcoes a[href*="documento_escolher_tipo"]';

    Future<Frame> visualizacao() async {
      for (var i = 0; i < 100; i++) {
        for (final frame in page.frames) {
          if (frame.isDetached || frame.parentFrame == null) continue;
          try {
            if (await frame.evaluate<bool>(
                  '() => window.frameElement.id === "ifrConteudoVisualizacao" && !!document.getElementById("optPublico")',
                ) ==
                true) {
              return frame;
            }
          } catch (_) {}
        }
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      fail('O quadro da visualização não carregou.');
    }

    Future<(WebProcessService, WebProcess)> create(
      List<Map<String, Object?>> steps,
    ) async {
      final driver = PuppeteerWebBrowserDriver(
        pageFactory: (_) => Future.value(page),
      );
      final service = WebProcessService(KeyValueStore(), driver: driver);
      final process = await service.saveProcess({
        'name': 'Processo SEI local',
        'url': '$base/procedimento',
        'outputDirectory': directory.path,
        'delayMinMs': 0,
        'delayMaxMs': 0,
        'steps': steps,
      });
      await service.saveRecord(process.id, {'nome': 'Pessoa de teste'});
      return (service, process);
    }

    test(
      'Incluir Documento pelo nome depois de Salvar recriar o quadro, sem clicar sob o Aguarde; Público e Restrito ocultos',
      () async {
        if (!available) {
          markTestSkipped('Edge/Chrome não instalado.');
          return;
        }
        final (service, process) = await create([
          {'id': 'salvar', 'action': 'click', 'selector': '#btnSalvar'},
          {
            'id': 'incluir',
            'action': 'click',
            'selector': incluir,
            'target': 'Incluir Documento',
            'framePath': ['ifrConteudoVisualizacao'],
            'timeoutSeconds': 15,
          },
          {
            'id': 'publico',
            'action': 'check',
            'selector': '#optPublico',
            'framePath': ['ifrConteudoVisualizacao'],
          },
        ]);
        final result = await service.run(process.id);
        final row = service.project(process.id).records.single;
        expect(result['success'], 1, reason: row.message);
        expect(
          await page.evaluate<List>('() => [window.incluiu, window.comAviso]'),
          [1, false],
        );
        final frame = await visualizacao();
        expect(
          await frame.evaluate<bool>(
            '() => document.getElementById("optPublico").checked',
          ),
          isTrue,
        );
        // Achado no quadro da etapa, pelo seletor e pelo nome: nada a ajustar.
        expect(
          service.project(process.id).steps.map((s) => s.fix),
          everyElement(isNull),
        );

        // Só pelo nome visível, sem seletor: o rádio oculto pelo rótulo.
        final driver = PuppeteerWebBrowserDriver(
          pageFactory: (_) => Future.value(page),
        );
        await driver.open(
          WebProcess(id: 'nome', name: 'Nome', url: '$base/procedimento'),
        );
        await driver.perform(
          const WebStep(
            id: 'restrito',
            action: WebAction.check,
            target: 'restrito',
            framePath: ['ifrConteudoVisualizacao'],
          ),
          '',
        );
        expect(
          await (await visualizacao()).evaluate<List>(
            '() => ["optRestrito", "optPublico"].map(id => document.getElementById(id).checked)',
          ),
          [true, false],
        );
        expect(driver.takeNotes().join(' '), contains('rótulo'));
        expect(driver.takeFix(), isNull);
        service.dispose();
      },
      timeout: const Timeout(Duration(minutes: 2)),
    );

    test(
      'quadro errado e seletor errado: acha o componente e sugere o ajuste',
      () async {
        if (!available) {
          markTestSkipped('Edge/Chrome não instalado.');
          return;
        }
        final (service, process) = await create([
          {
            'id': 'quadro_errado',
            'action': 'click',
            'selector': incluir,
            'framePath': ['ifrArvore'],
            'timeoutSeconds': 5,
          },
          {
            'id': 'seletor_errado',
            'action': 'click',
            'selector': '#divArvoreAcoes a[href*="documento_incluir"]',
            'target': 'Incluir Documento',
            'framePath': ['ifrConteudoVisualizacao'],
            'timeoutSeconds': 5,
          },
        ]);
        final result = await service.run(process.id);
        final row = service.project(process.id).records.single;
        expect(result['success'], 1, reason: row.message);
        expect(await page.evaluate<int>('() => window.incluiu'), 2);
        var steps = service.project(process.id).steps;
        final frameFix = steps[0].fix!;
        expect(frameFix.applied, isFalse);
        expect(frameFix.selector, incluir);
        expect(frameFix.framePath, ['ifrConteudoVisualizacao']);
        expect(frameFix.reason, contains('ifrArvore'));
        // Sugestão: a etapa continua como estava até ser aceita.
        expect(steps[0].framePath, ['ifrArvore']);
        final selectorFix = steps[1].fix!;
        expect(selectorFix.selector, '#divArvoreAcoes > a:nth-of-type(2)');
        expect(selectorFix.framePath, ['ifrConteudoVisualizacao']);
        expect(selectorFix.reason, contains('Incluir Documento'));

        await service.resolveFix(process.id, 'quadro_errado', accept: true);
        await service.resolveFix(process.id, 'seletor_errado', accept: false);
        steps = service.project(process.id).steps;
        expect(steps[0].framePath, ['ifrConteudoVisualizacao']);
        expect(steps[0].fix, isNull);
        expect(
          steps[1].selector,
          '#divArvoreAcoes a[href*="documento_incluir"]',
        );
        expect(steps[1].fix, isNull);
        service.dispose();
      },
      timeout: const Timeout(Duration(minutes: 2)),
    );

    test(
      'sem o componente: HTML de cada quadro e lista de parecidos na pasta do registro',
      () async {
        if (!available) {
          markTestSkipped('Edge/Chrome não instalado.');
          return;
        }
        final (service, process) = await create([
          {
            'id': 'inexistente',
            'action': 'click',
            'selector': '#btnIncluirDocumentoNovo',
            'target': 'Incluir Documentos Novos',
            'framePath': ['ifrConteudoVisualizacao'],
            'timeoutSeconds': 2,
          },
        ]);
        final result = await service.run(process.id);
        final row = service.project(process.id).records.single;
        expect(result['failed'], 1, reason: row.message);
        expect(row.message, contains('Parecidos'));
        expect(row.message, contains('"Incluir Documento"'));
        for (final file in [
          'erro.html',
          'erro_frame_ifrArvore.html',
          'erro_frame_ifrConteudoVisualizacao.html',
          'erro_candidatos.json',
        ]) {
          expect(
            await File('${row.outputPath}/$file').exists(),
            isTrue,
            reason: file,
          );
        }
        expect(
          await File(
            '${row.outputPath}/erro_frame_ifrConteudoVisualizacao.html',
          ).readAsString(),
          contains('documento_escolher_tipo'),
        );
        final failure =
            jsonDecode(
                  await File(
                    '${row.outputPath}/erro_candidatos.json',
                  ).readAsString(),
                )
                as Map<String, dynamic>;
        expect(failure['target'], 'Incluir Documentos Novos');
        final first = (failure['candidatos'] as List).first as Map;
        expect(first['name'], 'Incluir Documento');
        expect(first['framePath'], ['ifrConteudoVisualizacao']);
        service.dispose();
      },
      timeout: const Timeout(Duration(minutes: 2)),
    );

    test(
      'localizar sem clicar, capturar a página e escolher componente em quadro com nome',
      () async {
        if (!available) {
          markTestSkipped('Edge/Chrome não instalado.');
          return;
        }
        final driver = PuppeteerWebBrowserDriver(
          pageFactory: (_) => Future.value(page),
        );
        await driver.open(
          WebProcess(
            id: 'diag',
            name: 'Diagnóstico',
            url: '$base/procedimento',
          ),
        );
        await driver.navigate("$base/procedimento");
        await visualizacao();
        final located = await driver.locate(
          target: 'Público',
          action: WebAction.check,
          framePath: const ['ifrArvore'],
        );
        final found = (located['found'] as List).cast<Map>();
        expect(found.map((f) => f['selector']), ['#optPublico']);
        expect(found.single['framePath'], ['ifrConteudoVisualizacao']);
        expect(found.single['quadroDaEtapa'], isFalse);
        expect(located['framePathFound'], isTrue);
        final missing = await driver.locate(selector: '#naoExiste');
        expect(missing['found'], isEmpty);
        expect(missing.containsKey('candidates'), isTrue);
        expect(
          await page.evaluate<Object?>('() => window.incluiu ?? null'),
          isNull,
        );

        final files = await driver.capturePage('${directory.path}/captura');
        expect(
          files.map((f) => f.split(RegExp(r'[\\/]')).last),
          containsAll([
            'pagina.html',
            'pagina.png',
            'pagina_frame_ifrArvore.html',
            'pagina_frame_ifrConteudoVisualizacao.html',
          ]),
        );

        final frame = await visualizacao();
        final picking = driver.pick(() => false);
        await frame.waitForSelector('[data-gestor-web-picker="instructions"]');
        await frame.click('$incluir img');
        final element = await picking;
        expect(element.framePath, ['ifrConteudoVisualizacao']);
        expect(element.target, 'Incluir Documento');
        expect(
          await page.evaluate<Object?>('() => window.incluiu ?? null'),
          isNull,
        );
      },
      timeout: const Timeout(Duration(minutes: 2)),
    );
  });

  test(
    'executa campos, seleção, checkbox e envio somente em servidor local',
    () async {
      if (!available) {
        markTestSkipped('Edge/Chrome não instalado.');
        return;
      }
      final driver = PuppeteerWebBrowserDriver(
        pageFactory: (_) => Future.value(page),
      );
      final service = WebProcessService(KeyValueStore(), driver: driver);
      final process = await service.saveProcess({
        'name': 'Cadastro local',
        'url': url,
        'outputDirectory': directory.path,
        'successText': 'Resposta registrada',
        'delayMinMs': 0,
        'delayMaxMs': 0,
        'steps': [
          {
            'id': 'nome',
            'action': 'fill',
            'selector': 'nome',
            'value': '{{nome}}',
          },
          {
            'id': 'telefone',
            'action': 'fill',
            'selector': '#telefone',
            'value': '{{telefone}}',
            'transform': 'digits',
          },
          {
            'id': 'pais',
            'action': 'select',
            'selector': '#pais',
            'value': 'Brasil',
          },
          {'id': 'aceito', 'action': 'check', 'selector': '#aceito'},
          {'id': 'aceito2', 'action': 'check', 'selector': '#aceito'},
          {'id': 'enviar', 'action': 'click', 'selector': '#enviar'},
          {
            'id': 'ler',
            'name': 'protocolo',
            'action': 'read',
            'selector': '#resultado',
          },
        ],
      });
      await service.saveRecord(process.id, {
        'nome': 'Pessoa de teste',
        'telefone': '(34) 99999-0000',
      });
      final result = await service.run(process.id);
      expect(
        result['success'],
        1,
        reason: service.project(process.id).records.single.message,
      );
      expect(posted, [
        {
          'nome': 'Pessoa de teste',
          'telefone': '34999990000',
          'pais': 'BR',
          'aceito': 'sim',
        },
      ]);
      expect(service.project(process.id).records.single.extracted, {
        'protocolo': 'Pessoa de teste',
      });
      expect(
        await File('${result['outputPath']}/registro_001/antes.png').exists(),
        isTrue,
      );
      expect(
        await File('${result['outputPath']}/registro_001/depois.html').exists(),
        isTrue,
      );
      expect(await File('${result['outputPath']}/rede.json').exists(), isTrue);
      service.dispose();
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );

  test(
    'seleção visual captura ID sem acionar o botão nem enviar o formulário',
    () async {
      if (!available) {
        markTestSkipped('Edge/Chrome não instalado.');
        return;
      }
      final driver = PuppeteerWebBrowserDriver(
        pageFactory: (_) => Future.value(page),
      );
      await driver.open(
        WebProcess(id: 'picker', name: 'Seleção local', url: url),
      );
      final picking = driver.pick(() => false);
      await page.waitForSelector('[data-gestor-web-picker="instructions"]');
      await page.click('#enviar');
      final element = await picking;
      expect(element.selector, '#enviar');
      expect(element.tag, 'button');
      expect(element.framePath, isEmpty);
      expect(posted, isEmpty);
      expect(page.url, contains('/form'));
      final pickingDiv = driver.pick(() => false);
      await page.waitForSelector('[data-gestor-web-picker="instructions"]');
      await page.click('#acao-div');
      expect((await pickingDiv).role, 'button');
      expect(
        await page.evaluate<bool>('() => window.disparou === true'),
        isFalse,
      );
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );

  test(
    'seleção em iframe e anexo oculto funcionam sem enviar dados',
    () async {
      if (!available) {
        markTestSkipped('Edge/Chrome não instalado.');
        return;
      }
      final driver = PuppeteerWebBrowserDriver(
        pageFactory: (_) => Future.value(page),
      );
      await driver.open(
        WebProcess(id: 'iframe', name: 'Quadro local', url: url),
      );
      final frame = page.frames.firstWhere((f) => f.parentFrame != null);
      final picking = driver.pick(() => false);
      await frame.waitForSelector('[data-gestor-web-picker="instructions"]');
      await frame.click('#interno');
      final element = await picking;
      expect(element.selector, '#interno');
      expect(element.framePath, [0]);
      await driver.perform(
        WebStep(
          id: 'fill',
          action: WebAction.fill,
          selector: element.selector,
          framePath: element.framePath,
        ),
        'Texto no quadro',
      );
      expect(
        await frame.evaluate<String>(
          '() => document.querySelector("#interno").value',
        ),
        'Texto no quadro',
      );
      final file = File('${directory.path}/anexo.txt');
      await file.writeAsString('Arquivo de teste');
      await driver.perform(
        const WebStep(
          id: 'upload',
          action: WebAction.upload,
          selector: '#anexo',
        ),
        file.path,
      );
      expect(
        await page.evaluate<String>(
          '() => document.querySelector("#anexo").files[0].name',
        ),
        'anexo.txt',
      );
      expect(posted, isEmpty);
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );

  test(
    'Esc cancela a escolha de elemento e remove o seletor visual',
    () async {
      if (!available) {
        markTestSkipped('Edge/Chrome não instalado.');
        return;
      }
      final driver = PuppeteerWebBrowserDriver(
        pageFactory: (_) => Future.value(page),
      );
      await driver.open(
        WebProcess(id: 'cancel', name: 'Seleção local', url: url),
      );
      final picking = driver.pick(() => false);
      final expectation = expectLater(
        picking,
        throwsA(
          isA<CommandException>().having((e) => e.code, 'code', 'cancelado'),
        ),
      );
      await page.waitForSelector('[data-gestor-web-picker="instructions"]');
      await page.evaluate(
        '() => document.dispatchEvent(new KeyboardEvent("keydown", {key:"Escape",bubbles:true}))',
      );
      await expectation;
      expect(
        await page.$OrNull('[data-gestor-web-picker="instructions"]'),
        isNull,
      );
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );

  test(
    'reconectado a um navegador já aberto, a captura guarda o HTML da página',
    () async {
      if (!available) {
        markTestSkipped('Edge/Chrome não instalado.');
        return;
      }
      // Como no Gestor: navegador do perfil aberto pelo BrowserService. Uma
      // conexão anterior (o Gestor antes de atualizar, outra ferramenta) usa
      // a aba e sai, deixando o seu mundo utilitário na página.
      final profile = '${directory.path}/perfil_reconexao';
      // Start blank, then navigate once through the first connection. Racing
      // two navigations during Edge startup makes the fixture nondeterministic.
      final edge =
          await Process.start((await BrowserService.findExecutable())!, [
            '--remote-debugging-port=0',
            '--user-data-dir=$profile',
            '--headless=new',
            '--no-first-run',
            'about:blank',
          ]);
      unawaited(edge.stdout.drain<void>());
      unawaited(edge.stderr.drain<void>());
      addTearDown(() {
        edge.kill();
      });
      for (var i = 0; i < 80; i++) {
        if (await File('$profile/DevToolsActivePort').exists()) break;
        await Future<void>.delayed(const Duration(milliseconds: 250));
      }
      final anterior = await BrowserService.open(
        profileDir: profile,
        headless: true,
      );
      final aba = await BrowserService.firstPage(anterior);
      await aba.bringToFront();
      // A conexão anterior estabelece a página da fixture antes de sair.
      // O Edge pode manter uma aba inicial vazia durante a inicialização.
      await aba.goto('$base/sei', wait: Until.domContentLoaded);
      expect(
        await aba.evaluate<String>('document.body.innerHTML'),
        contains('Requerimento'),
        reason: 'Main world should see the fixture at ${aba.url}',
      );
      await aba.waitForSelector(
        '#arvore',
        timeout: const Duration(seconds: 20),
      );
      expect(await aba.content, contains('Requerimento'));
      anterior.disconnect();

      final nova = await BrowserService.open(
        profileDir: profile,
        headless: true,
      );
      try {
        final pagina = await BrowserService.firstPage(nova);
        // Navegação com redirecionamento por script: o HTML continua legível.
        await pagina.goto('$base/inicio', wait: Until.domContentLoaded);
        await Future<void>.delayed(const Duration(seconds: 2));
        expect(
          await pagina.content.timeout(const Duration(seconds: 6)),
          contains('Requerimento'),
        );
        final service = WebProcessService(
          KeyValueStore(),
          driver: PuppeteerWebBrowserDriver(pageFactory: (_) async => pagina),
          stepGrace: const Duration(seconds: 5),
          captureLimit: const Duration(seconds: 20),
        );
        final item = await service.saveProcess({
          'name': 'Reconectado',
          'url': '$base/sei',
          'outputDirectory': directory.path,
          'delayMinMs': 0,
          'delayMaxMs': 0,
          'steps': [
            {'id': 'ler', 'action': 'read', 'selector': '#arvore'},
          ],
        });
        await service.saveRecord(item.id, {'nome': 'Pessoa de teste'});
        final result = await service.run(item.id);
        final row = service.project(item.id).records.single;
        expect(result['success'], 1, reason: row.message);
        expect(service.log.join(' '), isNot(contains('indisponível')));
        for (final file in ['antes.html', 'depois.html']) {
          final html = File('${row.outputPath}/$file');
          expect(await html.exists(), isTrue, reason: file);
          expect(await html.readAsString(), contains('Requerimento'));
        }
        service.dispose();
      } finally {
        await nova.close();
        edge.kill();
      }
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );

  group('avisos do site e execução pelo agente', () {
    late Page own;
    late WebProcessService service;
    setUp(() async {
      if (!available) return;
      // Aba própria: os avisos são respondidos pelo driver deste teste.
      own = await browser.newPage();
      service = WebProcessService(
        KeyValueStore(),
        driver: PuppeteerWebBrowserDriver(pageFactory: (_) async => own),
        stepGrace: const Duration(seconds: 5),
      );
    });
    tearDown(() async {
      if (!available) return;
      service.stop();
      await service.waitIdle(const Duration(seconds: 20));
      service.dispose();
      await own.close();
    });

    Future<WebProcess> process(
      String path,
      List<Map<String, Object?>> steps,
    ) async {
      final item = await service.saveProcess({
        'name': 'Avisos',
        'url': '$base$path',
        'outputDirectory': directory.path,
        'delayMinMs': 0,
        'delayMaxMs': 0,
        'steps': steps,
      });
      await service.saveRecord(item.id, {'nome': 'Pessoa de teste'});
      return service.project(item.id);
    }

    test(
      'alert é fechado com OK, confirm responde Cancelar ou OK conforme a etapa e nada trava',
      () async {
        if (!available) {
          markTestSkipped('Edge/Chrome não instalado.');
          return;
        }
        final item = await process('/aviso?inicio=1', [
          {'id': 'salvar', 'action': 'click', 'selector': '#salvar'},
          {
            'id': 'depois',
            'action': 'waitText',
            'selector': '#r',
            'value': 'depois do aviso',
            'timeoutSeconds': 10,
          },
          {'id': 'excluir_nao', 'action': 'click', 'selector': '#excluir'},
          {
            'id': 'mantido',
            'action': 'waitText',
            'selector': '#r',
            'value': 'mantido',
            'timeoutSeconds': 10,
          },
          {
            'id': 'excluir_sim',
            'action': 'click',
            'selector': '#excluir',
            'acceptDialog': true,
          },
          {
            'id': 'excluido',
            'action': 'waitText',
            'selector': '#r',
            'value': 'excluído',
            'timeoutSeconds': 10,
          },
        ]);
        final watch = Stopwatch()..start();
        final result = await service.run(item.id);
        final row = service.project(item.id).records.single;
        expect(result['success'], 1, reason: row.message);
        expect(watch.elapsed, lessThan(const Duration(seconds: 60)));
        final log = service.log.join('\n');
        expect(
          log,
          contains(
            'o site mostrou o aviso "Informe o nível de acesso." (fechei com OK)',
          ),
        );
        expect(log, contains('"Confirma a exclusão?" e respondi Cancelar'));
        expect(log, contains('respondi OK, como a etapa pede'));
        expect(log, contains('Sessão: aviso ao abrir'));
        final folder = '${result['outputPath']}/registro_001';
        expect(await File('$folder/antes.png').exists(), isTrue);
        expect(await File('$folder/depois.html').exists(), isTrue);
      },
      timeout: const Timeout(Duration(minutes: 2)),
    );

    test(
      'aviso de validação aparece na mensagem de erro da etapa seguinte',
      () async {
        if (!available) {
          markTestSkipped('Edge/Chrome não instalado.');
          return;
        }
        final item = await process('/aviso', [
          {'id': 'validar', 'action': 'click', 'selector': '#validar'},
          {
            'id': 'conferir',
            'action': 'waitText',
            'selector': '#r',
            'value': 'salvo',
            'timeoutSeconds': 2,
          },
        ]);
        final result = await service.run(item.id);
        expect(result['failed'], 1);
        final row = service.project(item.id).records.single;
        expect(row.failedStepId, 'conferir');
        expect(
          row.message,
          contains('O site mostrou: "Preencha o campo Especificação."'),
        );
      },
      timeout: const Timeout(Duration(minutes: 2)),
    );

    test(
      'pelo comando do agente a execução segue em segundo plano e o status mostra o fim',
      () async {
        if (!available) {
          markTestSkipped('Edge/Chrome não instalado.');
          return;
        }
        final item = await process('/lento', [
          {
            'id': 'pronto',
            'action': 'waitText',
            'selector': '#r',
            'value': 'pronto',
            'timeoutSeconds': 20,
          },
          {
            'id': 'ler',
            'action': 'read',
            'selector': '#r',
            'saveAs': 'situacao',
          },
        ]);
        final commands = {
          for (final command in webProcessCommands(service))
            command.id: command,
        };
        final started = await commands['acoesWeb.executarProcesso']!.run({
          'processId': item.id,
          'waitSeconds': 1,
        }, CommandOrigin.agent);
        expect(started.data['running'], isTrue);
        expect(service.busy, isTrue);
        final done = await commands['acoesWeb.status']!.run({
          'waitSeconds': 60,
        }, CommandOrigin.agent);
        expect(done.data['busy'], isFalse);
        expect((done.data['lastRun'] as Map)['success'], 1);
        expect(
          service.project(item.id).records.single.values['situacao'],
          'pronto',
        );
      },
      timeout: const Timeout(Duration(minutes: 2)),
    );

    test(
      'Parar pelo agente interrompe na hora uma espera longa no navegador',
      () async {
        if (!available) {
          markTestSkipped('Edge/Chrome não instalado.');
          return;
        }
        final item = await process('/lento', [
          {
            'id': 'nunca',
            'action': 'waitText',
            'selector': '#r',
            'value': 'texto que não aparece',
            'timeoutSeconds': 120,
          },
        ]);
        final commands = {
          for (final command in webProcessCommands(service))
            command.id: command,
        };
        final started = await commands['acoesWeb.executarProcesso']!.run({
          'processId': item.id,
          'waitSeconds': 2,
        }, CommandOrigin.agent);
        expect(started.data['running'], isTrue);
        final watch = Stopwatch()..start();
        final stop = await commands['acoesWeb.parar']!.run({
          'waitSeconds': 30,
        }, CommandOrigin.agent);
        expect(stop.data['stopped'], isTrue);
        expect(watch.elapsed, lessThan(const Duration(seconds: 30)));
        final row = service.project(item.id).records.single;
        expect(row.status, 'review');
        expect(row.failedStepId, 'nunca');
      },
      timeout: const Timeout(Duration(minutes: 2)),
    );
    test(
      'etapa abandonada por Parar não clica quando o botão aparece depois',
      () async {
        if (!available) {
          markTestSkipped('Edge/Chrome não instalado.');
          return;
        }
        final item = await process('/tardio', [
          {
            'id': 'enviar',
            'action': 'click',
            'selector': '#tardio',
            'timeoutSeconds': 30,
          },
        ]);
        final commands = {
          for (final command in webProcessCommands(service))
            command.id: command,
        };
        final started = await commands['acoesWeb.executarProcesso']!.run({
          'processId': item.id,
          'waitSeconds': 1,
        }, CommandOrigin.agent);
        expect(started.data['running'], isTrue);
        final stop = await commands['acoesWeb.parar']!.run({
          'waitSeconds': 10,
        }, CommandOrigin.agent);
        expect(stop.data['stopped'], isTrue);
        // O botão aparece 4 s depois de abrir a página; a busca abandonada
        // não pode clicar nele.
        await Future<void>.delayed(const Duration(seconds: 6));
        expect(
          await own.evaluate<bool>('() => !!document.getElementById("tardio")'),
          isTrue,
        );
        expect(
          await own.evaluate<bool>('() => window.clicou === true'),
          isFalse,
        );
        expect(service.project(item.id).records.single.failedStepId, 'enviar');
      },
      timeout: const Timeout(Duration(minutes: 2)),
    );
    test(
      'quadro interno que navega sozinho continua acessível (Incluir Documento depois da pesquisa)',
      () async {
        if (!available) {
          markTestSkipped('Edge/Chrome não instalado.');
          return;
        }
        final item = await process('/visualizacao', [
          {
            'id': 'ler_antes',
            'action': 'read',
            'selector': '#aviso',
            'framePath': ['ifrConteudoVisualizacao'],
          },
          {
            'id': 'incluir_documento',
            'action': 'click',
            'selector': '#divArvoreAcoes a[href*="documento_escolher_tipo"]',
            'target': 'Incluir Documento',
            'framePath': ['ifrConteudoVisualizacao'],
            'timeoutSeconds': 15,
          },
        ]);
        final result = await service.run(item.id);
        final row = service.project(item.id).records.single;
        expect(result['success'], 1, reason: row.message);
        expect(row.extracted['ler_antes'], 'Carregando...');
        expect(await own.evaluate<int>('() => window.incluiu || 0'), 1);
      },
      timeout: const Timeout(Duration(minutes: 2)),
    );
  });
}
