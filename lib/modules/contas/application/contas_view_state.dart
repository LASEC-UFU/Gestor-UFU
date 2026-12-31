import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// SharedPreferences on Windows rewrites its entire file synchronously, even
/// for a small key. Keep presentation changes in their own small local file.
class ContasViewStore {
  ContasViewStore({Future<Directory> Function()? directory})
    : _directory = directory ?? getApplicationSupportDirectory;

  final Future<Directory> Function() _directory;
  Future<File>? _resolvedFile;

  Future<File> _file() => _resolvedFile ??= _resolveFile().catchError((
    Object error,
    StackTrace stack,
  ) {
    _resolvedFile = null;
    Error.throwWithStackTrace(error, stack);
  });

  Future<File> _resolveFile() async =>
      File(p.join((await _directory()).path, 'contas-view.json'));

  Future<Object?> read() async {
    final file = await _file();
    try {
      if (!await file.exists()) return null;
      return jsonDecode(await file.readAsString());
    } on FormatException {
      return null;
    } on FileSystemException {
      return null;
    }
  }

  Future<void> write(Object value) async {
    final file = await _file();
    await file.parent.create(recursive: true);
    final pending = File('${file.path}.tmp');
    await pending.writeAsString(jsonEncode(value), flush: true);
    await pending.rename(file.path);
  }

  Future<void> clear() async {
    final file = await _file();
    if (await file.exists()) await file.delete();
  }
}

class ContasViewState {
  const ContasViewState._();
  static final _headerAddress = RegExp(r'^B(\d+)$');

  static Map<String, Object?> update(Object? stored, Object? change) {
    final view = _validated(change);
    if (view == null) {
      throw const FormatException('Estado de visualização inválido.');
    }
    return {
      if (stored is Map)
        for (final entry in stored.entries)
          if (entry.key is String && _validated(entry.value) != null)
            entry.key as String: entry.value,
      view['sheet'] as String: view,
    };
  }

  static Map<String, Object?>? _validated(Object? value) {
    if (value is! Map ||
        value['sheet'] is! String ||
        (value['sheet'] as String).isEmpty) {
      return null;
    }
    final structure = value['structure'],
        collapsed = value['collapsed'],
        views = value['views'];
    if (structure is! List ||
        collapsed is! List ||
        views is! List ||
        structure.length > 10000) {
      return null;
    }
    final rows = <int>{};
    for (final item in structure) {
      if (item is! List ||
          item.length != 3 ||
          item[0] is! int ||
          item[0] < 4 ||
          item[0] > 10000 ||
          item[1] is! String ||
          item[2] is! String ||
          !rows.add(item[0] as int)) {
        return null;
      }
    }
    if (collapsed.any((row) => row is! int || !rows.contains(row))) return null;
    final zoom = value['zoomPercent'];
    if (zoom != null && (zoom is! int || zoom < 50 || zoom > 200)) return null;
    final viewRows = <int>{};
    for (final item in views) {
      if (item is! List ||
          item.length != 2 ||
          !rows.contains(item[0]) ||
          !viewRows.add(item[0] as int) ||
          !['planned', 'actual'].contains(item[1])) {
        return null;
      }
    }
    return {
      'sheet': value['sheet'],
      'structure': structure,
      'collapsed': collapsed,
      'views': views,
      'zoomPercent': ?zoom,
    };
  }

  /// Ignore stale preferences after imported/reordered sections. Never edit values,
  /// notes, formulas, styles, or unrelated workbook fields.
  static void apply(Object? workbook, Object? stored) {
    if (workbook is! Map || workbook['sheets'] is! List || stored is! Map) {
      return;
    }
    for (final sheet in workbook['sheets'] as List) {
      if (sheet is! Map || sheet['cells'] is! Map) continue;
      final view = _validated(stored[sheet['name']]);
      if (view == null || view['sheet'] != sheet['name']) continue;
      final cells = sheet['cells'] as Map;
      final headers = <int>[];
      for (final entry in cells.entries) {
        final match = _headerAddress.firstMatch('${entry.key}');
        if (match != null &&
            entry.value is Map &&
            ['+', '-'].contains((entry.value as Map)['v'])) {
          final row = int.parse(match[1]!);
          if (row >= 4) headers.add(row);
        }
      }
      headers.sort();
      final structure = [
        for (final row in headers)
          [
            row,
            '${(cells['C$row'] as Map?)?['v'] ?? ''}',
            '${((cells['B$row'] as Map)['cardModel'] as Map?)?['id'] ?? ''}',
          ],
      ];
      if (jsonEncode(structure) != jsonEncode(view['structure'])) continue;
      final sheets = workbook['sheets'] as List;
      final active = workbook['active'] as int? ?? 0;
      if (view['zoomPercent'] != null &&
          active >= 0 &&
          active < sheets.length &&
          identical(sheets[active], sheet)) {
        (workbook['settings'] ??= <String, Object?>{})['zoomPercent'] =
            view['zoomPercent'];
      }
      sheet['collapsed'] = List<int>.from(view['collapsed'] as List);
      for (final item in view['views'] as List) {
        final model = (cells['B${item[0]}'] as Map)['cardModel'];
        if (model is Map && model['type'] == 'dual') model['view'] = item[1];
      }
    }
  }
}
