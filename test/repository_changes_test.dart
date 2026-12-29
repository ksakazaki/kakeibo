import 'package:flutter_test/flutter_test.dart';

import 'package:kakeibo/data/item.dart';
import 'package:kakeibo/data/item_repository.dart';
import 'package:kakeibo/data/repository_changes.dart';
import 'package:kakeibo/data/tag_colors.dart';

Item _item(String description, {int day = 1, int? rowIndex}) => Item(
  date: DateTime(2026, 12, day),
  description: description,
  category: '食費',
  subcategory: '外食',
  amount: -100,
  paymentMethod: '現金',
  payer: '花子',
  memo: 'メモ',
  rowIndex: rowIndex,
);

void main() {
  final a = _item('a', rowIndex: 1);
  final b = _item('b', rowIndex: 2);
  final c = _item('c', rowIndex: 3);
  final repository = ItemRepository(
    categories: const {
      '食費': ['食料品', '外食'],
      '住居': [],
    },
    paymentMethods: const ['現金', 'カード'],
    members: const ['花子', '太郎'],
    colors: {categoryKey('食費'): 1, memberKey('花子'): 2},
    items: [a, b, c],
  );

  List<(String, int?)> rowsOf(ItemRepository repository) => [
    for (final item in repository.items) (item.description, item.rowIndex),
  ];

  test('adds, replaces and removes items', () {
    expect(rowsOf(repository.withItemAdded(_item('d'))).last, ('d', null));
    expect(
      rowsOf(repository.withItemReplaced(b, _item('B', day: 2))),
      [('a', 1), ('c', 3), ('B', 2)],
    );
    // The row below moves up.
    expect(rowsOf(repository.withItemRemoved(b)), [('a', 1), ('c', 2)]);
    expect(rowsOf(repository.withItemRemoved(_item('x'))), hasLength(3));
  });

  test('reorders items around those that are hidden', () {
    expect(
      rowsOf(repository.withItemsReordered([c, a])),
      [('c', 1), ('b', 2), ('a', 3)],
    );
  });

  test('renames a category in items and colors', () {
    final renamed = repository.withCategoryRenamed('食費', '食事');

    expect(renamed.categories.keys, ['食事', '住居']);
    expect(renamed.items.first.category, '食事');
    expect(renamed.items.first.memo, 'メモ');
    expect(renamed.colors[categoryKey('食事')], 1);
    expect(renamed.colors[categoryKey('食費')], isNull);
  });

  test('renames and reorders subcategories', () {
    final renamed = repository.withSubcategoryRenamed('食費', '外食', '昼食');
    expect(renamed.categories['食費'], ['食料品', '昼食']);
    expect(renamed.items.first.subcategory, '昼食');

    final reordered = repository.withSubcategoriesReordered('食費', ['外食']);
    expect(reordered.categories['食費'], ['外食', '食料品']);
  });

  test('removes a member and their color, but not from items', () {
    final changed = repository.withMemberRemoved('花子');

    expect(changed.members, ['太郎']);
    expect(changed.colors.keys, [categoryKey('食費')]);
    expect(changed.items.first.payer, '花子');
  });
}
