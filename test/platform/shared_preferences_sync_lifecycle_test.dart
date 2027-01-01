import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';
import 'package:gestor_ufu/data/services/shared_preferences_sync_service.dart';

class _CountingPreferences extends InMemorySharedPreferencesStore {
  _CountingPreferences(super.data) : super.withData();

  int reads = 0;
  int writes = 0;

  @override
  Future<Map<String, Object>> getAll() async {
    reads++;
    return super.getAll();
  }

  @override
  Future<bool> setValue(String valueType, String key, Object value) async {
    writes++;
    return super.setValue(valueType, key, value);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('failed folder initialization never resumes as a legacy file', () async {
    final root = await Directory.systemTemp.createTemp('sync-lifecycle-');
    addTearDown(() => root.delete(recursive: true));
    const prefix = SharedPreferencesSyncService.metadataPrefix;
    final values = <String, Object>{
      '${prefix}file_path': root.path,
      '${prefix}mode': SharedPreferencesSyncService.folderMode,
      '${prefix}baseline_hash': 'retained-legacy-baseline',
      'contas.workbook.v1': '{"version":1,"sheets":[]}',
    };
    SharedPreferences.setMockInitialValues({});
    final backend = _CountingPreferences({
      for (final entry in values.entries) 'flutter.${entry.key}': entry.value,
    });
    SharedPreferencesStorePlatform.instance = backend;
    FlutterSecureStorage.setMockInitialValues({
      '${prefix}encryption_key': 'isolated-test-password',
    });
    final service = SharedPreferencesSyncService(isForegroundApp: () => false);
    addTearDown(service.dispose);
    await service.initialize();
    expect(service.status, SharedPreferencesSyncStatus.error);
    final folderError = service.error;
    final initialReads = backend.reads;

    for (var i = 0; i < 4; i++) {
      service.didChangeAppLifecycleState(AppLifecycleState.resumed);
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }

    expect(
      backend.reads,
      initialReads,
      reason: 'A failed folder must not serialize the legacy database on focus',
    );
    expect(backend.writes, 0);
    expect(service.error, folderError);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('${prefix}file_path'), root.path);
    expect(
      prefs.getString('${prefix}mode'),
      SharedPreferencesSyncService.folderMode,
    );
    expect(await root.list().isEmpty, isTrue);
  });

  test(
    'internal WebView focus skips sync but an external return still syncs',
    () async {
      final root = await Directory.systemTemp.createTemp('sync-focus-');
      addTearDown(() => root.delete(recursive: true));
      final folder = '${root.path}/shared';
      final state = Directory(SharedPreferencesSyncService.stateDirFor(folder));
      addTearDown(() async {
        if (await state.exists()) await state.delete(recursive: true);
      });
      SharedPreferences.setMockInitialValues({});
      final backend = _CountingPreferences({});
      SharedPreferencesStorePlatform.instance = backend;
      FlutterSecureStorage.setMockInitialValues({});
      var internalFocus = true;
      final service = SharedPreferencesSyncService(
        isForegroundApp: () => internalFocus,
      );
      addTearDown(service.dispose);
      await service.connectToFolder(
        folder: folder,
        password: 'isolated-test-password',
        useShared: false,
      );
      expect(service.status, SharedPreferencesSyncStatus.connected);
      final initialSync = service.lastSync;
      final initialReads = backend.reads;
      final initialWrites = backend.writes;
      for (var i = 0; i < 4; i++) {
        service.didChangeAppLifecycleState(AppLifecycleState.inactive);
        service.didChangeAppLifecycleState(AppLifecycleState.resumed);
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      expect(backend.reads, initialReads);
      expect(backend.writes, initialWrites);
      expect(service.lastSync, initialSync);

      internalFocus = false;
      service.didChangeAppLifecycleState(AppLifecycleState.inactive);
      service.didChangeAppLifecycleState(AppLifecycleState.resumed);
      for (var i = 0; i < 100 && service.lastSync == initialSync; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(service.lastSync, isNot(initialSync));
      expect(backend.reads, greaterThan(initialReads));
      expect(service.status, SharedPreferencesSyncStatus.connected);
    },
  );
}
