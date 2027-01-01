// Diagnostic-only entrypoint: runs production services with copied preferences.
// Requires LOCALAPPDATA under system temp and CONTAS_PROFILE_PREFS as read-only
// input. CONTAS_PROFILE_REAL_PREFS=1 uses Windows storage inside a fresh temp
// directory. An optional CONTAS_PROFILE_SYNC_COPY must also be under temp.
// CONTAS_PROFILE_NO_CDP=1 exposes only the loopback measurement bridge.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/widgets.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_windows/shared_preferences_windows.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';
import 'package:path_provider_windows/path_provider_windows.dart';
import 'package:provider/provider.dart';
import 'package:gestor_ufu/data/services/shared_preferences_sync_service.dart';
import 'package:webview_windows/webview_windows.dart';
import 'package:gestor_ufu/main.dart' as production;
import 'package:gestor_ufu/core/router/app_router.dart';

class IsolatedPaths extends PathProviderPlatform {
  IsolatedPaths(this.root);
  final String root;
  @override
  Future<String> getTemporaryPath() async => root;
  @override
  Future<String> getApplicationSupportPath() async => root;
  @override
  Future<String> getApplicationDocumentsPath() async => root;
  @override
  Future<String> getApplicationCachePath() async => root;
  @override
  Future<String> getDownloadsPath() async => root;
}

class IsolatedWindowsPaths extends PathProviderWindows {
  IsolatedWindowsPaths(this.root);
  final String root;
  @override
  Future<String> getApplicationSupportPath() async => root;
}

class LifecycleProbe extends WidgetsBindingObserver {
  LifecycleProbe(this.onState);
  final void Function(AppLifecycleState) onState;
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) => onState(state);
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final local = Platform.environment['LOCALAPPDATA'];
  if (local == null || !p.isWithin(Directory.systemTemp.path, local)) {
    throw StateError(
      'Full-app diagnosis requires isolated LOCALAPPDATA under the system temp directory.',
    );
  }
  final directory = await Directory.systemTemp.createTemp('contas-full-app-');
  PathProviderPlatform.instance = IsolatedPaths(directory.path);
  final preferencesPath = Platform.environment['CONTAS_PROFILE_PREFS'];
  if (preferencesPath == null) {
    throw StateError('A read-only preferences source is required.');
  }
  final original =
      jsonDecode(await File(preferencesPath).readAsString()) as Map;
  final values = <String, Object>{};
  for (final entry in original.entries) {
    final key = '${entry.key}'.replaceFirst(RegExp(r'^flutter\.'), '');
    if (entry.value != null &&
        !key.startsWith('__gestor_ufu_cloud_sync_') &&
        !key.startsWith('remote_access.')) {
      values[key] = entry.value;
    }
  }
  final syncCopy = Platform.environment['CONTAS_PROFILE_SYNC_COPY'];
  if (syncCopy != null) {
    if (!p.isWithin(Directory.systemTemp.path, syncCopy)) {
      throw StateError('Only a temporary synchronization copy is allowed.');
    }
    values['__gestor_ufu_cloud_sync_file_path'] = syncCopy;
    values['__gestor_ufu_cloud_sync_mode'] = 'pasta';
    for (final suffix in ['baseline_hash', 'baseline_snapshot']) {
      final key = '__gestor_ufu_cloud_sync_$suffix';
      if (original.containsKey('flutter.$key')) {
        values[key] = original['flutter.$key'];
      }
    }
    final encryptedStore = File(
      p.join(File(preferencesPath).parent.path, 'flutter_secure_storage.dat'),
    );
    if (await encryptedStore.exists()) {
      await encryptedStore.copy(
        p.join(directory.path, 'flutter_secure_storage.dat'),
      );
    }
  }
  if (Platform.environment['CONTAS_PROFILE_REAL_PREFS'] == '1') {
    await File(p.join(directory.path, 'shared_preferences.json')).writeAsString(
      jsonEncode({
        for (final entry in values.entries) 'flutter.${entry.key}': entry.value,
      }),
    );
    SharedPreferencesStorePlatform.instance = SharedPreferencesWindows()
      ..pathProvider = IsolatedWindowsPaths(directory.path);
  } else {
    SharedPreferences.setMockInitialValues(values);
  }
  final legacyBaselinePresent = values.containsKey(
    '__gestor_ufu_cloud_sync_baseline_hash',
  );
  final sourceViews = File(
    p.join(File(preferencesPath).parent.path, 'contas-view.json'),
  );
  if (await sourceViews.exists()) {
    await sourceViews.copy(p.join(directory.path, 'contas-view.json'));
  }
  await WebviewController.initializeEnvironment(
    userDataPath: p.join(directory.path, 'webview'),
    additionalArguments: Platform.environment['CONTAS_PROFILE_NO_CDP'] == '1'
        ? null
        : '--remote-debugging-port=${Platform.environment['CONTAS_PROFILE_PORT'] ?? '9259'}',
  );
  await production.main([]);
  WidgetsBinding.instance.addPostFrameCallback((_) {
    AppRouter.router.go('/contas');
  });
  if (Platform.environment['CONTAS_PROFILE_NO_CDP'] == '1') {
    SharedPreferencesSyncService? observedSync;
    final loopLags = <Map<String, int>>[];
    final syncTimes = <int>[];
    final clock = Stopwatch()..start();
    var previous = clock.elapsedMicroseconds;
    int? lastSync;
    var recording = false;
    final lifecycle = <Map<String, Object>>[];
    WidgetsBinding.instance.addObserver(
      LifecycleProbe((state) {
        if (recording) {
          lifecycle.add({
            'atMs': DateTime.now().millisecondsSinceEpoch,
            'state': state.name,
          });
        }
      }),
    );
    Timer.periodic(const Duration(milliseconds: 20), (_) {
      final now = clock.elapsedMicroseconds, delta = now - previous;
      previous = now;
      if (!recording) return;
      if (delta > 50000) {
        loopLags.add({
          'atMs': DateTime.now().millisecondsSinceEpoch,
          'gapUs': delta,
        });
      }
      final sync = observedSync?.lastSync?.millisecondsSinceEpoch;
      if (sync != null && sync != lastSync) {
        syncTimes.add(sync);
        lastSync = sync;
      }
    });
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 9259);
    server.listen((request) async {
      WebviewController? controller;
      void visit(Element element) {
        final widget = element.widget;
        if (widget is Webview) {
          controller = widget.controller;
          observedSync ??= Provider.of<SharedPreferencesSyncService>(
            element,
            listen: false,
          );
        }
        element.visitChildren(visit);
      }

      final root = WidgetsBinding.instance.rootElement;
      if (root != null) visit(root);
      final active = controller;
      if (active == null || !active.value.isInitialized) {
        request.response.statusCode = 503;
        await request.response.close();
        return;
      }
      final row =
          int.tryParse(request.uri.queryParameters['row'] ?? '80') ?? 80;
      final script = switch (request.uri.path) {
        '/setup' =>
          '''(()=>{
          if(typeof book==='undefined'||!book)return {ready:false};
          const row=$row;
          book.sheet.collapsed=(book.sheet.collapsed||[]).filter(start=>!(start<row&&row<book.panelRange(start).end));
          for(const start of book.cardScopes(row))book.openCard(start,book.cardArea(row,start)==='actual'?'actual':'planned');
          if(!book.sheet.collapsed.includes(row))book.sheet.collapsed.push(row);
          updateSectionVisibility();revealCell(row,3);
          const td=gridCells.get(Contas.ref(row,3)),grid=document.getElementById('grid');
          grid.scrollTop+=td.getBoundingClientRect().top-grid.getBoundingClientRect().top-financialHeaderHeight()-8;
          syncRowWindow();return {ready:true};
        })()''',
        '/begin' =>
          '''(()=>{
          window.runtimeProfileSamples=[];
          if(!window.runtimeProfileInstalled){
            window.runtimeProfileInstalled=true;const original=toggleCard;
            toggleCard=function(row){const start=Date.now();const result=original(row);runtimeProfileSamples.push({row,start,end:Date.now()});return result;};
          }
          const row=$row,button=gridCells.get(Contas.ref(row,2)).getBoundingClientRect(),name=gridCells.get(Contas.ref(row,3)).getBoundingClientRect();
          return {ready:true,x:button.left+button.width/2,y:button.top+button.height/2,sampleX:name.right-12,sampleY:name.bottom+18*sheetZoom()/100,w:innerWidth,h:innerHeight,collapsed:book.sheet.collapsed.includes(row)};
        })()''',
        '/point' =>
          '''(()=>{
          if(typeof book==='undefined'||!book)return {ready:false};
          const row=$row,button=gridCells.get(Contas.ref(row,2)).getBoundingClientRect(),name=gridCells.get(Contas.ref(row,3)).getBoundingClientRect();
          return {ready:true,x:button.left+button.width/2,y:button.top+button.height/2,sampleX:name.right-12,sampleY:name.bottom+18*sheetZoom()/100,w:innerWidth,h:innerHeight,collapsed:book.sheet.collapsed.includes(row),visibility:document.visibilityState,focus:document.hasFocus()};
        })()''',
        '/state' =>
          '''({collapsed:book.sheet.collapsed.includes($row),visibility:document.visibilityState,focus:document.hasFocus(),samples:window.runtimeProfileSamples||[]})''',
        _ => '({ready:false})',
      };
      try {
        final result = await active.executeScript(script);
        if (request.uri.path == '/begin') {
          loopLags.clear();
          lifecycle.clear();
          syncTimes.clear();
          recording = true;
          previous = clock.elapsedMicroseconds;
        }
        request.response.headers.contentType = ContentType.json;
        request.response.write(
          jsonEncode({
            if (result is Map) ...result,
            'runtime': {
              'syncState': observedSync?.status.name,
              'syncError': observedSync?.error,
              'isConnected': observedSync?.isConnected,
              'isFolder': observedSync?.isFolder,
              'loopLags': loopLags,
              'syncTimes': syncTimes,
              'lifecycle': lifecycle,
              'diskPreferences':
                  Platform.environment['CONTAS_PROFILE_REAL_PREFS'] == '1',
              'legacyBaselinePresent': legacyBaselinePresent,
            },
          }),
        );
      } catch (error) {
        request.response.statusCode = 503;
      }
      await request.response.close();
    });
  }
}
