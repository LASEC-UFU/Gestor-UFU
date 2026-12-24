// Manual native wheel check. This host never opens the Gestor database.
// flutter run -d windows -t test/manual/contas_scroll_webview_host.dart
import 'dart:io';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:webview_windows/webview_windows.dart';
import 'package:gestor_ufu/modules/contas/widgets/contas_pointer_bridge.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await WebviewController.initializeEnvironment(
    userDataPath: '${Directory.systemTemp.path}/GestorUFUWheelSynthetic',
    additionalArguments:
        const String.fromEnvironment('GESTOR_WHEEL_CDP_PORT').isEmpty
        ? null
        : '--remote-debugging-port=${const String.fromEnvironment('GESTOR_WHEEL_CDP_PORT')}',
  );
  final controller = WebviewController();
  await controller.initialize();
  controller.webMessage.listen((message) {
    if (message is Map && message['type'] == 'ready') {
      controller.executeScript('''
        window.contasNativePointerBridge = true;
        window.nativeFlutterEvents = [];
        actions.new();
        book.addPanel('Teste de rolagem',
          Array.from({length:100},(_,i)=>'Linha sintetica '+i),'#fff','#172033');
        render();
      ''');
    }
  });
  final html = await rootBundle.loadString('assets/contas/editor.html');
  final engine = await rootBundle.loadString('assets/contas/engine.js');
  await controller.loadStringContent(html.replaceFirst('/*ENGINE*/', engine));
  runApp(
    MaterialApp(
      home: Scaffold(
        appBar: AppBar(
          title: const Text('TESTE SINTÉTICO — rolagem WebView Gestor'),
        ),
        body: ContasPointerBridge(
          onDiagnostic: (event) => controller.executeScript(
            'window.nativeFlutterEvents?.push(${jsonEncode(event)})',
          ),
          onDoubleTap: (position, viewport) => controller.executeScript(
            'window.openContasCellEditorAt?.({x:${position.dx},y:${position.dy},width:${viewport.width},height:${viewport.height},windowMs:${ContasPointerBridge.systemDoubleClickInterval.inMilliseconds}})',
          ),
          child: Webview(controller),
        ),
      ),
    ),
  );
}
