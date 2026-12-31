import 'dart:convert';
import 'dart:isolate';

import 'package:crypto/crypto.dart' as hash;

const _backgroundThreshold = 256 * 1024;

class PreferencesSnapshot {
  const PreferencesSnapshot(this.text, this.digest);
  final String text;
  final String digest;
}

String preferencesDigest(String text) =>
    hash.sha256.convert(utf8.encode(text)).toString();

Future<String> preferencesDigestAsync(String text) =>
    text.length >= _backgroundThreshold
    ? Isolate.run(() => preferencesDigest(text))
    : Future.value(preferencesDigest(text));

PreferencesSnapshot _encode(Map<String, Object?> values) {
  final sorted = Map<String, Object?>.fromEntries(
    values.entries.toList()..sort((a, b) => a.key.compareTo(b.key)),
  );
  final text = jsonEncode(sorted);
  return PreferencesSnapshot(text, preferencesDigest(text));
}

int _textSize(Object? value) {
  if (value is String) return value.length;
  if (value is List) {
    return value.fold<int>(0, (size, item) => size + _textSize(item));
  }
  if (value is Map) {
    return value.values.fold<int>(0, (size, item) => size + _textSize(item));
  }
  return 0;
}

Object? _copy(Object? value) {
  if (value is List) return [for (final item in value) _copy(item)];
  if (value is Map) {
    return {for (final entry in value.entries) entry.key: _copy(entry.value)};
  }
  return value; // Preference strings and scalar values are immutable.
}

bool _sameValue(Object? a, Object? b) {
  if (identical(a, b)) return true;
  if (a is String && b is String) return a == b;
  if (a is List && b is List) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!_sameValue(a[i], b[i])) return false;
    }
    return true;
  }
  if (a is Map && b is Map) {
    if (a.length != b.length) return false;
    final other = b.entries.iterator;
    for (final entry in a.entries) {
      if (!other.moveNext() ||
          entry.key != other.current.key ||
          !_sameValue(entry.value, other.current.value)) {
        return false;
      }
    }
    return true;
  }
  if (a.runtimeType != b.runtimeType || a != b) return false;
  // JSON distinguishes 1 from 1.0, and 0.0 from -0.0.
  return a is! double || a != 0 || a.isNegative == (b as double).isNegative;
}

bool _sameValues(Map<String, Object?> a, Map<String, Object?> b) =>
    a.length == b.length &&
    a.entries.every(
      (entry) =>
          b.containsKey(entry.key) && _sameValue(entry.value, b[entry.key]),
    );

Future<PreferencesSnapshot> encodePreferencesSnapshot(
  Map<String, Object?> values,
) => _textSize(values) >= _backgroundThreshold
    ? Isolate.run(() => _encode(values))
    : Future.value(_encode(values));

/// Keep the exact existing canonical JSON and SHA-256 protocol, but avoid
/// serializing/hash-processing megabytes of unchanged preferences every poll.
class PreferencesSnapshotCache {
  PreferencesSnapshotCache({
    Future<PreferencesSnapshot> Function(Map<String, Object?>)? encode,
  }) : _encodeSnapshot = encode ?? encodePreferencesSnapshot;

  final Future<PreferencesSnapshot> Function(Map<String, Object?>)
  _encodeSnapshot;
  final _entries =
      <String, ({Map<String, Object?> values, PreferencesSnapshot snapshot})>{};

  Future<PreferencesSnapshot> get(
    String group,
    Map<String, Object?> values,
  ) async {
    final old = _entries[group];
    if (old != null && _sameValues(old.values, values)) return old.snapshot;
    final copy = {
      for (final entry in values.entries) entry.key: _copy(entry.value),
    };
    final snapshot = await _encodeSnapshot(copy);
    _entries[group] = (values: copy, snapshot: snapshot);
    return snapshot;
  }
}
