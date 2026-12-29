import 'package:flutter/material.dart';
import 'package:intl/intl.dart' as intl;

import '../../data/item.dart';
import '../../data/item_repository.dart';
import '../core/item_card.dart';
import '../core/item_summary.dart';

final _weekdayFormat = intl.DateFormat.E('ja');

/// The items of one day, which can be reordered by holding and dragging them.
class ItemGroup extends StatelessWidget {
  final ItemRepository repository;
  final DateTime date;
  final List<Item> items;
  final ValueChanged<Item> onItemTapped;

  /// Called with [items] in their new order.
  final ValueChanged<List<Item>> onItemsReordered;

  const ItemGroup({
    super.key,
    required this.repository,
    required this.date,
    required this.items,
    required this.onItemTapped,
    required this.onItemsReordered,
  });

  void _move(int oldIndex, int newIndex) {
    if (oldIndex == newIndex) return;
    final newItems = [...items];
    newItems.insert(newIndex, newItems.removeAt(oldIndex));
    onItemsReordered(newItems);
  }

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _DayAvatar(
          date: date,
          highlight: DateUtils.isSameDay(date, DateTime.now()),
        ),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.only(bottom: 10.0),
            // A single item has nowhere to go.
            child: items.length == 1
                ? _buildItem(items.single)
                : _buildReorderableItems(),
          ),
        ),
      ],
    );
  }

  Widget _buildReorderableItems() {
    final keys = _keysOf(items);
    return ReorderableListView.builder(
      // The list of days does the scrolling.
      shrinkWrap: true,
      primary: false,
      physics: const NeverScrollableScrollPhysics(),
      buildDefaultDragHandles: false,
      proxyDecorator: (child, _, animation) => ScaleTransition(
        scale: animation.drive(Tween(begin: 1.0, end: 1.04)),
        child: Material(type: MaterialType.transparency, child: child),
      ),
      itemCount: items.length,
      onReorderItem: _move,
      itemBuilder: (_, index) => ReorderableDelayedDragStartListener(
        key: keys[index],
        index: index,
        child: _buildItem(items[index]),
      ),
    );
  }

  /// Keys that stay the same when the sheet is read again.
  ///
  /// Equal items are told apart by counting them.
  static List<Key> _keysOf(List<Item> items) {
    final counts = <Item, int>{};
    final keys = <Key>[];
    for (final item in items) {
      final count = counts[item] ?? 0;
      counts[item] = count + 1;
      keys.add(ValueKey((item, count)));
    }
    return keys;
  }

  Widget _buildItem(Item item) {
    return ItemCard(
      ItemSummary(
        repository: repository,
        description: item.description,
        category: item.category,
        subcategory: item.subcategory,
        paymentMethod: item.paymentMethod,
        amount: item.amount,
        payer: item.payer,
        memo: item.memo,
      ),
      onTap: () => onItemTapped(item),
    );
  }
}

/// The day of the week and month.
class _DayAvatar extends StatelessWidget {
  final DateTime date;
  final bool highlight;

  const _DayAvatar({required this.date, required this.highlight});

  @override
  Widget build(BuildContext context) {
    final color = highlight ? Colors.white : Colors.black87;
    return Padding(
      padding: const EdgeInsets.all(3.0),
      child: CircleAvatar(
        radius: 18.0,
        backgroundColor: highlight ? Colors.blue[800] : Colors.transparent,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              _weekdayFormat.format(date),
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w400,
                color: color,
                height: 1.1,
              ),
            ),
            Text(
              date.day.toString(),
              style: TextStyle(
                fontSize: 16.0,
                fontWeight: FontWeight.w700,
                color: color,
                height: 1.1,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
