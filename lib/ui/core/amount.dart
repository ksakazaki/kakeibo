import 'package:flutter/material.dart';
import 'package:intl/intl.dart' as intl;

/// The format of amounts, with thousands separators.
final amountFormat = intl.NumberFormat('#,###');

/// An amount without a sign for expenses, and with a plus sign for income.
///
/// It has the color of the surrounding text.
class Amount extends StatelessWidget {
  final int amount;

  const Amount(this.amount, {super.key});

  @override
  Widget build(BuildContext context) {
    if (amount == 0) return const SizedBox.shrink();
    return Text(
      '${amount > 0 ? '+' : ''}${amountFormat.format(amount.abs())}',
    );
  }
}
