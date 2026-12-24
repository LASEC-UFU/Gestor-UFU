import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gestor_ufu/modules/contas/widgets/contas_pointer_bridge.dart';

void main() {
  testWidgets(
    'single click passes through; double click reports exact local position',
    (tester) async {
      final calls = <(Offset, Size)>[];
      var downs = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Center(
            child: SizedBox(
              width: 400,
              height: 300,
              child: ContasPointerBridge(
                onDoubleTap: (point, size) => calls.add((point, size)),
                child: Listener(
                  onPointerDown: (_) => downs++,
                  child: const ColoredBox(color: Colors.white),
                ),
              ),
            ),
          ),
        ),
      );
      final origin = tester.getTopLeft(find.byType(ContasPointerBridge));
      Future<void> click(Offset at) =>
          tester.tapAt(origin + at, kind: PointerDeviceKind.mouse);
      await click(const Offset(100, 80));
      await tester.pump(const Duration(milliseconds: 600));
      expect(calls, isEmpty);
      expect(downs, 1);
      await click(const Offset(150, 120));
      await tester.pump(const Duration(milliseconds: 80));
      await click(const Offset(150, 120));
      await tester.pumpAndSettle();
      expect(calls, [(const Offset(150, 120), const Size(400, 300))]);
      expect(downs, 3);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump(const Duration(hours: 1));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await click(const Offset(220, 160));
      await tester.pump(const Duration(milliseconds: 80));
      await click(const Offset(220, 160));
      await tester.pumpAndSettle();
      expect(calls.last, (const Offset(220, 160), const Size(400, 300)));
      expect(calls.length, 2);
    },
  );
  testWidgets('dragging does not trigger editing', (tester) async {
    var calls = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: ContasPointerBridge(
          onDoubleTap: (_, _) => calls++,
          child: const ColoredBox(color: Colors.white),
        ),
      ),
    );
    final drag = await tester.startGesture(
      const Offset(100, 100),
      kind: PointerDeviceKind.mouse,
    );
    await drag.moveTo(const Offset(230, 240));
    await drag.up();
    await tester.pumpAndSettle();
    expect(calls, 0);
  });
}
