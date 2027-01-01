import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:webview_windows/webview_windows.dart';

void main() {
  testWidgets(
    'replacing the controller resizes the new surface and detaches old frame events',
    (tester) async {
      const plugin = MethodChannel('io.jns.webview.win');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      var nextId = 81;
      final sizes = <int, List<dynamic>>{};
      messenger.setMockMethodCallHandler(
        plugin,
        (call) async =>
            call.method == 'initialize' ? {'textureId': nextId++} : null,
      );
      for (final id in [81, 82]) {
        messenger.setMockMethodCallHandler(
          MethodChannel('io.jns.webview.win/$id'),
          (call) async {
            if (call.method == 'setSize') sizes[id] = call.arguments as List;
            return null;
          },
        );
        messenger.setMockMethodCallHandler(
          MethodChannel('io.jns.webview.win/$id/events'),
          (_) async => null,
        );
      }
      final first = WebviewController();
      final second = WebviewController();
      await first.initialize();
      await second.initialize();
      var controller = first;
      late StateSetter change;
      await tester.pumpWidget(
        MaterialApp(
          home: StatefulBuilder(
            builder: (_, setState) {
              change = setState;
              return Center(
                child: SizedBox(
                  width: 400.5,
                  height: 260.25,
                  child: Webview(controller, scaleFactor: 1.25),
                ),
              );
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      change(() => controller = second);
      await tester.pumpAndSettle();
      expect(sizes[81], [400.5, 260.25, 1.25]);
      expect(sizes[82], sizes[81]);
      expect(tester.widget<Texture>(find.byType(Texture)).textureId, 82);
      final boundary = tester.renderObject<RenderRepaintBoundary>(
        find.descendant(
          of: find.byType(Webview),
          matching: find.byType(RepaintBoundary),
        ),
      );
      Future<void> frame(int id) async {
        await messenger.handlePlatformMessage(
          'io.jns.webview.win/$id/events',
          const StandardMethodCodec().encodeSuccessEnvelope({
            'type': 'frameAvailable',
          }),
          (_) {},
        );
        await tester.idle();
      }

      await frame(81);
      expect(boundary.debugNeedsPaint, isFalse);
      await frame(82);
      expect(boundary.debugNeedsPaint, isTrue);
      await tester.pump();
      await tester.pumpWidget(const SizedBox());
      await frame(82);
      expect(tester.takeException(), isNull);
      await tester.runAsync(first.dispose);
      await tester.pump();
      await tester.runAsync(second.dispose);
      messenger.setMockMethodCallHandler(plugin, null);
      for (final id in [81, 82]) {
        messenger.setMockMethodCallHandler(
          MethodChannel('io.jns.webview.win/$id'),
          null,
        );
        messenger.setMockMethodCallHandler(
          MethodChannel('io.jns.webview.win/$id/events'),
          null,
        );
      }
    },
  );
  testWidgets(
    'surface follows committed layout and view DPI without duplicate resize calls',
    (tester) async {
      const plugin = MethodChannel('io.jns.webview.win');
      const view = MethodChannel('io.jns.webview.win/79');
      const events = MethodChannel('io.jns.webview.win/79/events');
      final calls = <MethodCall>[];
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        plugin,
        (call) async => call.method == 'initialize' ? {'textureId': 79} : null,
      );
      messenger.setMockMethodCallHandler(view, (call) async {
        calls.add(call);
        return null;
      });
      messenger.setMockMethodCallHandler(events, (_) async => null);
      final controller = WebviewController();
      await controller.initialize();
      var width = 400.0, height = 260.0;
      double? scale = 1;
      late StateSetter change;
      await tester.pumpWidget(
        MaterialApp(
          home: StatefulBuilder(
            builder: (context, setState) {
              change = setState;
              return Center(
                child: SizedBox(
                  width: width,
                  height: height,
                  child: Webview(controller, scaleFactor: scale),
                ),
              );
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      List<dynamic> sizes() => calls
          .where((c) => c.method == 'setSize')
          .map((c) => c.arguments)
          .toList();
      expect(sizes(), [
        [400.0, 260.0, 1.0],
      ]);
      calls.clear();
      change(() {
        width = 450;
        height = 280;
      });
      change(() {
        width = 500;
        height = 300;
      });
      await tester.pumpAndSettle();
      expect(sizes(), [
        [500.0, 300.0, 1.0],
      ]);
      calls.clear();
      change(() {});
      await tester.pumpAndSettle();
      expect(sizes(), isEmpty);
      change(() {
        scale = 1.25;
      });
      await tester.pumpAndSettle();
      expect(sizes(), [
        [500.0, 300.0, 1.25],
      ]);
      calls.clear();
      change(() {
        scale = null;
      });
      await tester.pumpAndSettle();
      calls.clear();
      tester.view.devicePixelRatio = 1.5;
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpAndSettle();
      expect((sizes().last as List).last, 1.5);
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(controller.dispose);
      messenger.setMockMethodCallHandler(plugin, null);
      messenger.setMockMethodCallHandler(view, null);
      messenger.setMockMethodCallHandler(events, null);
    },
  );
  testWidgets(
    'captured frames repaint only the texture boundary without rebuilding its parent',
    (tester) async {
      const plugin = MethodChannel('io.jns.webview.win');
      const view = MethodChannel('io.jns.webview.win/80');
      const events = MethodChannel('io.jns.webview.win/80/events');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        plugin,
        (call) async => call.method == 'initialize' ? {'textureId': 80} : null,
      );
      messenger.setMockMethodCallHandler(view, (_) async => null);
      messenger.setMockMethodCallHandler(events, (_) async => null);
      final controller = WebviewController();
      await controller.initialize();
      var builds = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (_) {
              builds++;
              return Webview(controller);
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      final before = builds;
      final boundaryFinder = find.descendant(
        of: find.byType(Webview),
        matching: find.byType(RepaintBoundary),
      );
      final boundary = tester.renderObject<RenderRepaintBoundary>(
        boundaryFinder,
      );
      expect(boundary.debugNeedsPaint, isFalse);
      for (var i = 0; i < 30; i++) {
        await messenger.handlePlatformMessage(
          'io.jns.webview.win/80/events',
          const StandardMethodCodec().encodeSuccessEnvelope({
            'type': 'frameAvailable',
          }),
          (_) {},
        );
      }
      await tester.idle();
      expect(boundary.debugNeedsPaint, isTrue);
      expect(builds, before);
      await tester.pump();
      expect(boundary.debugNeedsPaint, isFalse);
      expect(builds, before);
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(controller.dispose);
      messenger.setMockMethodCallHandler(plugin, null);
      messenger.setMockMethodCallHandler(view, null);
      messenger.setMockMethodCallHandler(events, null);
    },
  );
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
