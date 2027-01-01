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

  test('drops everything that cannot be part of a calculation', () {
    expect(format('-1a2').text, '12');
    expect(format('1..5.2').text, '1.52');
  });

  test('formats calculations', () {
    expect(format('1200*3+500').text, '1,200×3+500');
    expect(format('100+-20').text, '100−20');
    expect(format('100/.5').text, '100÷0.5');
    expect(format('100+').text, '100+');
  });

  test('calculates', () {
    expect(calculateAmount(''), 0);
    expect(calculateAmount('1,200'), 1200);
    expect(calculateAmount('1,200×3+500'), 4100);
    expect(calculateAmount('500+1,200×3−100÷4'), 4075);
    expect(calculateAmount('1,000×1.08'), 1080);
    expect(calculateAmount('1,000÷3'), 333);
    // While the user is still typing.
    expect(calculateAmount('1,200+'), 1200);
    expect(calculateAmount('12.'), 12);
    // Not possible as an amount.
    expect(calculateAmount('100÷0'), 0);
    expect(calculateAmount('100−300'), 0);
  });

  test('keeps the cursor in place', () {
    // "1|234" with a 9 typed after the 1.
    final value = format('19,234', cursor: 2);
    expect(value.text, '19,234');
    // Still in front of the 234.
    expect(value.selection.baseOffset, 3);
  });
}
