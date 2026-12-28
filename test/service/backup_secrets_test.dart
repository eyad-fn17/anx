import 'dart:convert';

import 'package:anx_reader/service/backup_secrets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final providers = jsonEncode([
    {
      'id': 'p',
      'url': 'https://a',
      'max_tokens': '5',
      'apiKeys': [
        {'id': 'k', 'key': 'sk-secret'},
      ],
    },
  ]);

  test('strips secrets and keeps the other settings', () {
    final out = stripSecrets(providers);
    expect(out, isNot(contains('sk-secret')));
    expect(out, contains('"max_tokens":"5"'));
    expect(stripSecrets('{"password":"x","username":"u"}'),
        '{"password":"","username":"u"}');
  });

  test('restoring keeps this device\'s secrets', () {
    final restored = restoreSecrets(stripSecrets(providers), providers);
    expect(jsonDecode(restored), jsonDecode(providers));
  });

  test('a secret is never moved to a different server', () {
    final restored = restoreSecrets(
      '{"url":"https://b","password":""}',
      '{"url":"https://a","password":"x"}',
    );
    expect(restored, contains('"password":""'));
  });
}
