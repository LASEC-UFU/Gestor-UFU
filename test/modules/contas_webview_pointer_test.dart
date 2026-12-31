import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:webview_windows/webview_windows.dart';

void main() {
  testWidgets(
    'wheel override consumes once; fallback sends current position before delta',
    (tester) async {
      const plugin = MethodChannel('io.jns.webview.win');
      const view = MethodChannel('io.jns.webview.win/78');
      const events = MethodChannel('io.jns.webview.win/78/events');
      final calls = <MethodCall>[];
      final forwarded = <PointerScrollEvent>[];
      var consume = true;
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        plugin,
        (call) async => call.method == 'initialize' ? {'textureId': 78} : null,
      );
      messenger.setMockMethodCallHandler(view, (call) async {
        calls.add(call);
        return null;
      });
      messenger.setMockMethodCallHandler(events, (_) async => null);
      final controller = WebviewController();
      await controller.initialize();
      await tester.pumpWidget(
        MaterialApp(
          home: Webview(
            controller,
            onPointerScroll: (event) {
              forwarded.add(event);
              return consume;
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      calls.clear();
      await tester.sendEventToBinding(
        const PointerScrollEvent(
          kind: PointerDeviceKind.mouse,
          position: Offset(230, 170),
          scrollDelta: Offset(0, 120),
        ),
      );
      await tester.pumpAndSettle();
      expect(forwarded.length, 1);
      expect(calls.where((call) => call.method == 'setScrollDelta'), isEmpty);
      consume = false;
      calls.clear();
      await tester.sendEventToBinding(
        const PointerScrollEvent(
          kind: PointerDeviceKind.mouse,
          position: Offset(235, 175),
          scrollDelta: Offset(-60, 0),
        ),
      );
      await tester.pumpAndSettle();
      final native = calls
          .where(
            (call) => ['setCursorPos', 'setScrollDelta'].contains(call.method),
          )
          .toList();
      expect(native.map((call) => call.method), [
        'setCursorPos',
        'setScrollDelta',
      ]);
      expect(native[0].arguments, [235.0, 175.0]);
      expect(native[1].arguments, [60.0, 0.0]);
      expect(forwarded.length, 2);
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(controller.dispose);
      messenger.setMockMethodCallHandler(plugin, null);
      messenger.setMockMethodCallHandler(view, null);
      messenger.setMockMethodCallHandler(events, null);
    },
  );
  testWidgets(
    'WebView click without hover sends the event position before each button',
    (tester) async {
      const plugin = MethodChannel('io.jns.webview.win');
      const view = MethodChannel('io.jns.webview.win/77');
      const events = MethodChannel('io.jns.webview.win/77/events');
      final calls = <MethodCall>[];
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        plugin,
        (call) async => call.method == 'initialize' ? {'textureId': 77} : null,
      );
      messenger.setMockMethodCallHandler(view, (call) async {
        calls.add(call);
        return null;
      });
      messenger.setMockMethodCallHandler(events, (_) async => null);
      final controller = WebviewController();
      await controller.initialize();
      await tester.pumpWidget(
        MaterialApp(home: SizedBox.expand(child: Webview(controller))),
      );
      await tester.pumpAndSettle();
      calls.clear();
      // Send down/up directly, without a preceding hover or move event.
      await tester.sendEventToBinding(
        const PointerDownEvent(
          pointer: 1,
          kind: PointerDeviceKind.mouse,
          position: Offset(230, 170),
          buttons: kPrimaryMouseButton,
        ),
      );
      await tester.sendEventToBinding(
        const PointerUpEvent(
          pointer: 1,
          kind: PointerDeviceKind.mouse,
          position: Offset(230, 170),
        ),
      );
      await tester.pumpAndSettle();
      final pointer = calls
          .where(
            (c) => c.method == 'setCursorPos' || c.method == 'setPointerButton',
          )
          .toList();
      expect(pointer.map((c) => c.method), [
        'setCursorPos',
        'setPointerButton',
        'setCursorPos',
        'setPointerButton',
      ]);
      expect(pointer[0].arguments, [230.0, 170.0]);
      expect(pointer[2].arguments, [230.0, 170.0]);
      expect((pointer[1].arguments as Map)['isDown'], true);
      expect((pointer[3].arguments as Map)['isDown'], false);
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(controller.dispose);
      messenger.setMockMethodCallHandler(plugin, null);
      messenger.setMockMethodCallHandler(view, null);
      messenger.setMockMethodCallHandler(events, null);
    },
  );
}
