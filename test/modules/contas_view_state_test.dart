import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gestor_ufu/modules/contas/application/contas_view_state.dart';

Map<String, Object?> workbook() => {
  'sheets': [
    {
      'name': '2027',
      'collapsed': <int>[],
      'cells': {
        'B4': {
          'v': '-',
          'cardModel': {'type': 'dual', 'id': 'card', 'view': 'planned'},
        },
        'C4': {'v': 'Despesas'},
        'E5': {
          'v': -12,
          'f': 'SUM(E6:E7)',
          'note': 'texto',
          'custom': {'align': 'right'},
        },
      },
    },
  ],
};

Map<String, Object?> change({String name = '2027'}) => {
  'sheet': name,
  'structure': [
    [4, 'Despesas', 'card'],
  ],
  'collapsed': [4],
  'views': [
    [4, 'actual'],
  ],
};

void main() {
  test(
    'zoom is local presentation state, validated and restored for the active sheet',
    () {
      final data = workbook();
      final values = jsonEncode(
        ((data['sheets'] as List).single as Map)['cells'],
      );
      final stored = ContasViewState.update(null, {
        ...change(),
        'zoomPercent': 140,
      });
      ContasViewState.apply(data, stored);
      expect((data['settings'] as Map)['zoomPercent'], 140);
      final cells = ((data['sheets'] as List).single as Map)['cells'] as Map;
      expect(
        jsonEncode(cells['E5']),
        jsonEncode((jsonDecode(values) as Map)['E5']),
      );
      for (final zoom in [49, 201, 100.5, '120']) {
        expect(
          () =>
              ContasViewState.update(null, {...change(), 'zoomPercent': zoom}),
          throwsFormatException,
        );
      }
    },
  );
  test(
    'restores presentation without changing notes, values, formulas or styles',
    () {
      final data = workbook();
      final sheet = (data['sheets'] as List).single as Map;
      final cells = sheet['cells'] as Map;
      final value = jsonEncode(cells['E5']);
      final views = ContasViewState.update(null, change());
      ContasViewState.apply(data, views);
      expect(sheet['collapsed'], [4]);
      expect((cells['B4'] as Map)['cardModel']['view'], 'actual');
      expect(jsonEncode(cells['E5']), value);
      expect(
        ContasViewState.update(views, change(name: '2028')).keys,
        containsAll(['2027', '2028']),
      );
    },
  );

  test(
    'ignores stale row/name/id signatures after imports and structural edits',
    () {
      for (final signature in [
        [
          [5, 'Despesas', 'card'],
        ],
        [
          [4, 'Outro', 'card'],
        ],
        [
          [4, 'Despesas', 'new-id'],
        ],
      ]) {
        final data = workbook(), before = jsonEncode(workbook());
        ContasViewState.apply(
          data,
          ContasViewState.update(null, {
            ...change(),
            'structure': signature,
            'collapsed': <int>[],
            'views': <Object>[],
          }),
        );
        expect(jsonEncode(data), before);
      }
    },
  );

  test(
    'rejects malformed row/area preferences; corrupt stored entries are ignored',
    () {
      for (final invalid in [
        null,
        {},
        {
          ...change(),
          'collapsed': [5],
        },
        {
          ...change(),
          'views': [
            [4, 'invalid'],
          ],
        },
        {
          ...change(),
          'structure': [
            [4, 'Despesas', 'card'],
            [4, 'Despesas', 'card'],
          ],
        },
      ]) {
        expect(
          () => ContasViewState.update(null, invalid),
          throwsFormatException,
        );
      }
      expect(ContasViewState.update({'bad': {}}, change()).keys, ['2027']);
      final data = workbook(), before = jsonEncode(workbook());
      ContasViewState.apply(data, {'2027': {}});
      expect(jsonEncode(data), before);
    },
  );

  test(
    'repeated small file writes never rewrite financial preferences',
    () async {
      final dir = await Directory.systemTemp.createTemp('contas-view-store-');
      addTearDown(() => dir.delete(recursive: true));
      var directoryCalls = 0;
      final store = ContasViewStore(
        directory: () async {
          directoryCalls++;
          return dir;
        },
      );
      final financial = File('${dir.path}/shared_preferences.json');
      await financial.writeAsString('unchanged financial contents');
      final original = await financial.stat();
      expect(await store.read(), isNull);
      for (var i = 0; i < 12; i++) {
        final view = ContasViewState.update(null, {
          ...change(),
          'collapsed': i.isEven ? [4] : <int>[],
        });
        await store.write(view);
        expect(await store.read(), view);
        expect(
          await File('${dir.path}/contas-view.json').length(),
          lessThan(1000),
        );
      }
      expect(await financial.readAsString(), 'unchanged financial contents');
      expect((await financial.stat()).modified, original.modified);
      expect(await File('${dir.path}/contas-view.json.tmp').exists(), isFalse);
      await store.clear();
      expect(await store.read(), isNull);
      await File('${dir.path}/contas-view.json').writeAsString('broken');
      expect(await store.read(), isNull);
      expect(directoryCalls, 1);
    },
  );
  test('failed directory resolution can be retried', () async {
    final dir = await Directory.systemTemp.createTemp('contas-view-retry-');
    addTearDown(() => dir.delete(recursive: true));
    var calls = 0;
    final store = ContasViewStore(
      directory: () async {
        if (calls++ == 0) {
          throw const FileSystemException('temporarily unavailable');
        }
        return dir;
      },
    );
    await expectLater(store.read(), throwsA(isA<FileSystemException>()));
    expect(await store.read(), isNull);
    expect(calls, 2);
  });
}
