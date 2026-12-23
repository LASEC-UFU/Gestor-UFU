import 'dart:convert';

String commandFieldText(Object? value) => value == null
    ? ''
    : value is List || value is Map
    ? jsonEncode(value)
    : '$value';
