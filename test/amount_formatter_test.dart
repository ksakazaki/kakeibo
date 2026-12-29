import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:kakeibo/ui/item_dialog/amount_formatter.dart';

void main() {
  TextEditingValue format(String text, {int? cursor}) =>
      AmountFormatter().formatEditUpdate(
        TextEditingValue.empty,
        TextEditingValue(
          text: text,
          selection: TextSelection.collapsed(offset: cursor ?? text.length),
        ),
      );

  test('adds separators', () => expect(format('1234567').text, '1,234,567'));

  test('accepts an empty field', () => expect(format('').text, ''));

  test('drops everything but digits', () => expect(format('-1a2').text, '12'));

  test('keeps the cursor in place', () {
    // "1|234" with a 9 typed after the 1.
    final value = format('19,234', cursor: 2);
    expect(value.text, '19,234');
    // Still in front of the 234.
    expect(value.selection.baseOffset, 3);
  });
}
