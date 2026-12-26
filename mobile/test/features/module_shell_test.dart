import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/features/navigation/module_shell.dart';

void main() {
  testWidgets(
    'uses lateral navigation and reclaims the header while scrolling',
    (tester) async {
      var selected = -1;
      final controller = ScrollController();
      await tester.pumpWidget(
        MaterialApp(
          home: ModuleShell(
            pageKey: 'module',
            selectedIndex: 0,
            onDestinationSelected: (value) => selected = value,
            header: AppBar(
              primary: false,
              title: const Text('Módulo'),
              leading: Builder(
                builder: (context) => IconButton(
                  tooltip: 'Abrir menu',
                  onPressed: () => Scaffold.of(context).openDrawer(),
                  icon: const Icon(Icons.menu),
                ),
              ),
            ),
            destinations: const [
              NavigationDestination(icon: Icon(Icons.home), label: 'Início'),
              NavigationDestination(icon: Icon(Icons.apps), label: 'Módulos'),
            ],
            body: ListView.builder(
              controller: controller,
              itemCount: 100,
              itemBuilder: (_, index) =>
                  SizedBox(height: 60, child: Text('Linha $index')),
            ),
          ),
        ),
      );
      expect(find.byType(NavigationBar), findsNothing);
      expect(find.byTooltip('Mostrar navegação'), findsNothing);
      await tester.drag(find.byType(ListView), const Offset(0, -300));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Mostrar navegação'), findsOneWidget);
      await tester.drag(find.byType(ListView), const Offset(0, 150));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Mostrar navegação'), findsNothing);
      await tester.tap(find.byTooltip('Abrir menu'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Módulos'));
      await tester.pumpAndSettle();
      expect(selected, 1);
      // Programmatic jumps do not hide controls while opening a module.
      controller.jumpTo(2000);
      await tester.pumpAndSettle();
      expect(find.byTooltip('Mostrar navegação'), findsNothing);
      await tester.pumpWidget(const SizedBox());
      controller.dispose();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'a narrow WebView scroll signal can hide and restore the same header',
    (tester) async {
      ModuleScrollScope? scope;
      await tester.pumpWidget(
        MaterialApp(
          home: ModuleShell(
            pageKey: 'contas',
            selectedIndex: 0,
            onDestinationSelected: (_) {},
            header: AppBar(primary: false, title: const Text('Contas')),
            destinations: const [
              NavigationDestination(icon: Icon(Icons.apps), label: 'Módulos'),
            ],
            body: Builder(
              builder: (context) {
                scope = ModuleScrollScope.maybeOf(context);
                return const Text('Painel');
              },
            ),
          ),
        ),
      );
      final originalPanel = tester.element(find.text('Painel'));
      scope!.onScroll(32);
      await tester.pumpAndSettle();
      expect(find.byTooltip('Mostrar navegação'), findsOneWidget);
      expect(tester.element(find.text('Painel')), same(originalPanel));
      scope!.onScroll(-32);
      await tester.pumpAndSettle();
      expect(find.byTooltip('Mostrar navegação'), findsNothing);
    },
  );
}
