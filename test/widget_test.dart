import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zoonl_live/core/zoonl_theme.dart';

void main() {
  test('ZOONL screens share the app theme and transparent scaffold', () {
    expect(ZoonlTheme.dark.scaffoldBackgroundColor, Colors.transparent);
    expect(ZoonlTheme.dark.colorScheme.primary, ZoonlTheme.champagne);
    expect(ZoonlTheme.dark.appBarTheme.backgroundColor, Colors.transparent);
  });
}
