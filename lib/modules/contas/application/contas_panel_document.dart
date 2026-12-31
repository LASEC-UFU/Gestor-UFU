import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:gestor_ufu/platform/services/key_value_store.dart';

import 'contas_commands.dart';
import 'contas_view_state.dart';

/// Uses the desktop renderer for both the editor and the mobile consultation.
class ContasPanelDocument {
  const ContasPanelDocument._();

  static Future<String> editor({bool nativeToolbar = false}) async {
    final html = await rootBundle.loadString('assets/contas/editor.html');
    final engine = await rootBundle.loadString('assets/contas/engine.js');
    final document = html.replaceFirst('/*ENGINE*/', engine);
    return nativeToolbar
        ? document.replaceFirst(
            '<html lang="pt-BR">',
            '<html lang="pt-BR" data-contas-native-toolbar>',
          )
        : document;
  }

  static Future<String> consultation(
    KeyValueStore store, {
    ContasViewStore? viewStore,
  }) async {
    await store.reload();
    final data = await store.readJson(contasStorageKey);
    ContasViewState.apply(data, await (viewStore ?? ContasViewStore()).read());
    final workbook = data is Map && data['sheets'] is List
        ? {
            'sheets': [
              for (final sheet in data['sheets'] as List)
                if (sheet is Map) {...sheet, 'freezeCols': 3, 'freezeRows': 3},
            ],
            'styles': data['styles'],
            'active': data['active'],
            'settings': {'zoomPercent': 100},
          }
        : null;

    // Encode spreadsheet text as data, even if a note contains HTML.
    final snapshot = jsonEncode(workbook).replaceAll('<', r'\u003c');
    return (await editor())
        .replaceFirst(
          '<html lang="pt-BR">',
          '<html lang="pt-BR" data-contas-view>',
        )
        .replaceFirst(
          '<script>',
          '<script type="application/json" id="contasSnapshot">$snapshot</script><script>',
        );
  }
}
