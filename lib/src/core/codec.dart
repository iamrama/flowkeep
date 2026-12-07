import 'dart:convert';
import 'dart:math';

import '../exceptions/exceptions.dart';

final Random _random = Random.secure();

/// 128 random bits as hex.
String newId() => List.generate(
      16,
      (_) => _random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();

/// CRC-32. Detects damaged rows; it is not a tamper-proof signature.
int crc32(String text) {
  var crc = 0xFFFFFFFF;
  for (final byte in utf8.encode(text)) {
    crc ^= byte;
    for (var i = 0; i < 8; i++) {
      crc = (crc & 1) == 1 ? (crc >> 1) ^ 0xEDB88320 : crc >> 1;
    }
  }
  return crc ^ 0xFFFFFFFF;
}

/// Validates JSON compatibility, drops sensitive keys and sorts map keys so
/// that equal states encode to equal strings.
class Sanitizer {
  Sanitizer(Set<String> sensitive, Set<String> allowed)
      : _blocked = sensitive.map(_normalize).toSet()
          ..removeAll(allowed.map(_normalize));

  final Set<String> _blocked;

  static String _normalize(String key) =>
      key.toLowerCase().replaceAll(RegExp(r'[_\-\s]'), '');

  Map<String, Object?> clean(Map<String, Object?> map) =>
      _clean(map, r'$', <Object>{})! as Map<String, Object?>;

  Object? _clean(Object? value, String path, Set<Object> seen) {
    switch (value) {
      case null || bool() || String() || int():
        return value;
      case double d when d.isFinite:
        return d;
      case Map<dynamic, dynamic> map:
        _enter(map, path, seen);
        final keys = <String>[];
        for (final key in map.keys) {
          if (key is! String) {
            throw FlowKeepSerializationException('Non-string key at $path');
          }
          if (!_blocked.contains(_normalize(key))) keys.add(key);
        }
        keys.sort();
        final result = <String, Object?>{
          for (final k in keys) k: _clean(map[k], '$path.$k', seen),
        };
        seen.remove(map);
        return result;
      case List<dynamic> list:
        _enter(list, path, seen);
        final result = <Object?>[
          for (var i = 0; i < list.length; i++)
            _clean(list[i], '$path[$i]', seen),
        ];
        seen.remove(list);
        return result;
      default:
        throw FlowKeepSerializationException(
          'Value of type ${value.runtimeType} at $path is not '
          'JSON-compatible. Convert it with a FlowSerializer first.',
        );
    }
  }

  void _enter(Object value, String path, Set<Object> seen) {
    if (!seen.add(value)) {
      throw FlowKeepSerializationException('Cyclic value at $path');
    }
  }
}
