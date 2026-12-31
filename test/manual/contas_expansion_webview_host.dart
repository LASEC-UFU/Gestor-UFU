// Isolated native profiling host. Financial storage is never written.
// Optional CONTAS_PROFILE_PREFS reads a workbook into memory for diagnosis.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:crypto/crypto.dart' as hash;
import 'package:path_provider/path_provider.dart';
import 'package:webview_windows/webview_windows.dart';
import 'package:gestor_ufu/modules/contas/application/contas_view_state.dart';
import 'package:gestor_ufu/modules/contas/widgets/contas_pointer_bridge.dart';
import 'package:gestor_ufu/data/services/shared_folder/folder_sync_engine.dart';
import 'package:gestor_ufu/data/services/shared_folder/preferences_snapshot.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final directory = await Directory.systemTemp.createTemp(
    'contas-native-profile-',
  );
  var directoryCalls = 0;
  final views = ContasViewStore(
    directory: () async {
      directoryCalls++;
      if (Platform.environment['CONTAS_PROFILE_RESOLVE_PATH'] == '1') {
        // Resolve the actual platform path to include VERSIONINFO/native work,
        // but keep all writes confined to the isolated temporary directory.
        await getApplicationSupportDirectory();
      }
      return directory;
    },
  );
  await WebviewController.initializeEnvironment(
    userDataPath: '${directory.path}/webview',
    additionalArguments: '--remote-debugging-port=9236',
  );
  final controller = WebviewController();
  await controller.initialize();
  Object? workbook;
  Map<String, Map<String, Object?>>? groups;
  final preferences = Platform.environment['CONTAS_PROFILE_PREFS'];
  if (preferences != null) {
    final data = jsonDecode(await File(preferences).readAsString()) as Map;
    if (Platform.environment['CONTAS_PROFILE_SYNC'] == '1') {
      groups = {};
      for (final entry in data.entries) {
        final key = '${entry.key}'.replaceFirst(RegExp(r'^flutter\.'), '');
        if (!key.startsWith('__gestor_ufu_cloud_sync_')) {
          (groups[syncGroupFor(key)] ??= {})[key] = entry.value;
        }
      }
    }
    final raw = data.entries
        .firstWhere((entry) => '${entry.key}'.endsWith('contas.workbook.v1'))
        .value;
    workbook = raw is String ? jsonDecode(raw) : raw;
    final viewFile = File('${File(preferences).parent.path}/contas-view.json');
    if (await viewFile.exists()) {
      ContasViewState.apply(
        workbook,
        jsonDecode(await viewFile.readAsString()),
      );
    }
  }
  if (groups == null && Platform.environment['CONTAS_PROFILE_SYNC'] == '1') {
    final chunk = List.filled(1024, 'x').join();
    groups = {
      'synthetic': {'payload': List.filled(16 * 1024, chunk).join()},
    };
  }
  Object? state;
  Future<void> writing = Future.value();
  controller.webMessage.listen((message) {
    if (message is! Map) return;
    if (message['type'] == 'ready') {
      unawaited(
        controller.executeScript('''
        window.contasNativePointerBridge = true;
        window.nativeFlutterEvents = [];
        ${workbook == null ? "actions.new();book.addPanel('Teste',Array.from({length:180},(_,i)=>'Conta '+i),'#fff','#172033');render();" : 'loadBook(${jsonEncode(workbook)});'}
        window.nativeProfileReady = true;
      '''),
      );
    } else if (message['type'] == 'saveView') {
      final change = message['data'];
      writing = writing.then((_) async {
        state = ContasViewState.update(state, change);
        await views.write(state!);
        await controller.executeScript(
          'window.viewDirectoryCalls=$directoryCalls',
        );
      });
    }
  });
  final html = await rootBundle.loadString('assets/contas/editor.html');
  final engine = await rootBundle.loadString('assets/contas/engine.js');
  await controller.loadStringContent(html.replaceFirst('/*ENGINE*/', engine));
  if (groups != null) {
    final snapshots = PreferencesSnapshotCache();
    var busy = false;
    Timer.periodic(const Duration(seconds: 3), (_) async {
      if (busy) return;
      busy = true;
      final start = DateTime.now().millisecondsSinceEpoch;
      try {
        for (final entry in groups!.entries) {
          if (Platform.environment['CONTAS_PROFILE_LEGACY_SYNC'] == '1') {
            hash.sha256
                .convert(utf8.encode(FolderSyncEngine.canonical(entry.value)))
                .toString();
          } else {
            await snapshots.get(entry.key, entry.value);
          }
        }
      } finally {
        busy = false;
      }
      final end = DateTime.now().millisecondsSinceEpoch;
      unawaited(
        controller.executeScript(
          'window.syncProfileTimes??=[];syncProfileTimes.push({start:$start,end:$end,ms:${end - start}})',
        ),
      );
    });
  }
  runApp(
    MaterialApp(
      home: Scaffold(
        appBar: AppBar(title: const Text('TESTE CONTAS — diagnóstico isolado')),
        body: LayoutBuilder(
          builder: (context, constraints) => ContasPointerBridge(
            onDiagnostic: (event) => unawaited(
              controller.executeScript(
                'window.nativeFlutterEvents?.push(${jsonEncode({...event, 'receivedMs': DateTime.now().millisecondsSinceEpoch})})',
              ),
            ),
            onDoubleTap: (position, viewport) => unawaited(
              controller.executeScript(
                'window.openContasCellEditorAt?.(${jsonEncode({'x': position.dx, 'y': position.dy, 'width': viewport.width, 'height': viewport.height})})',
              ),
            ),
            child: Webview(
              controller,
              onPointerScroll: (event) {
                final payload = ContasPointerBridge.wheelPayload(
                  event,
                  constraints.biggest,
                );
                unawaited(
                  controller.executeScript(
                    'window.contasWheel?.(${jsonEncode(payload)})',
                  ),
                );
                return true;
              },
            ),
          ),
        ),
      ),
    ),
  );
}
