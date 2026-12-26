import 'dart:convert';

/// Keeps cell metadata alongside the plain text supported by Flutter's clipboard.
/// Only retained in memory, and discarded when the system text changes.
class ContasCellClipboard {
  static final shared = ContasCellClipboard();
  String? _text;
  String? _payload;

  void remember(String text, Object? block) {
    _text = null;
    _payload = null;
    if (block is! Map || block['text'] != text) return;
    final encoded = jsonEncode(block);
    if (encoded.length > 8000000) return;
    _text = _normalize(text);
    _payload = encoded;
  }

  Object? read(String text) {
    if (_text != _normalize(text)) {
      _text = null;
      _payload = null;
    }
    return _payload == null ? null : jsonDecode(_payload!);
  }

  String _normalize(String text) => text.replaceAll('\r\n', '\n');
}
