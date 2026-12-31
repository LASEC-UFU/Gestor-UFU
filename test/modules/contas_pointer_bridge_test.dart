import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart';
import 'package:win32/win32.dart' show VK_MENU, VK_SHIFT;
import 'package:gestor_ufu/modules/contas/widgets/contas_pointer_bridge.dart';

void main() {
  testWidgets(
    'Ctrl zoom keys work from native Flutter focus and ignore Alt and release',
    (tester) async {
      final actions = <String>[];
      bool handler(KeyEvent event) {
        final action = ContasPointerBridge.zoomAction(event);
        if (action != null) actions.add(action);
        return action != null;
      }

      HardwareKeyboard.instance.addHandler(handler);
      addTearDown(() => HardwareKeyboard.instance.removeHandler(handler));
      await tester.sendKeyEvent(LogicalKeyboardKey.equal);
      expect(actions, isEmpty);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      for (final key in [
        LogicalKeyboardKey.equal,
        LogicalKeyboardKey.numpadAdd,
        LogicalKeyboardKey.minus,
        LogicalKeyboardKey.numpadSubtract,
        LogicalKeyboardKey.digit0,
        LogicalKeyboardKey.numpad0,
      ]) {
        await tester.sendKeyEvent(key);
      }
      expect(actions, [
        'zoomIn',
        'zoomIn',
        'zoomOut',
        'zoomOut',
        'zoomReset',
        'zoomReset',
      ]);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.equal);
      expect(actions.length, 6);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    },
  );
  testWidgets('wheel reads native Alt even when Flutter missed the key', (
    tester,
  ) async {
    const event = PointerScrollEvent(
      position: Offset(230, 170),
      scrollDelta: Offset(-30, 120),
      kind: PointerDeviceKind.mouse,
    );
    final payload = ContasPointerBridge.wheelPayload(
      event,
      const Size(1000, 700),
      isKeyPressed: (key) => key == VK_MENU || key == VK_SHIFT,
    );
    expect(payload['altKey'], isTrue);
    expect(payload['shiftKey'], isTrue);
    expect(payload['ctrlKey'], isFalse);
    expect(payload['x'], 230);
    expect(payload['y'], 170);
    expect(payload['deltaX'], -30);
    expect(payload['deltaY'], 120);
    expect(payload['width'], 1000);
    expect(payload['height'], 700);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    expect(HardwareKeyboard.instance.isAltPressed, isTrue);
    final released = ContasPointerBridge.wheelPayload(
      event,
      const Size(1000, 700),
      isKeyPressed: (_) => false,
    );
    expect(released['altKey'], isFalse);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
  });
  testWidgets('relays primary mouse drag coordinates to the Windows editor', (
    tester,
  ) async {
    final events = <(String, Offset, Size)>[];
    await tester.pumpWidget(
      MaterialApp(
        home: ContasPointerBridge(
          onDoubleTap: (_, _) => fail('A drag must not open the editor'),
          onMouse: (phase, position, viewport) =>
              events.add((phase, position, viewport)),
          child: const ColoredBox(color: Colors.white),
        ),
      ),
    );
    final gesture = await tester.startGesture(
      const Offset(20, 20),
      kind: PointerDeviceKind.mouse,
    );
    await gesture.moveTo(const Offset(60, 90));
    await gesture.up();
    expect(events.map((event) => event.$1), ['down', 'move', 'up']);
    expect(events.last.$2, const Offset(60, 90));
    expect(events.last.$3.isEmpty, isFalse);
  });

  testWidgets(
    'internal WebView inactive between down/up preserves double click; external focus cancels',
    (tester) async {
      var foreground = true, calls = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: ContasPointerBridge(
            isForegroundApp: () => foreground,
            doubleClickInterval: const Duration(milliseconds: 500),
            onDoubleTap: (_, _) => calls++,
            child: const ColoredBox(color: Colors.white),
          ),
        ),
      );
      Future<void> down(int t, int pointer) => tester.sendEventToBinding(
        PointerDownEvent(
          pointer: pointer,
          kind: PointerDeviceKind.mouse,
          buttons: kPrimaryMouseButton,
          position: const Offset(100, 100),
          timeStamp: Duration(milliseconds: t),
        ),
      );
      Future<void> up(int t, int pointer) => tester.sendEventToBinding(
        PointerUpEvent(
          pointer: pointer,
          kind: PointerDeviceKind.mouse,
          position: const Offset(100, 100),
          timeStamp: Duration(milliseconds: t),
        ),
      );
      await down(1000, 1);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await up(1030, 1);
      await down(1380, 2);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await up(1410, 2);
      expect(calls, 1);
      await down(2000, 3);
      foreground = false;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await up(2030, 3);
      foreground = true;
      await down(2280, 4);
      await up(2310, 4);
      expect(calls, 1);
    },
  );
  testWidgets(
    'respects 500ms system setting, accepts 350/430ms and rejects 600ms',
    (tester) async {
      final calls = <Offset>[];
      await tester.pumpWidget(
        MaterialApp(
          home: ContasPointerBridge(
            doubleClickInterval: const Duration(milliseconds: 500),
            onDoubleTap: (point, _) => calls.add(point),
            child: const ColoredBox(color: Colors.white),
          ),
        ),
      );
      Future<void> click(int time) async {
        await tester.sendEventToBinding(
          PointerDownEvent(
            pointer: 1,
            kind: PointerDeviceKind.mouse,
            position: const Offset(180, 180),
            buttons: kPrimaryMouseButton,
            timeStamp: Duration(milliseconds: time),
          ),
        );
        await tester.sendEventToBinding(
          PointerUpEvent(
            pointer: 1,
            kind: PointerDeviceKind.mouse,
            position: const Offset(180, 180),
            timeStamp: Duration(milliseconds: time + 30),
          ),
        );
        await tester.pump();
      }

      await click(1000);
      await click(1380);
      expect(calls.length, 1);
      await click(3000);
      await click(3460);
      expect(calls.length, 2);
      await click(5000);
      await click(5630);
      expect(calls.length, 2);
    },
  );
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
