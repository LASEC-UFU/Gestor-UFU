import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gestor_ufu/modules/contas/application/contas_commands.dart';
import 'package:gestor_ufu/modules/contas/application/contas_panel_document.dart';
import 'package:gestor_ufu/modules/contas/application/contas_view_state.dart';
import 'package:gestor_ufu/platform/services/key_value_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;
  late ContasViewStore views;
  setUp(() async {
    directory = await Directory.systemTemp.createTemp('contas-view-document-');
    views = ContasViewStore(directory: () async => directory);
  });
  tearDown(() => directory.delete(recursive: true));

  test(
    'consultation serves the shared panel and embeds spreadsheet text as data',
    () async {
      const note = '</script><b>Saúde</b>';
      final source = jsonEncode({
        'sheets': [
          {
            'name': '2027',
            'freezeCols': 17,
            'freezeRows': 10,
            'cells': {
              'F5': {'v': -40, 'note': note},
            },
          },
        ],
        'settings': {'statementPath': 'local-only.ofx'},
        'pending': ['pending-only'],
      });
      SharedPreferences.setMockInitialValues({contasStorageKey: source});
      final store = KeyValueStore();
      final html = await ContasPanelDocument.consultation(
        store,
        viewStore: views,
      );
      final payload = RegExp(
        r'<script type="application/json" id="contasSnapshot">(.*?)</script>',
      ).firstMatch(html)!.group(1)!;

      expect(html, contains('data-contas-view'));
      expect(html, contains('const Contas ='));
      expect(html, isNot(contains(note)));
      expect(html, isNot(contains('local-only.ofx')));
      expect(html, isNot(contains('pending-only')));
      final sheet = jsonDecode(payload)['sheets'][0];
      expect(sheet['cells']['F5']['note'], note);
      expect(sheet['freezeCols'], 3);
      expect(sheet['freezeRows'], 3);
      expect(await store.readString(contasStorageKey), source);
    },
  );

  test('consultation can show an empty workbook without creating it', () async {
    SharedPreferences.setMockInitialValues({});
    final store = KeyValueStore();
    final html = await ContasPanelDocument.consultation(
      store,
      viewStore: views,
    );
    expect(html, contains('id="contasSnapshot">null</script>'));
    expect(await store.contains(contasStorageKey), isFalse);
  });

  test(
    'consultation overlays local section views without rewriting financial storage',
    () async {
      final source = jsonEncode({
        'sheets': [
          {
            'name': '2027',
            'collapsed': [],
            'cells': {
              'B4': {
                'v': '-',
                'cardModel': {'type': 'dual', 'id': 'card', 'view': 'planned'},
              },
              'C4': {'v': 'Despesas'},
              'E5': {'v': -12, 'note': 'texto'},
            },
          },
        ],
      });
      SharedPreferences.setMockInitialValues({contasStorageKey: source});
      await views.write(
        ContasViewState.update(null, {
          'sheet': '2027',
          'structure': [
            [4, 'Despesas', 'card'],
          ],
          'collapsed': [4],
          'views': [
            [4, 'actual'],
          ],
        }),
      );
      final store = KeyValueStore();
      final html = await ContasPanelDocument.consultation(
        store,
        viewStore: views,
      );
      final snapshot = RegExp(
        r'<script type="application/json" id="contasSnapshot">(.*?)</script>',
      ).firstMatch(html)!.group(1)!;
      final sheet = jsonDecode(snapshot)['sheets'][0];
      expect(sheet['collapsed'], [4]);
      expect(sheet['cells']['B4']['cardModel']['view'], 'actual');
      expect(sheet['cells']['E5']['note'], 'texto');
      expect(await store.readString(contasStorageKey), source);
    },
  );
}
