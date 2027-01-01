// Paket je cist Dart: Jaspr aplikacija ne moze da uveze Flutter paket (KT4).
// Cita fajlove paketa sa diska, pa radi samo na VM-u.
@TestOn('vm')
library;

import 'dart:io';

import 'package:test/test.dart';

const _forbidden = [
  'package:flutter',
  'package:radioroom_ui',
  'dart:io',
  'dart:ui',
  'dart:ffi',
  'dart:js_interop',
];

void main() {
  test('pubspec nema Flutter', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    expect(pubspec, isNot(contains('sdk: flutter')));
    expect(pubspec, isNot(contains('radioroom_ui')));
  });

  test('lib ne uvozi Flutter ni biblioteke platforme', () {
    final sources = Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((file) => file.path.endsWith('.dart'));
    expect(sources, isNotEmpty);
    for (final file in sources) {
      final imports = file.readAsLinesSync().where(
        (line) => line.startsWith('import ') || line.startsWith('export '),
      );
      for (final line in imports) {
        for (final forbidden in _forbidden) {
          expect(line, isNot(contains(forbidden)), reason: file.path);
        }
      }
    }
  });
}
