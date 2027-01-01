import 'package:flutter/services.dart';

import '../core/amount.dart';

/// A formatter for an amount, or a calculation such as "1,200×3+500".
///
/// Keeps only digits, decimal points and operators, and adds thousands
/// separators.
class AmountFormatter extends TextInputFormatter {
  static const _maxDigits = 12;

  /// What can be typed on a keyboard, mapped to what is shown.
  static const _operators = {
    '+': '+',
    '-': '−',
    '−': '−',
    '*': '×',
    '×': '×',
    '/': '÷',
    '÷': '÷',
  };
  static final _digit = RegExp('[0-9]');
  static final _number = RegExp(r'(\d+)(\.\d*)?');
  static final _ignored = RegExp(r'[^0-9.+\-−*×/÷]');

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final expression = _clean(newValue.text);
    if (expression.isEmpty) return TextEditingValue.empty;
    final hasLongNumber = _number
        .allMatches(expression)
        .any((match) => match[1]!.length > _maxDigits);
    if (hasLongNumber) return oldValue;

    final formatted = expression.replaceAllMapped(
      _number,
      (match) => amountFormat.format(int.parse(match[1]!)) + (match[2] ?? ''),
    );

    // Keep the cursor in front of the same characters as before.
    final cursor = newValue.selection.end.clamp(0, newValue.text.length);
    final lengthAfterCursor = newValue.text
        .substring(cursor)
        .replaceAll(_ignored, '')
        .length;
    var offset = formatted.length;
    for (var remaining = lengthAfterCursor; remaining > 0 && offset > 0;) {
      offset--;
      if (formatted[offset] != ',') remaining--;
    }
    return TextEditingValue(
      text: formatted,
      selection: TextSelection.collapsed(offset: offset),
    );
  }

  /// Turns [text] into numbers with a single operator between them.
  ///
  /// An operator replaces the one before it. There can be one at the end, since
  /// the user is still typing.
  static String _clean(String text) {
    var result = '';
    var hasPoint = false;
    for (final character in text.split('')) {
      final endsWithDigit =
          result.isNotEmpty && _digit.hasMatch(result[result.length - 1]);
      if (_digit.hasMatch(character)) {
        result += character;
      } else if (character == '.' && !hasPoint) {
        result += endsWithDigit ? '.' : '0.';
        hasPoint = true;
      } else if (_operators[character] case final operator?
          when result.isNotEmpty) {
        if (!endsWithDigit) result = result.substring(0, result.length - 1);
        result += operator;
        hasPoint = false;
      }
    }
    return result;
  }
}

final _operation = RegExp(r'([+−×÷]?)(\d+(?:\.\d+)?)');

/// The result of the calculation in [text], as formatted by [AmountFormatter].
///
/// It is rounded to whole yen. Multiplies and divides first, and ignores an
/// operator at the end. Returns 0 if there is no result that can be an amount,
/// which has to be positive.
int calculateAmount(String text) {
  var sum = 0.0;
  var term = 0.0;
  for (final match in _operation.allMatches(text.replaceAll(',', ''))) {
    final number = double.parse(match[2]!);
    switch (match[1]) {
      case '×':
        term *= number;
      case '÷':
        term /= number;
      case '−':
        sum += term;
        term = -number;
      default:
        sum += term;
        term = number;
    }
  }
  final result = sum + term;
  return result > 0 && result < 1e12 ? result.round() : 0;
}
