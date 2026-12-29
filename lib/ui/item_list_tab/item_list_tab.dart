import 'package:flutter/material.dart';

import '../../data/item.dart';
import '../../data/item_filter.dart';
import '../../data/item_repository.dart';
import 'item_group.dart';

/// The items of one month.
///
/// The latest day is at the bottom, where the list starts.
class ItemListTab extends StatelessWidget {
  final ItemRepository repository;
  final YearMonth month;
  final ItemFilter filter;
  final ValueChanged<Item> onItemTapped;

  /// Called with the shown items of a day in their new order.
  final ValueChanged<List<Item>> onItemsReordered;

  const ItemListTab({
    super.key,
    required this.repository,
    required this.month,
    required this.filter,
    required this.onItemTapped,
    required this.onItemsReordered,
  });

  @override
  Widget build(BuildContext context) {
    final itemsByDay = repository.itemsByDay(month, filter: filter);
    final days = itemsByDay.entries.toList().reversed.toList();
    return ListView.builder(
      reverse: true,
      // Keeps the last item clear of the add button.
      padding: const EdgeInsets.only(bottom: 72.0),
      itemCount: days.length,
      itemBuilder: (context, index) => ItemGroup(
        repository: repository,
        date: days[index].key,
        items: days[index].value,
        onItemTapped: onItemTapped,
        onItemsReordered: onItemsReordered,
      ),
    );
  }
}
