import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/amount.dart';
import 'amount_formatter.dart';

const _delete = 'delete';
const _clear = 'C';
const _equals = '=';
const _close = 'close';

const _keys = [
  ['7', '8', '9', '÷', _delete],
  ['4', '5', '6', '×', _clear],
  ['1', '2', '3', '−', _equals],
  ['0', '00', '.', '+', _close],
];

/// A calculator that takes the place of the keyboard for an amount.
///
/// Types into [controller], whose text field keeps the focus.
class AmountCalculator extends StatelessWidget {
  final TextEditingController controller;

  /// The height that the calculator can take up at most.
  final double maxHeight;
  final VoidCallback onClosed;

  const AmountCalculator({
    super.key,
    required this.controller,
    required this.maxHeight,
    required this.onClosed,
  });

  void _press(String key) {
    switch (key) {
      case _delete:
        _deleteBackwards();
      case _clear:
        controller.clear();
      case _equals:
        showResult(controller);
      case _close:
        onClosed();
      default:
        final (:start, :end) = _selectedRange;
        _replace(start, end, key);
    }
  }

  /// The selected part of the text, or the position of the cursor.
  ({int start, int end}) get _selectedRange {
    final TextEditingValue(:text, :selection) = controller.value;
    return selection.isValid
        ? (start: selection.start, end: selection.end)
        : (start: text.length, end: text.length);
  }

  void _deleteBackwards() {
    var (:start, :end) = _selectedRange;
    if (start == end) {
      // The formatter would only add a separator again.
      if (start > 0 && controller.text[start - 1] == ',') start--;
      if (start > 0) start--;
    }
    _replace(start, end, '');
  }

  /// Replaces a part of the text in the same way as typing would.
  void _replace(int start, int end, String newText) {
    final value = controller.value;
    controller.value = AmountFormatter().formatEditUpdate(
      value,
      TextEditingValue(
        text: value.text.replaceRange(start, end, newText),
        selection: TextSelection.collapsed(offset: start + newText.length),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final keyHeight = math.min(52.0, maxHeight / _keys.length);
    // A tap on a key must not count as one outside of the text field, which
    // would close the calculator.
    return TextFieldTapRegion(
      child: ExcludeFocus(
        child: Material(
          color: Theme.of(context).colorScheme.surfaceContainer,
          child: Center(
            heightFactor: 1.0,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480.0),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final row in _keys)
                    SizedBox(
                      height: keyHeight,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (final key in row)
                            Expanded(child: _buildKey(context, key)),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildKey(BuildContext context, String key) {
    final isNumeric = key == '.' || int.tryParse(key) != null;
    return TextButton(
      style: TextButton.styleFrom(
        // The others have the accent color.
        foregroundColor: isNumeric
            ? Theme.of(context).colorScheme.onSurface
            : null,
        minimumSize: Size.zero,
        padding: EdgeInsets.zero,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        textStyle: const TextStyle(fontSize: 22.0),
      ),
      onPressed: () => _press(key),
      child: switch (key) {
        _delete => const Icon(Icons.backspace_outlined, semanticLabel: '1文字削除'),
        _close => const Icon(Icons.keyboard_hide, semanticLabel: '閉じる'),
        _ => Text(key),
      },
    );
  }
}

/// Replaces the calculation in [controller] with its result, if it has one.
void showResult(TextEditingController controller) {
  final amount = calculateAmount(controller.text);
  if (amount == 0) return;
  final text = amountFormat.format(amount);
  if (text == controller.text) return;
  controller.value = TextEditingValue(
    text: text,
    selection: TextSelection.collapsed(offset: text.length),
  );
}
