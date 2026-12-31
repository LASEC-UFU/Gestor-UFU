import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:gestor_ufu/modules/contas/widgets/contas_header_controls.dart';
import 'package:gestor_ufu/platform/shell/module_scaffold.dart';
import 'package:gestor_ufu/presentation/controllers/theme_controller.dart';

void main() {
  for (final width in [1916.0, 1280.0]) {
    testWidgets('identidade e ações compartilham uma faixa em $width px', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.physicalSize = Size(width, 500);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      var editing = false;
      var actionsVisible = true;
      await tester.pumpWidget(
        ChangeNotifierProvider(
          create: (_) => ThemeController(isLight: true),
          child: MaterialApp(
            home: StatefulBuilder(
              builder: (context, update) => ModuleScaffold(
                moduleId: 'contas',
                title: 'Contas Pessoais',
                subtitle: 'Gerencie suas informações financeiras e pessoais',
                titleIcon: const ContasWalletIcon(),
                actionsMaxWidthFactor: 0.7,
                showTerm: false,
                onBack: () {},
                actions: [
                  ContasHeaderModes(
                    editing: editing,
                    onChanged: (value) => update(() => editing = value),
                  ),
                  ContasActionsToggle(
                    visible: actionsVisible,
                    onPressed: () =>
                        update(() => actionsVisible = !actionsVisible),
                  ),
                  for (final icon in [
                    Icons.file_download_outlined,
                    Icons.format_paint_outlined,
                    Icons.folder_outlined,
                  ])
                    IconButton(icon: Icon(icon), onPressed: () {}),
                  const SizedBox(
                    width: 190,
                    child: TextField(
                      decoration: InputDecoration(
                        hintText: 'Buscar em Contas pessoais',
                        isDense: true,
                        prefixIcon: Icon(Icons.search, size: 19),
                      ),
                    ),
                  ),
                ],
                body: const SizedBox.expand(),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Contas Pessoais'), findsOneWidget);
      expect(find.byType(ModuleHeader), findsOneWidget);
      expect(find.byType(ContasWalletIcon), findsOneWidget);
      final wallet = tester.getRect(find.byType(ContasWalletIcon));
      final modes = tester.getRect(find.byType(ContasHeaderModes));
      final search = tester.getRect(find.byType(TextField));
      expect(wallet.center.dy, closeTo(modes.center.dy, 1));
      expect(search.center.dy, closeTo(modes.center.dy, 1));
      expect(tester.getSize(find.byType(ModuleHeader)).height, lessThan(100));
      await tester.tap(find.byTooltip('Recolher barra de ações'));
      await tester.pumpAndSettle();
      expect(actionsVisible, isFalse);
      expect(find.byTooltip('Mostrar barra de ações'), findsOneWidget);
      await tester.tap(find.byTooltip('Mostrar barra de ações'));
      await tester.pumpAndSettle();
      expect(actionsVisible, isTrue);
      await tester.tap(find.text('Edição'));
      await tester.pumpAndSettle();
      expect(editing, isTrue);
      expect(
        tester
            .widget<SegmentedButton<bool>>(find.byType(SegmentedButton<bool>))
            .selected,
        {true},
      );
      await tester.tap(find.text('Visualização'));
      await tester.pumpAndSettle();
      expect(editing, isFalse);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('modo fica desabilitado enquanto o editor carrega', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: ContasHeaderModes(editing: false, onChanged: null),
        ),
      ),
    );
    await tester.tap(find.text('Edição'));
    await tester.pumpAndSettle();
    final modes = tester.widget<SegmentedButton<bool>>(
      find.byType(SegmentedButton<bool>),
    );
    expect(modes.selected, {false});
    expect(modes.onSelectionChanged, isNull);
  });
}
