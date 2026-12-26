import 'package:flutter_test/flutter_test.dart';
import 'package:gestor_ufu/modules/contas/application/contas_cell_clipboard.dart';

void main() {
  test(
    'keeps full cells independently of the editor and returns a fresh copy',
    () {
      final cache = ContasCellClipboard();
      final block = {
        'text': '1234567890.75\n20',
        'entries': [
          {
            'cell': {'v': 1234567890.75, 'note': 'Compra\nObservação'},
          },
          {
            'cell': {'f': 'E11*2', 'note': 'Fórmula'},
          },
        ],
      };
      cache.remember(block['text']! as String, block);
      block['entries'] = [];
      final restored = cache.read('1234567890.75\r\n20') as Map;
      expect((restored['entries'] as List).length, 2);
      (restored['entries'] as List).clear();
      expect(
        ((cache.read('1234567890.75\n20') as Map)['entries'] as List).length,
        2,
      );
    },
  );

  test('external clipboard change discards cell notes permanently', () {
    final cache = ContasCellClipboard();
    cache.remember('10', {'text': '10', 'note': 'Original'});
    expect(cache.read('20'), isNull);
    expect(cache.read('10'), isNull);
  });

  test(
    'plain text copy replaces rich contents without retaining stale notes',
    () {
      final cache = ContasCellClipboard();
      cache.remember('10', {'text': '10', 'note': 'Original'});
      cache.remember('10', null);
      expect(cache.read('10'), isNull);
      cache.remember('10', {'text': '20'});
      expect(cache.read('10'), isNull);
    },
  );
}
