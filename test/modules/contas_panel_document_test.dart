import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:gestor_ufu/modules/contas/application/contas_commands.dart';
import 'package:gestor_ufu/modules/contas/application/contas_panel_document.dart';
import 'package:gestor_ufu/platform/services/key_value_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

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
      final html = await ContasPanelDocument.consultation(store);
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
    final html = await ContasPanelDocument.consultation(store);
    expect(html, contains('id="contasSnapshot">null</script>'));
    expect(await store.contains(contasStorageKey), isFalse);
  });
}
