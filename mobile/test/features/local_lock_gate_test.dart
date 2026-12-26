import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/core/security/local_app_lock.dart';
import 'package:mobile/features/security/local_lock_gate.dart';
import '../core/local_app_lock_test.dart' show FakeBiometrics, fakeDerive;

void main() {
  testWidgets(
    'covers every route on lock and preserves the open module after unlock',
    (tester) async {
      String? stored;
      final lock = LocalAppLock(
        read: () async => stored,
        write: (value) async {
          stored = value;
        },
        biometrics: FakeBiometrics(),
        derive: fakeDerive,
      );
      await lock.initialize();
      final navigator = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: navigator,
          builder: (_, child) => LocalLockGate(lock: lock, child: child!),
          home: const Scaffold(body: Text('Dados protegidos')),
        ),
      );
      expect(find.text('Dados protegidos'), findsNothing);
      expect(find.text('Crie seu acesso neste aparelho'), findsOneWidget);
      await lock.create('Pessoa', 'senha-sintetica');
      await tester.pumpAndSettle();
      expect(find.text('Dados protegidos'), findsOneWidget);
      navigator.currentState!.push(
        MaterialPageRoute<void>(
          builder: (_) => const Scaffold(body: Text('Módulo aberto')),
        ),
      );
      await tester.pumpAndSettle();
      lock.lock();
      await tester.pumpAndSettle();
      expect(find.text('Módulo aberto'), findsNothing);
      expect(find.text('Entre para continuar'), findsOneWidget);
      await lock.unlock('Pessoa', 'senha-sintetica');
      await tester.pumpAndSettle();
      expect(find.text('Módulo aberto'), findsOneWidget);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      expect(lock.unlocked, isFalse);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text('Módulo aberto'), findsNothing);
      await tester.pumpWidget(const SizedBox());
      lock.dispose();
    },
  );

  testWidgets(
    'registration remains scrollable above a keyboard and masks passwords',
    (tester) async {
      tester.view.physicalSize = const Size(390, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      String? stored;
      final lock = LocalAppLock(
        read: () async => stored,
        write: (value) async {
          stored = value;
        },
        biometrics: FakeBiometrics(),
        derive: fakeDerive,
      );
      await lock.initialize();
      await tester.pumpWidget(
        MaterialApp(
          builder: (_, child) => LocalLockGate(lock: lock, child: child!),
          home: const Scaffold(body: Text('Protegido')),
        ),
      );
      await tester.enterText(
        find.byKey(const Key('local-lock-name')),
        'Pessoa',
      );
      await tester.enterText(
        find.descendant(
          of: find.byKey(const Key('local-lock-password')),
          matching: find.byType(TextField),
        ),
        'senha-sintetica',
      );
      final password = find.descendant(
        of: find.byKey(const Key('local-lock-password')),
        matching: find.byType(TextField),
      );
      expect(tester.widget<TextField>(password).obscureText, isTrue);
      await tester.tap(find.byTooltip('Mostrar senha').first);
      await tester.pump();
      expect(tester.widget<TextField>(password).obscureText, isFalse);
      tester.view.viewInsets = const FakeViewPadding(bottom: 260);
      addTearDown(tester.view.resetViewInsets);
      await tester.pumpAndSettle();
      final confirm = find.descendant(
        of: find.byKey(const Key('local-lock-confirm')),
        matching: find.byType(TextField),
      );
      await tester.ensureVisible(confirm);
      await tester.enterText(confirm, 'senha-sintetica');
      await tester.ensureVisible(find.text('Criar acesso'));
      await tester.tap(find.text('Criar acesso'));
      await tester.pumpAndSettle();
      expect(find.text('Protegido'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      lock.dispose();
    },
  );
}
