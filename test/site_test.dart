import 'dart:io';

import 'package:test/test.dart';

/// Grep-level checks on the standalone page: it must stay self-contained, call
/// the API with the key header, and keep the key encrypted when it can.
void main() {
  final index = File('site/index.html').readAsStringSync();
  final script = File('site/assets/app.js').readAsStringSync();

  test('the page references the assets it ships with', () {
    const refs = {
      './assets/app.css': 'site/assets/app.css',
      './assets/site.css': 'site/assets/site.css',
      './assets/app.js': 'site/assets/app.js',
      './assets/favicon.svg': 'site/assets/favicon.svg',
    };
    for (final entry in refs.entries) {
      expect(index.contains(entry.key), isTrue, reason: entry.key);
      expect(File(entry.value).existsSync(), isTrue, reason: entry.value);
    }
    expect(index, contains('id="settings"'));
    expect(index, contains('id="results-empty"'));
  });

  test('the script sends the key as a header and encrypts it at rest', () {
    expect(script, contains("'X-API-Key'"));
    expect(script, contains("{ name: 'AES-GCM', length: 256 }, false"));
    expect(script, contains('indexedDB'));
    expect(script, contains('localStorage'));
  });
}
