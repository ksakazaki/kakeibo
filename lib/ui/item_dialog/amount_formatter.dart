import 'package:flutter/services.dart';

import '../core/amount.dart';

/// A formatter that keeps only digits and adds thousands separators.
class AmountFormatter extends TextInputFormatter {
  static const _maxDigits = 12;
  static final _nonDigits = RegExp(r'[^0-9]');

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final digits = newValue.text.replaceAll(_nonDigits, '');
    if (digits.isEmpty) return TextEditingValue.empty;
    if (digits.length > _maxDigits) return oldValue;

    final formatted = amountFormat.format(int.parse(digits));

    // Keep the cursor in front of the same digits as before.
    final cursor = newValue.selection.end.clamp(0, newValue.text.length);
    final digitsAfterCursor = newValue.text
        .substring(cursor)
        .replaceAll(_nonDigits, '')
        .length;
    var offset = formatted.length;
    for (var remaining = digitsAfterCursor; remaining > 0 && offset > 0;) {
      offset--;
      if (formatted[offset] != ',') remaining--;
    }
    return TextEditingValue(
      text: formatted,
      selection: TextSelection.collapsed(offset: offset),
    );
  }
}

/// The number in [text] as formatted by [AmountFormatter], or 0 if blank.
int parseAmount(String text) => int.tryParse(text.replaceAll(',', '')) ?? 0;
