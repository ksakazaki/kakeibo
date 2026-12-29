import 'package:flutter/material.dart';

import '../../data/item_repository.dart';
import '../../data/monthly_summary.dart';
import '../../data/tag_colors.dart';
import '../../state/kakeibo_controller.dart';
import '../core/amount.dart';
import '../core/busy_bar.dart';
import '../core/tag.dart';

/// A screen with the income and expenses of one month.
///
/// It shows them by category, subcategory and member.
///
/// It covers all items, including those that are hidden in the list.
class SummaryScreen extends StatefulWidget {
  final KakeiboController controller;

  /// The month to start with, or null for the latest one.
  final YearMonth? initialMonth;

  const SummaryScreen({super.key, required this.controller, this.initialMonth});

  @override
  State<SummaryScreen> createState() => _SummaryScreenState();
}

class _SummaryScreenState extends State<SummaryScreen> {
  late YearMonth? _month = widget.initialMonth;

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final repository = controller.repository;
        return Scaffold(
          appBar: AppBar(
            title: const Text('集計'),
            actions: [
              IconButton(
                icon: const Icon(Icons.refresh),
                tooltip: '更新',
                onPressed: controller.isBusy ? null : controller.refresh,
              ),
            ],
            bottom: BusyBar(isBusy: controller.isBusy),
          ),
          body: repository == null || repository.items.isEmpty
              ? const Center(child: Text('データがありません。'))
              : SafeArea(child: _buildSummary(repository)),
        );
      },
    );
  }

  Widget _buildSummary(ItemRepository repository) {
    final months = repository.months();
    // The month may have lost its last item since it was selected.
    final selected = _month;
    final position = selected == null ? -1 : months.indexOf(selected);
    final index = position < 0 ? months.length - 1 : position;
    final month = months[index];

    return Column(
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            IconButton(
              icon: const Icon(Icons.chevron_left),
              tooltip: '前の月',
              onPressed: index == 0
                  ? null
                  : () => setState(() => _month = months[index - 1]),
            ),
            Text(
              '${month.year}年${month.month}月',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            IconButton(
              icon: const Icon(Icons.chevron_right),
              tooltip: '次の月',
              onPressed: index == months.length - 1
                  ? null
                  : () => setState(() => _month = months[index + 1]),
            ),
          ],
        ),
        Expanded(
          child: _SummaryTable(
            repository: repository,
            summary: MonthlySummary.of(repository, month),
          ),
        ),
      ],
    );
  }
}

/// The table with a row per category and subcategory, and a column per member.
class _SummaryTable extends StatelessWidget {
  static const _subcategoryStyle = TextStyle(color: Colors.black54);
  static const _totalStyle = TextStyle(fontWeight: FontWeight.w700);

  final ItemRepository repository;
  final MonthlySummary summary;

  const _SummaryTable({required this.repository, required this.summary});

  @override
  Widget build(BuildContext context) {
    // Without any names, a column per member would only repeat the total.
    final members = summary.members.any((member) => member.isNotEmpty)
        ? summary.members
        : const <String>[];

    DataRow buildRow(
      Widget label,
      int Function(String? member) amountOf, {
      TextStyle? style,
      bool showsZero = false,
    }) {
      return DataRow(
        cells: [
          DataCell(label),
          for (final member in [...members, null])
            DataCell(
              Text(
                _format(amountOf(member), showsZero: showsZero),
                style: style,
              ),
            ),
        ],
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: ConstrainedBox(
            constraints: BoxConstraints(minWidth: constraints.maxWidth),
            child: DataTable(
              columnSpacing: 20.0,
              horizontalMargin: 16.0,
              columns: [
                const DataColumn(label: Text('カテゴリ')),
                for (final member in members)
                  DataColumn(
                    label: Text(member.isEmpty ? '未設定' : member),
                    numeric: true,
                  ),
                const DataColumn(label: Text('合計'), numeric: true),
              ],
              rows: [
                for (final category in summary.categories) ...[
                  buildRow(
                    _buildCategory(category),
                    (member) =>
                        summary.balance(category: category, member: member),
                  ),
                  for (final subcategory in summary.subcategoriesOf(category))
                    buildRow(
                      _buildSubcategory(subcategory),
                      (member) => summary.balance(
                        category: category,
                        subcategory: subcategory,
                        member: member,
                      ),
                      style: _subcategoryStyle,
                    ),
                ],
                buildRow(
                  const Text('収入', style: _totalStyle),
                  (member) => summary.income(member: member),
                  style: _totalStyle,
                  showsZero: true,
                ),
                buildRow(
                  const Text('支出', style: _totalStyle),
                  (member) => summary.expenses(member: member),
                  style: _totalStyle,
                  showsZero: true,
                ),
                buildRow(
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
