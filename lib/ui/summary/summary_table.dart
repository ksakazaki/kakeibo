import 'package:flutter/material.dart';

import '../../data/item_repository.dart';
import '../../data/monthly_summary.dart';
import '../../data/tag_colors.dart';
import '../core/amount.dart';
import '../core/tag.dart';

/// The table with a row per category and subcategory, and a column per member.
///
/// Has lines only below the headings and above the totals. Elsewhere, the space
/// above each category keeps the rows apart.
class SummaryTable extends StatelessWidget {
  static const _subcategoryStyle = TextStyle(color: Colors.black54);
  static const _totalStyle = TextStyle(fontWeight: FontWeight.w700);

  static const _narrowPadding = EdgeInsets.symmetric(vertical: 2.0);
  static const _categoryPadding = EdgeInsets.only(top: 8.0, bottom: 2.0);
  static const _headingPadding = EdgeInsets.symmetric(vertical: 6.0);

  final ItemRepository repository;
  final MonthlySummary summary;

  const SummaryTable({
    super.key,
    required this.repository,
    required this.summary,
  });

  @override
  Widget build(BuildContext context) {
    // Without any names, a column per member would only repeat the total.
    final members = summary.members.any((member) => member.isNotEmpty)
        ? summary.members
        : const <String>[];
    final line = Divider.createBorderSide(context);

    TableRow buildAmountRow(
      Widget label,
      int Function(String? member) amountOf, {
      EdgeInsets padding = _narrowPadding,
      TextStyle? style,
      Border? border,
      bool showsZero = false,
    }) => _buildRow(
      label,
      [
        for (final member in [...members, null])
          _format(amountOf(member), showsZero: showsZero),
      ],
      padding: padding,
      style: style,
      border: border,
    );

    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: ConstrainedBox(
          constraints: BoxConstraints(minWidth: constraints.maxWidth),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16.0),
            child: Table(
              defaultColumnWidth: const IntrinsicColumnWidth(),
              // The names take up the space that the amounts leave.
              columnWidths: const {0: IntrinsicColumnWidth(flex: 1)},
              children: [
                _buildRow(
                  const Text('カテゴリ', style: _totalStyle),
                  [
                    for (final member in members)
                      member.isEmpty ? '未設定' : member,
                    '合計',
                  ],
                  padding: _headingPadding,
                  style: _totalStyle,
                  border: Border(bottom: line),
                ),
                for (final category in summary.categories) ...[
                  buildAmountRow(
                    _buildCategory(category),
                    (member) =>
                        summary.balance(category: category, member: member),
                    padding: _categoryPadding,
                  ),
                  for (final subcategory in summary.subcategoriesOf(category))
                    buildAmountRow(
                      _buildSubcategory(subcategory),
                      (member) => summary.balance(
                        category: category,
                        subcategory: subcategory,
                        member: member,
                      ),
                      style: _subcategoryStyle,
                    ),
                ],
                buildAmountRow(
                  const Text('収入', style: _totalStyle),
                  (member) => summary.income(member: member),
                  padding: _categoryPadding,
                  style: _totalStyle,
                  border: Border(top: line),
                  showsZero: true,
                ),
                buildAmountRow(
                  const Text('支出', style: _totalStyle),
                  (member) => summary.expenses(member: member),
                  style: _totalStyle,
                  showsZero: true,
                ),
                buildAmountRow(
                  const Text('収支', style: _totalStyle),
                  (member) => summary.balance(member: member),
                  style: _totalStyle,
                  showsZero: true,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  static TableRow _buildRow(
    Widget label,
    List<String> values, {
    required EdgeInsets padding,
    TextStyle? style,
    Border? border,
  }) => TableRow(
    decoration: BoxDecoration(border: border),
    children: [
      Padding(padding: padding, child: label),
      for (final value in values)
        Padding(
          padding: padding.copyWith(left: 20.0),
          child: Text(value, style: style, textAlign: TextAlign.end),
        ),
    ],
  );

  Widget _buildCategory(String category) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(
        Icons.circle,
        size: 12.0,
        color: tagColor(repository.colors[categoryKey(category)]),
      ),
      const SizedBox(width: 8),
      Text(category.isEmpty ? '未設定' : category),
    ],
  );

  Widget _buildSubcategory(String subcategory) => Padding(
    // Aligns the name with that of the category.
    padding: const EdgeInsets.only(left: 20.0),
    child: Text(
      subcategory.isEmpty ? '未設定' : subcategory,
      style: _subcategoryStyle,
    ),
  );

  static String _format(int amount, {required bool showsZero}) =>
      amount == 0 && !showsZero ? '' : amountFormat.format(amount);
}
