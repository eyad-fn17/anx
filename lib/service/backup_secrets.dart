import 'dart:convert';

/// Keeps passwords and API keys out of backup files. They sit inside JSON
/// strings in preferences, under the field names matched here.
final _secret = RegExp(
  r'^(key|pass|password|api_?key|app_?key|access_?key_?(id|secret)|.*secret|.*token)$',
  caseSensitive: false,
);

bool holdsSecrets(String prefKey) =>
    prefKey == 'aiProviders' ||
    prefKey == 'opdsCatalogs' ||
    prefKey.endsWith('Info') ||
    prefKey.startsWith('aiConfig_') ||
    prefKey.startsWith('translateServiceConfig_') ||
    prefKey.startsWith('onlineTtsConfig_');

/// Blanks every secret field. Text that isn't JSON is dropped, to be safe.
String stripSecrets(String source) {
  Object? strip(Object? v) {
    if (v is List) return v.map(strip).toList();
    if (v is! Map) return v;
    return {
      for (final e in v.entries)
        e.key: e.value is String && _secret.hasMatch('${e.key}')
            ? ''
            : strip(e.value),
    };
  }

  try {
    return jsonEncode(strip(jsonDecode(source)));
  } on FormatException {
    return '{}';
  }
}

/// Fills blanked secrets of [imported] from this device's [existing] value, but
/// only while the server address is unchanged.
String restoreSecrets(String imported, String? existing) {
  Object? id(Object? v) => v is Map ? v['id'] ?? v['url'] : null;

  Object? merge(Object? from, Object? local) {
    if (from is List && local is List) {
      return [
        for (final item in from)
          merge(
            item,
            id(item) == null
                ? null
                : local.where((l) => id(l) == id(item)).firstOrNull,
          ),
      ];
    }
    if (from is! Map || local is! Map) return from;
    if (from['url'] != local['url'] || from['api_url'] != local['api_url']) {
      return from;
    }
    return {
      for (final e in from.entries)
        e.key: e.value == '' && _secret.hasMatch('${e.key}')
            ? local[e.key] ?? ''
            : merge(e.value, local[e.key]),
    };
  }

  if (existing == null) return imported;
  try {
    return jsonEncode(merge(jsonDecode(imported), jsonDecode(existing)));
  } on FormatException {
    return imported;
  }
}
