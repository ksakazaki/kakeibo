import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:kakeibo/config.dart';

void main() {
  test('the app shows the version in pubspec.yaml', () {
    final pubspec = File('pubspec.yaml').readAsLinesSync();

    expect(pubspec, contains('version: $appVersion'));
  });
}
