import 'package:equatable/equatable.dart';

/// An expense or income: one row of the item table.
final class Item extends Equatable {
  final DateTime date;
  final String description;
  final String category;
  final String subcategory;

  /// The amount in yen: negative for an expense, positive for income.
  final int amount;
  final String paymentMethod;

  /// The name of the person who paid. Empty if it isn't known.
  final String payer;

  /// A one-line note. Empty if there is none.
  final String memo;

  /// The 0-based sheet row this item was read from, or null if it is new.
  ///
  /// Only a hint, since the sheet can change at any time. It is therefore not
  /// part of equality.
  final int? rowIndex;

  const Item({
    required this.date,
    required this.description,
    required this.category,
    required this.subcategory,
    required this.amount,
    required this.paymentMethod,
    this.payer = '',
    this.memo = '',
    this.rowIndex,
  });

  /// This item with the given values in place of its own.
  Item copyWith({
    String? category,
    String? subcategory,
    String? paymentMethod,
    String? payer,
    int? rowIndex,
  }) => Item(
    date: date,
    description: description,
    category: category ?? this.category,
    subcategory: subcategory ?? this.subcategory,
    amount: amount,
    paymentMethod: paymentMethod ?? this.paymentMethod,
    payer: payer ?? this.payer,
    memo: memo,
    rowIndex: rowIndex ?? this.rowIndex,
  );

  @override
  List<Object?> get props => [
    date,
    description,
    category,
    subcategory,
    amount,
    paymentMethod,
    payer,
    memo,
  ];
}

/// The positions of [wanted] in [candidates], or null if one isn't there.
///
/// Among equal items, prefers the one in the same row. Never returns a position
/// twice.
List<int>? locateItems(List<Item> wanted, List<Item?> candidates) {
  final positions = <int>[];
  for (final item in wanted) {
    final matches = [
      for (final (position, candidate) in candidates.indexed)
        if (candidate == item && !positions.contains(position)) position,
    ];
    if (matches.isEmpty) return null;
    positions.add(
      matches.firstWhere(
        (position) => candidates[position]!.rowIndex == item.rowIndex,
        orElse: () => matches.first,
      ),
    );
  }
  return positions;
}
