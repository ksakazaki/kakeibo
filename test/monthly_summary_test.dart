import 'package:flutter_test/flutter_test.dart';

import 'package:kakeibo/data/item.dart';
import 'package:kakeibo/data/item_repository.dart';
import 'package:kakeibo/data/monthly_summary.dart';

Item _item(String category, String subcategory, int amount) => Item(
  date: DateTime(2026, 12),
  description: '',
  category: category,
  subcategory: subcategory,
  amount: amount,
  paymentMethod: '',
);

void main() {
  final summary = MonthlySummary.of(
    ItemRepository(
      categories: const {
        '食費': ['外食', '菓子', '食料品'],
        '住居': [],
      },
      paymentMethods: const [],
      items: [
        _item('住居', '', -5),
        _item('食費', '', -1),
        _item('食費', '廃止', -2),
        _item('食費', '食料品', -30),
        _item('食費', '外食', -400),
        _item('食費', '食料品', -30),
      ],
    ),
    (year: 2026, month: 12),
  );

  test('lists used subcategories in sheet order, then others, then none', () {
    expect(summary.categories, ['食費', '住居']);
    expect(summary.subcategoriesOf('食費'), ['外食', '食料品', '廃止', '']);
  });

  test('lists no subcategories if there are none', () {
    expect(summary.subcategoriesOf('住居'), isEmpty);
  });

  test('adds up subcategories', () {
    int balanceOf(String subcategory) =>
        summary.balance(category: '食費', subcategory: subcategory);

    expect(balanceOf('食料品'), -60);
    expect(balanceOf(''), -1);
    expect(summary.balance(category: '食費'), -463);
  });
}
