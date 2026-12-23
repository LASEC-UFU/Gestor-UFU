import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:puppeteer/puppeteer.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:gestor_ufu/modules/inserir_documentos_sei/application/web_browser_driver.dart';
import 'package:gestor_ufu/modules/inserir_documentos_sei/application/web_process_service.dart';
import 'package:gestor_ufu/modules/inserir_documentos_sei/application/web_recovery_service.dart';
import 'package:gestor_ufu/platform/services/browser_service.dart';
import 'package:gestor_ufu/platform/services/key_value_store.dart';
import 'web_recovery_test.dart' show RecoveryAi;

/// Full executor + real headless Edge + HTTP server + persistent store.
/// Only the model transport is deterministic; no academic sites are touched.
void main() {
  late HttpServer server;
  late Browser browser;
  late Page page;
  late Directory directory;
  late String base;
  late WebProcessService service;
  late RecoveryAi ai;
  late KeyValueStore store;
  var posts = 0;
  final html = <String, String>{};
  setUpAll(() async {
    final executable = await BrowserService.findExecutable();
    if (executable == null) {
      throw StateError('Real browser required for recovery integration tests.');
    }
    directory = await Directory.systemTemp.createTemp(
      'gestor_recovery_browser_',
    );
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    base = 'http://127.0.0.1:${server.port}';
    server.listen((r) async {
      r.response.headers.contentType = ContentType.html;
      if (r.uri.path == '/save') {
        posts++;
        r.response.write('OK');
      } else {
        r.response.write(
          html[r.uri.path] ?? '<html><body>Fixture</body></html>',
        );
      }
      await r.response.close();
    });
    browser = await puppeteer.launch(
      executablePath: executable,
      headless: true,
      userDataDir: '${directory.path}/profile',
      defaultViewport: DeviceViewport(width: 1000, height: 750),
    );
  });
  tearDownAll(() async {
    await browser.close();
    await server.close(force: true);
    await directory.delete(recursive: true);
  });
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    posts = 0;
    html.clear();
    page = await browser.newPage();
    ai = RecoveryAi();
    store = KeyValueStore();
    service = WebProcessService(
      store,
      driver: PuppeteerWebBrowserDriver(pageFactory: (_) async => page),
      ai: ai,
      delay: (_) async {},
      stepGrace: const Duration(seconds: 1),
    );
    await service.load();
  });
  tearDown(() async {
    service.dispose();
    await page.close();
  });

  String form({
    String button = 'Salvar cadastro',
    String id = 'new',
    bool modal = false,
  }) =>
      '''
    <html><body><form id="cadastro" onsubmit="return false">
      ${modal ? '<dialog open>' : ''}
      <button type="button" id="$id" onclick="fetch('/save',{method:'POST'}).then(()=>document.querySelector('#done').textContent='Registrado')">$button</button>
      ${modal ? '</dialog>' : ''}
      <output id="done"></output></form></body></html>''';

  Future<String> create({
    String path = '/form',
    Map<String, dynamic> step = const {},
    String name = 'Fixture',
  }) async => (await service.saveProcess({
    'name': name,
    'url': '$base$path',
    'outputDirectory': directory.path,
    'captureArtifacts': false,
    'delayMinMs': 0,
    'delayMaxMs': 0,
    'steps': [
      {
        'id': 'save',
        'action': 'click',
        'selector': '#old',
        'target': 'Cadastrar',
        'timeoutSeconds': 1,
        'postcondition': {'selector': '#done', 'text': 'Registrado'},
        ...step,
      },
    ],
  })).id;

  test(
    'real DOM: changed ID and button text recover, complete and learn across processes',
    () async {
      html['/form'] = form();
      final id = await create();
      final result = await service.run(id);
      expect(result['success'], 1, reason: service.log.join('\n'));
      expect(posts, 1);
      expect(ai.calls, 1);
      expect(service.project(id).steps.single.selector, '#new');
      await service.run(id, restart: true);
      expect(posts, 2);
      expect(ai.calls, 1);
      final other = await create(name: 'Other process');
      await service.run(other);
      expect(posts, 3);
      expect(ai.calls, 1);
      final persisted = WebProcessService(
        store,
        driver: service.driver,
        ai: ai,
      );
      await persisted.load();
      expect(persisted.project(other).steps.single.selector, '#new');
      persisted.dispose();
    },
    timeout: const Timeout(Duration(seconds: 40)),
  );

  test(
    'changed CSS class is recovered from observed equivalent control',
    () async {
      html['/form'] = form(id: 'new');
      final id = await create(step: {'selector': '.old-save'});
      expect((await service.run(id))['success'], 1);
      expect(posts, 1);
    },
  );
  test('changed input label and ID preserve supplied value', () async {
    html['/form'] =
        '''<html><body><form id="cadastro"><label for="new">Nome completo</label>
      <input id="new" oninput="document.querySelector('#done').textContent=this.value">
      <output id="done"></output></form></body></html>''';
    final id = await create(
      step: {
        'action': 'fill',
        'target': 'Nome antigo',
        'value': 'Pessoa ficticia',
        'postcondition': {'selector': '#done', 'text': 'Pessoa ficticia'},
      },
    );
    expect(
      (await service.run(id))['success'],
      1,
      reason: service.log.join('\n'),
    );
    expect(await page.$eval('#new', 'el=>el.value'), 'Pessoa ficticia');
  });
  test(
    'delayed component is handled by conventional locator, without AI',
    () async {
      html['/form'] = '''<html><body><output id="done"></output><script>
      setTimeout(()=>{const b=document.createElement('button');b.id='old';b.innerText='Cadastrar';
      b.onclick=()=>document.querySelector('#done').textContent='Registrado';document.body.append(b)},350);
      </script></body></html>''';
      final id = await create();
      expect((await service.run(id))['success'], 1);
      expect(ai.calls, 0);
    },
  );
  test(
    'expected button inside modal is recovered with same postcondition',
    () async {
      html['/form'] = form(modal: true);
      final id = await create();
      expect(
        (await service.run(id))['success'],
        1,
        reason: service.log.join('\n'),
      );
      expect(posts, 1);
    },
  );
  test(
    'intermediate navigation and recreated iframe retain correct postcondition scope',
    () async {
      html['/start'] =
          '<html><body><script>location.replace("/nested")</script></body></html>';
      html['/nested'] =
          '<html><body><iframe id="newFrame" src="/form"></iframe></body></html>';
      html['/form'] = form();
      final id = await create(
        path: '/start',
        step: {
          'framePath': ['removedFrame'],
          'postcondition': {
            'selector': '#done',
            'text': 'Registrado',
            'framePath': ['newFrame'],
          },
        },
      );
      expect(
        (await service.run(id))['success'],
        1,
        reason: service.log.join('\n'),
      );
      expect(posts, 1);
      expect(service.project(id).steps.single.framePath, ['newFrame']);
    },
  );
  test(
    'a postcondition from the wrong iframe cannot falsely confirm an operation',
    () async {
      html['/form'] =
          '<html><body><output id="done">Registrado</output></body></html>';
      html['/nested'] =
          '<html><body><iframe id="child" src="/form"></iframe></body></html>';
      await page.goto('$base/nested');
      final driver = PuppeteerWebBrowserDriver(pageFactory: (_) async => page);
      final id = await create(path: '/nested');
      await driver.open(service.project(id));
      final post = service.project(id).steps.single.postcondition!;
      expect(await driver.verifyPostcondition(post, 'Registrado'), false);
    },
  );
  test(
    'SEI text-type password prevents recovery and credential captures',
    () async {
      html['/form'] =
          '''<html><body><label for="pwdSenha">Senha</label><input id="pwdSenha" type="text" value="fixture-secret">
      <button id="new">Salvar cadastro</button></body></html>''';
      final id = await create();
      await service.run(id);
      expect(ai.calls, 0);
      expect(posts, 0);
      final step = service.project(id).steps.single;
      final observation = await service.driver.recoveryObservation(step);
      expect(observation['authentication'], true);
      expect(jsonEncode(observation), isNot(contains('fixture-secret')));
      final capture = Directory('${directory.path}/credential_capture');
      await service.driver.capturePage(capture.path);
      expect(capture.listSync().whereType<File>(), isEmpty);
    },
  );
  test(
    'failed validation never sends a second POST and never learns',
    () async {
      html['/form'] = form();
      final id = await create(
        step: {
          'postcondition': {
            'selector': '#done',
            'text': 'Other result',
            'timeoutSeconds': 1,
          },
        },
      );
      await service.run(id);
      expect(posts, 1);
      expect(
        await store.keys('${WebRecoveryService.prefix}knowledge.'),
        isEmpty,
      );
      expect(service.project(id).records.single.status, 'review');
      final row = service.project(id).records.single;
      await service.run(id, resume: true, recordIds: [row.id]);
      expect(posts, 1);
    },
  );
}
