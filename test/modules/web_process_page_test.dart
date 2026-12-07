import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:gestor_ufu/app/installed_modules.dart';
import 'package:gestor_ufu/modules/inserir_documentos_sei/application/web_process_service.dart';
import 'package:gestor_ufu/modules/inserir_documentos_sei/domain/web_process.dart';
import 'package:gestor_ufu/modules/inserir_documentos_sei/pages/rich_text_preview.dart';
import 'package:gestor_ufu/modules/inserir_documentos_sei/pages/web_process_page.dart';
import 'package:gestor_ufu/platform/module/module_registry.dart';
import 'package:gestor_ufu/platform/services/key_value_store.dart';
import 'package:gestor_ufu/presentation/controllers/theme_controller.dart';
import 'web_process_test.dart' show FakeWebBrowser;

void main() {
  testWidgets('interface cria processo, ação com ID/valor e registro do lote', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    ModuleRegistry.instance.clear();
    installModules();
    addTearDown(ModuleRegistry.instance.clear);
    tester.view.physicalSize = const Size(1440, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final browser = FakeWebBrowser();
    final service = WebProcessService(KeyValueStore(), driver: browser);
    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => ThemeController(isLight: true),
        child: MaterialApp(home: WebProcessPage(service: service)),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Criar Ações na Web'), findsOneWidget);
    await tester.tap(find.text('Novo processo').first);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byType(TextFormField).at(0),
      'Processo pela interface',
    );
    await tester.enterText(
      find.byType(TextFormField).at(1),
      'https://example.com/form',
    );
    await tester.tap(find.text('Salvar processo'));
    await tester.pumpAndSettle();
    expect(service.projects.single.name, 'Processo pela interface');
    await tester.tap(find.text('Etapas'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Adicionar ação'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).at(0), 'Preencher nome');
    await tester.enterText(find.byType(TextFormField).at(1), '#nome');
    await tester.enterText(find.byType(TextFormField).at(2), '{{nome}}');
    await tester.tap(find.text('Salvar ação'));
    await tester.pumpAndSettle();
    expect(service.projects.single.steps.single.selector, '#nome');
    expect(service.projects.single.steps.single.value, '{{nome}}');
    await tester.tap(find.text('Dados do lote'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Novo registro'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'Pessoa de teste');
    await tester.tap(find.text('Salvar registro'));
    await tester.pumpAndSettle();
    expect(service.projects.single.records.single.values, {
      'nome': 'Pessoa de teste',
    });
    expect(browser.opens, 0);
    expect(browser.actions, isEmpty);
    await tester.tap(find.text('Configuração'));
    await tester.pumpAndSettle();
    expect(find.text('Usar modelo Palmelo'), findsNothing);
    await tester.tap(find.text('Usar processo como modelo'));
    await tester.pumpAndSettle();
    expect(find.text('Processo existente'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, 'Outro processo');
    await tester.tap(find.text('Criar processo'));
    await tester.pumpAndSettle();
    expect(service.projects, hasLength(2));
    expect(service.projects.last.name, 'Outro processo');
    expect(service.projects.last.records, isEmpty);
    expect(service.projects.last.steps.single.selector, '#nome');
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    service.dispose();
  });

  testWidgets(
    'etapa Pressionar tecla escolhe a tecla numa lista, sem seletor',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      ModuleRegistry.instance.clear();
      installModules();
      addTearDown(ModuleRegistry.instance.clear);
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final service = WebProcessService(
        KeyValueStore(),
        driver: FakeWebBrowser(),
      );
      await tester.runAsync(
        () => service.saveProcess({
          'name': 'Teclas',
          'url': 'https://example.com/sei',
        }),
      );
      await tester.pumpWidget(
        ChangeNotifierProvider(
          create: (_) => ThemeController(isLight: true),
          child: MaterialApp(home: WebProcessPage(service: service)),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Etapas'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Adicionar ação'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(WebAction.fill.label));
      await tester.pumpAndSettle();
      await tester.tap(find.text(WebAction.key.label).last);
      await tester.pumpAndSettle();
      expect(
        find.text('Componente que recebe a tecla (opcional)'),
        findsOneWidget,
      );
      await tester.tap(find.text('Enter'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Seta para baixo').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Salvar ação'));
      await tester.pumpAndSettle();
      final step = service.projects.single.steps.single;
      expect(step.action, WebAction.key);
      expect(step.value, 'ArrowDown');
      expect(step.selector, isEmpty);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      service.dispose();
    },
  );

  testWidgets(
    'modelo do documento: prévia, campos ausentes, edição e registro aguardando revisão',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      ModuleRegistry.instance.clear();
      installModules();
      addTearDown(ModuleRegistry.instance.clear);
      tester.view.physicalSize = const Size(1440, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final service = WebProcessService(
        KeyValueStore(),
        driver: FakeWebBrowser(),
      );
      await tester.runAsync(() async {
        final item = await service.saveProcess({
          'name': 'Requerimento',
          'url': 'https://example.com/sei',
          'documentTemplate':
              '<p class="Texto_Centralizado"><strong>{{nome}}</strong></p><p>{{sala}}</p>',
          'steps': [
            {'id': 'texto', 'action': 'fillEditor', 'window': 'nova'},
          ],
        });
        await service.saveRecord(item.id, {'nome': 'Pessoa A'});
        final row = service.project(item.id).records.single;
        await KeyValueStore().writeJson(WebProcessService.key, [
          {
            ...service.project(item.id).toJson(),
            'records': [
              {...row.toJson(), 'status': 'awaiting'},
            ],
          },
        ]);
      });
      await tester.pumpWidget(
        ChangeNotifierProvider(
          create: (_) => ThemeController(isLight: true),
          child: MaterialApp(
            // Como o AppTheme: OutlinedButton com largura mínima infinita.
            theme: ThemeData(
              outlinedButtonTheme: OutlinedButtonThemeData(
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(double.infinity, 48),
                ),
              ),
            ),
            home: WebProcessPage(service: service),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Modelo do documento'), findsOneWidget);
      final title = tester.getSize(find.text('Modelo do documento'));
      expect(title.width, greaterThan(100), reason: 'título espremido');
      expect(title.height, lessThan(40), reason: 'título em várias linhas');
      expect(find.text('{{sala}}'), findsWidgets);
      expect(
        find.textContaining('Registros sem campos do modelo'),
        findsOneWidget,
      );
      expect(find.textContaining('Pessoa A: sala'), findsOneWidget);
      expect(find.byType(RichTextPreview), findsOneWidget);

      await tester.tap(find.text('Editar modelo'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, 'HTML do modelo'),
        '<p class="Texto_Alinhado_Esquerda"><strong>Nome:</strong> {{nome}}</p>',
      );
      await tester.pumpAndSettle();
      expect(find.text('Campos usados: nome'), findsOneWidget);
      await tester.tap(find.text('Salvar modelo'));
      await tester.pumpAndSettle();
      expect(
        service.projects.single.documentTemplate,
        '<p class="Texto_Alinhado_Esquerda"><strong>Nome:</strong> {{nome}}</p>',
      );
      expect(
        find.textContaining('Registros sem campos do modelo'),
        findsNothing,
      );

      await tester.tap(find.text('Etapas'));
      await tester.pumpAndSettle();
      expect(find.textContaining('nova aba · sem salvar'), findsOneWidget);
      expect(
        find.textContaining('Modelo do documento do processo'),
        findsOneWidget,
      );

      await tester.tap(find.text('Dados do lote'));
      await tester.pumpAndSettle();
      expect(find.text('Aguardando revisão/assinatura'), findsOneWidget);
      await tester.tap(find.byType(PopupMenuButton<String>).last);
      await tester.pumpAndSettle();
      await tester.tap(
        find.text('Marcar como concluído (revisado e assinado)'),
      );
      await tester.pumpAndSettle();
      expect(service.projects.single.records.single.status, 'success');
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      service.dispose();
    },
  );
}
