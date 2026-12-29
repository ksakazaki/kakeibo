import 'package:flutter_test/flutter_test.dart';

import 'package:kakeibo/data/item.dart';
import 'package:kakeibo/data/item_filter.dart';
import 'package:kakeibo/data/item_repository.dart';

Item _item(
  int month,
  int day,
  String description, {
  String category = '食費',
  int amount = -100,
}) => Item(
  date: DateTime(2026, month, day),
  description: description,
  category: category,
  subcategory: '',
  amount: amount,
  paymentMethod: '現金',
);

ItemRepository _repository(List<Item> items) => ItemRepository(
  categories: const {},
  paymentMethods: const [],
  items: items,
);

void main() {
  test('sorts months and leaves out those that are hidden', () {
    final repository = _repository([
      _item(12, 1, 'a'),
      _item(10, 1, 'b', category: '住居'),
      _item(11, 1, 'c'),
    ]);

    expect(repository.months().map((m) => m.month), [10, 11, 12]);
    expect(
      repository
          .months(
            filter: const ItemFilter().toggled(FilterField.category, '住居'),
          )
          .map((m) => m.month),
      [11, 12],
    );
  });

  test('hides an item if any of its values is hidden', () {
    final item = Item(
      date: DateTime(2026),
      description: '',
      category: '食費',
      subcategory: '',
      amount: -1,
      paymentMethod: '現金',
      payer: '花子',
    );
    const none = ItemFilter();
    final noCash = none.toggled(FilterField.paymentMethod, '現金');

    expect(none.allows(item), isTrue);
    expect(noCash.allows(item), isFalse);
    expect(
      noCash.toggled(FilterField.paymentMethod, '現金').allows(item),
      isTrue,
    );
    expect(none.toggled(FilterField.member, '花子').allows(item), isFalse);
    expect(none.toggled(FilterField.member, '現金').allows(item), isTrue);

    final renamed = noCash.renamed(FilterField.paymentMethod, '現金', '小銭');
    expect(renamed.isHidden(FilterField.paymentMethod, '小銭'), isTrue);
    expect(renamed.isHidden(FilterField.paymentMethod, '現金'), isFalse);
  });

  test('does not count an edited item twice', () {
    final edited = _item(12, 1, 'a', amount: -300);
    final repository = _repository([edited, _item(12, 2, 'b')]);
    const month = (year: 2026, month: 12);

    expect(repository.categorySum(month, '食費'), -400);
    expect(repository.categorySum(month, '食費', excluding: edited), -100);
  });

  test('suggests each kind of past item once, with its latest amount', () {
    final suggestions = _repository([
      _item(12, 1, 'コーヒー', amount: -400),
      _item(12, 3, 'コーヒー', amount: -450),
      _item(12, 2, 'コーヒー', category: '交際費'),
    ]).suggestions;

    expect(suggestions.map((s) => s.category), ['食費', '交際費']);
    expect(suggestions.first.latestAmount, -450);
    expect(suggestions.first.recurringAmount, isNull);
  });

  test('suggests the latest amount that occurs more than once', () {
    final suggestions = _repository([
      _item(8, 1, '家賃', amount: -70000),
      _item(9, 1, '家賃', amount: -70000),
      _item(10, 1, '家賃', amount: -75000),
      _item(11, 1, '家賃', amount: -75000),
      _item(12, 1, '家賃', amount: -80000),
    ]).suggestions;

    expect(suggestions.single.recurringAmount, -75000);
  });

  test('offers a recurring payment without its amount too', () {
    final suggestions = _repository([
      _item(11, 1, '家賃', amount: -70000),
      _item(12, 1, '家賃', amount: -70000),
      _item(12, 2, '家賃補助', amount: 10000),
    ]).suggestions;

    expect(
      [
        for (final s in matchSuggestions(suggestions, '家賃'))
          (s.description, s.recurringAmount),
      ],
      [('家賃', -70000), ('家賃', null), ('家賃補助', null)],
    );
  });

  test('tells a payment from a refund of the same amount', () {
    final suggestions = _repository([
      _item(11, 1, '会費', amount: -500),
      _item(12, 1, '会費', amount: 500),
    ]).suggestions;

    expect(suggestions.single.recurringAmount, isNull);
  });

  test('lists the same description before similar ones', () {
    final suggestions = _repository([
      _item(12, 1, 'コーヒー'),
      _item(12, 2, '缶コーヒー'),
      _item(12, 3, 'コーヒー豆'),
      _item(12, 4, '電車'),
    ]).suggestions;
    List<String> match(String text) => [
      for (final s in matchSuggestions(suggestions, text)) s.description,
    ];

    expect(match('コーヒー'), ['コーヒー', 'コーヒー豆', '缶コーヒー']);
    expect(match('こーひー'), hasLength(3));
    expect(match(' '), isEmpty);
  });
}
