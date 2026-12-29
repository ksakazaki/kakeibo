import 'item.dart';
import 'item_filter.dart';
import 'tag_colors.dart';

/// A month of a certain year.
typedef YearMonth = ({int year, int month});

/// A distinct kind of past item, with the amount from the last time.
typedef Suggestion = ({
  String description,
  String category,
  String subcategory,
  String paymentMethod,
  int latestAmount,

  /// The latest amount that was entered more than once, if there is one.
  int? recurringAmount,

  /// The description in the form that [matchSuggestions] compares.
  String searchKey,
});

/// The month that [date] is in.
YearMonth yearMonthOf(DateTime date) => (year: date.year, month: date.month);

/// An immutable snapshot of one spreadsheet.
final class ItemRepository {
  /// Category names mapped to their subcategories, in sheet order.
  final Map<String, List<String>> categories;

  /// The names of the payment methods, in sheet order.
  final List<String> paymentMethods;

  /// The names of the people who share this spreadsheet, in sheet order.
  final List<String> members;

  /// The customized colors as 0xRRGGBB.
  final Map<TagKey, int> colors;

  /// Whether the spreadsheet has everything needed for names and colors.
  ///
  /// Spreadsheets from before these features don't.
  final bool supportsNamesAndColors;

  /// All items, oldest first. Items of one day keep their sheet order.
  final List<Item> items;

  ItemRepository({
    required this.categories,
    required this.paymentMethods,
    this.members = const [],
    this.colors = const {},
    this.supportsNamesAndColors = true,
    required List<Item> items,
  }) : items = _sortedByDate(items);

  // This snapshot never changes, but widgets ask for the following on every
  // rebuild. So the work of going through all items is done only once.

  /// The items by month, oldest month first.
  late final Map<YearMonth, List<Item>> _itemsByMonth = _groupByMonth();

  late final Map<FilterField, List<String>> _namesByField = {
    for (final field in FilterField.values) field: _findNames(field),
  };

  Map<YearMonth, List<Item>> _groupByMonth() {
    final result = <YearMonth, List<Item>>{};
    for (final item in items) {
      result.putIfAbsent(yearMonthOf(item.date), () => []).add(item);
    }
    return result;
  }

  static List<Item> _sortedByDate(List<Item> items) {
    // List.sort isn't stable, so break ties with the original position.
    final indexed = items.indexed.toList()
      ..sort((a, b) {
        final byDate = a.$2.date.compareTo(b.$2.date);
        return byDate != 0 ? byDate : a.$1.compareTo(b.$1);
      });
    return List.unmodifiable([for (final (_, item) in indexed) item]);
  }

  /// The names that items can have in [field].
  ///
  /// These are the names listed in the sheet, followed by those that only
  /// appear in items.
  List<String> namesOf(FilterField field) => _namesByField[field]!;

  List<String> _findNames(FilterField field) => {
    ...switch (field) {
      FilterField.category => categories.keys,
      FilterField.paymentMethod => paymentMethods,
      FilterField.member => members,
    },
    for (final item in items) field.valueOf(item),
  }.where((name) => name.isNotEmpty).toList();

  /// The months with items that [filter] allows, oldest first.
  List<YearMonth> months({ItemFilter filter = const ItemFilter()}) => [
    for (final MapEntry(key: month, value: items) in _itemsByMonth.entries)
      if (items.any(filter.allows)) month,
  ];

  /// The items of [yearMonth], oldest first.
  List<Item> itemsOf(YearMonth yearMonth) =>
      _itemsByMonth[yearMonth] ?? const [];

  /// The items of [yearMonth] that [filter] allows, by day, oldest first.
  Map<DateTime, List<Item>> itemsByDay(
    YearMonth yearMonth, {
    ItemFilter filter = const ItemFilter(),
  }) {
    final result = <DateTime, List<Item>>{};
    for (final item in itemsOf(yearMonth).where(filter.allows)) {
      result.putIfAbsent(item.date, () => []).add(item);
    }
    return result;
  }

  /// The sum of [category] in [yearMonth], leaving out [excluding].
  int categorySum(YearMonth yearMonth, String category, {Item? excluding}) {
    int amountOf(Item item) =>
        item.category == category && yearMonthOf(item.date) == yearMonth
        ? item.amount
        : 0;

    final sum = itemsOf(
      yearMonth,
    ).fold(0, (sum, item) => sum + amountOf(item));
    return excluding == null ? sum : sum - amountOf(excluding);
  }

  /// The distinct past items, most recent first.
  late final List<Suggestion> suggestions = _findSuggestions();

  List<Suggestion> _findSuggestions() {
    final itemsByKind = <(String, String, String, String), List<Item>>{};
    for (final item in items.reversed) {
      if (item.description.isEmpty) continue;
      final kind = (
        item.description,
        item.category,
        item.subcategory,
        item.paymentMethod,
      );
      itemsByKind.putIfAbsent(kind, () => []).add(item);
    }
    return [
      for (final MapEntry(
            key: (description, category, subcategory, paymentMethod),
            value: items,
          )
          in itemsByKind.entries)
        (
          description: description,
          category: category,
          subcategory: subcategory,
          paymentMethod: paymentMethod,
          latestAmount: items.first.amount,
          recurringAmount: _findRecurringAmount(items),
          searchKey: _normalize(description),
        ),
    ];
  }

  /// The first amount in [items] that occurs more than once, or null.
  static int? _findRecurringAmount(List<Item> items) {
    final counts = <int, int>{};
    for (final Item(:amount) in items) {
      counts[amount] = (counts[amount] ?? 0) + 1;
    }
    for (final Item(:amount) in items) {
      if (counts[amount]! > 1) return amount;
    }
    return null;
  }
}

/// The [suggestions] whose description contains [text], at most [limit].
///
/// One with a recurring amount is followed by the same one without it, which
/// doesn't count towards the limit.
///
/// Exact matches come first, then prefix matches, then the rest. Within each
/// group the order is kept.
///
/// Ignores case, full-width/half-width ASCII and hiragana/katakana.
List<Suggestion> matchSuggestions(
  List<Suggestion> suggestions,
  String text, {
  int limit = 20,
}) {
  final query = _normalize(text);
  if (query.isEmpty) return const [];

  final exact = <Suggestion>[];
  final prefix = <Suggestion>[];
  final partial = <Suggestion>[];
  for (final suggestion in suggestions) {
    final searchKey = suggestion.searchKey;
    if (searchKey == query) {
      exact.add(suggestion);
    } else if (searchKey.startsWith(query)) {
      prefix.add(suggestion);
    } else if (searchKey.contains(query)) {
      partial.add(suggestion);
    }
  }
  return [
    for (final suggestion in [...exact, ...prefix, ...partial].take(limit)) ...[
      suggestion,
      if (suggestion.recurringAmount != null)
        _withoutRecurringAmount(suggestion),
    ],
  ];
}

Suggestion _withoutRecurringAmount(Suggestion suggestion) => (
  description: suggestion.description,
  category: suggestion.category,
  subcategory: suggestion.subcategory,
  paymentMethod: suggestion.paymentMethod,
  latestAmount: suggestion.latestAmount,
  recurringAmount: null,
  searchKey: suggestion.searchKey,
);

/// The [text] without the differences that a search should ignore.
String _normalize(String text) => String.fromCharCodes([
  for (final rune in text.trim().runes)
    if (rune >= 0xFF01 && rune <= 0xFF5E)
      rune - 0xFEE0 // Full-width ASCII to half-width.
    else if (rune == 0x3000)
      0x20 // Ideographic space.
    else if (rune >= 0x30A1 && rune <= 0x30F6)
      rune - 0x60 // Katakana to hiragana.
    else
      rune,
]).toLowerCase();
