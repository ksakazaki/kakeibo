import 'item.dart';
import 'item_filter.dart';
import 'item_repository.dart';

/// The income and expenses of one month by category and member.
///
/// This is the app's counterpart of the pivot table in the spreadsheet.
final class MonthlySummary {
  final ItemRepository _repository;
  final List<Item> _items;

  /// The categories with items in this month, in sheet order.
  ///
  /// Ends with an empty name if there are items without a category.
  final List<String> categories;

  /// All members, in sheet order.
  ///
  /// Ends with an empty name if there are items without a member.
  final List<String> members;

  MonthlySummary._(
    this._repository,
    this._items,
    this.categories,
    this.members,
  );

  /// Summarizes the items of [month] in [repository].
  factory MonthlySummary.of(ItemRepository repository, YearMonth month) {
    final items = repository.itemsOf(month);
    final usedCategories = {for (final item in items) item.category};
    return MonthlySummary._(
      repository,
      items,
      [
        for (final category in [
          ...repository.namesOf(FilterField.category),
          '',
        ])
          if (usedCategories.contains(category)) category,
      ],
      [
        ...repository.namesOf(FilterField.member),
        if (items.any((item) => item.payer.isEmpty)) '',
      ],
    );
  }

  /// The subcategories of [category] with items in this month, in sheet order.
  ///
  /// Ends with an empty name if there are items without a subcategory. Empty if
  /// there are only such items.
  List<String> subcategoriesOf(String category) {
    final used = {
      for (final item in _items)
        if (item.category == category) item.subcategory,
    };
    if (used.every((subcategory) => subcategory.isEmpty)) return const [];

    final listed = _repository.categories[category] ?? const <String>[];
    // A set, so that a subcategory in both lists appears only once.
    return {
      ...listed.where(used.contains),
      ...used.where((subcategory) => subcategory.isNotEmpty),
      if (used.contains('')) '',
    }.toList();
  }

  /// The sum of all amounts, or of those that match the given names.
  int balance({String? category, String? subcategory, String? member}) => _sum(
    (item) =>
        (category == null || item.category == category) &&
        (subcategory == null || item.subcategory == subcategory) &&
        (member == null || item.payer == member),
  );

  /// The sum of all income, or of that of [member].
  int income({String? member}) => _sum(
    (item) => item.amount > 0 && (member == null || item.payer == member),
  );

  /// The sum of all expenses, or of those of [member].
  ///
  /// Zero or negative, like the amounts it consists of.
  int expenses({String? member}) => _sum(
    (item) => item.amount < 0 && (member == null || item.payer == member),
  );

  int _sum(bool Function(Item item) isIncluded) => _items
      .where(isIncluded)
      .fold(0, (sum, item) => sum + item.amount);
}
