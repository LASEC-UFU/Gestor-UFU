import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart' as hash;
import 'package:flutter_test/flutter_test.dart';
import 'package:gestor_ufu/data/services/shared_folder/folder_sync_engine.dart';
import 'package:gestor_ufu/data/services/shared_folder/preferences_snapshot.dart';

void main() {
  test('preserves the existing canonical JSON and checksum', () async {
    final values = <String, Object?>{
      'z': ['a', 'b'],
      'a': 1,
      'null': null,
      'bool': true,
    };
    final snapshot = await encodePreferencesSnapshot(values);
    expect(snapshot.text, FolderSyncEngine.canonical(values));
    expect(
      snapshot.digest,
      hash.sha256.convert(utf8.encode(snapshot.text)).toString(),
    );
    expect(await preferencesDigestAsync(snapshot.text), snapshot.digest);
  });

  test(
    'unchanged groups reuse snapshots; changed values and removals invalidate',
    () async {
      var computations = 0;
      final cache = PreferencesSnapshotCache(
        encode: (values) {
          computations++;
          return encodePreferencesSnapshot(values);
        },
      );
      final original = await cache.get('group', {'a': 1, 'b': 'text'});
      for (var i = 0; i < 20; i++) {
        expect(await cache.get('group', {'b': 'text', 'a': 1}), same(original));
      }
      expect(computations, 1);
      expect(
        (await cache.get('group', {'a': 2, 'b': 'text'})).text,
        '{"a":2,"b":"text"}',
      );
      expect((await cache.get('group', {'a': 2})).text, '{"a":2}');
      await cache.get('other', {'a': 2});
      expect(computations, 4);
    },
  );

  test(
    'mutable lists, nested JSON order, numeric types and signed zero are observed',
    () async {
      final cache = PreferencesSnapshotCache();
      final list = ['a'];
      final values = <String, Object?>{'list': list};
      final before = await cache.get('list', values);
      list.add('b');
      final after = await cache.get('list', values);
      expect(after.text, '{"list":["a","b"]}');
      expect(after.digest, isNot(before.digest));
      final samples = <Object?>[
        1,
        1.0,
        0.0,
        -0.0,
        {'a': 1, 'b': 2},
        {'b': 2, 'a': 1},
      ];
      for (final sample in samples) {
        final snapshot = await cache.get('types', {'value': sample});
        expect(snapshot.text, FolderSyncEngine.canonical({'value': sample}));
      }
    },
  );

  test(
    'large snapshots yield the event loop and support ordinary heartbeat events',
    () async {
      final value = List.filled(2 * 1024 * 1024, 'x').join();
      var heartbeat = false;
      Timer.run(() => heartbeat = true);
      final snapshot = await encodePreferencesSnapshot({'value': value});
      expect(heartbeat, isTrue);
      expect(snapshot.text, '{"value":"$value"}');
      expect(await preferencesDigestAsync(snapshot.text), snapshot.digest);
    },
  );
}
