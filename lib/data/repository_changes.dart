import 'item.dart';
import 'item_repository.dart';
import 'tag_colors.dart';

/// The effects of changes to a spreadsheet, as far as they can be foreseen.
///
/// They let the app show a change before it has reached the sheet. Each returns
/// a new snapshot. If what should be changed isn't there, it stays the same.
extension RepositoryChanges on ItemRepository {
  ItemRepository withItemAdded(Item item) =>
      _copyWith(items: [...items, item]);

  ItemRepository withItemReplaced(Item oldItem, Item newItem) {
    final position = locateItems([oldItem], items)?.single;
    if (position == null) return this;
    final row = items[position].rowIndex;
    return _copyWith(
      items: [...items]..[position] = newItem.copyWith(rowIndex: row),
    );
  }

  ItemRepository withItemRemoved(Item item) {
    final position = locateItems([item], items)?.single;
    if (position == null) return this;
    final removedRow = items[position].rowIndex;
    return _copyWith(
      items: [
        for (final (i, other) in items.indexed)
          if (i != position) _movedUp(other, removedRow),
      ],
    );
  }

  /// The [item] after the row [removedRow] has been removed.
  static Item _movedUp(Item item, int? removedRow) {
    final row = item.rowIndex;
    return row == null || removedRow == null || row < removedRow
        ? item
        : item.copyWith(rowIndex: row - 1);
  }

  /// Puts [reorderedItems], which are of one day, in the given order.
  ///
  /// They share the places that they have now, so items of that day that aren't
  /// among them, because they are hidden, stay where they are.
  ItemRepository withItemsReordered(List<Item> reorderedItems) {
    final positions = locateItems(reorderedItems, items);
    if (positions == null) return this;
    final places = [...positions]..sort();
    final newItems = [...items];
    for (final (i, place) in places.indexed) {
      newItems[place] = items[positions[i]].copyWith(
        rowIndex: items[place].rowIndex,
      );
    }
    return _copyWith(items: newItems);
  }

  ItemRepository withCategoryAdded(String category) => _copyWith(
    categories: {...categories, category: categories[category] ?? const []},
  );

  ItemRepository withCategoryRenamed(String oldName, String newName) =>
      _copyWith(
        categories: {
          for (final MapEntry(key: name, value: subcategories)
              in categories.entries)
            name == oldName ? newName : name: subcategories,
        },
        colors: _colorsRenamed(categoryKey(oldName), categoryKey(newName)),
        items: [
          for (final item in items)
            item.category == oldName ? item.copyWith(category: newName) : item,
        ],
      );

  ItemRepository withCategoryRemoved(String category) => _copyWith(
    categories: {...categories}..remove(category),
    colors: {...colors}..remove(categoryKey(category)),
  );

  ItemRepository withCategoriesReordered(List<String> names) => _copyWith(
    categories: {
      for (final name in _reordered(categories.keys, names))
        name: categories[name]!,
    },
  );

  ItemRepository withSubcategoryAdded(String category, String subcategory) =>
      _withSubcategories(
        category,
        (names) => {...names, subcategory}.toList(),
      );

  ItemRepository withSubcategoryRenamed(
    String category,
    String oldName,
    String newName,
  ) =>
      _withSubcategories(
        category,
        (names) => _renamed(names, oldName, newName),
      )._copyWith(
        items: [
          for (final item in items)
            item.category == category && item.subcategory == oldName
                ? item.copyWith(subcategory: newName)
                : item,
        ],
      );

  ItemRepository withSubcategoryRemoved(String category, String subcategory) =>
      _withSubcategories(category, (names) => [...names]..remove(subcategory));

  ItemRepository withSubcategoriesReordered(
    String category,
    List<String> names,
  ) => _withSubcategories(category, (current) => _reordered(current, names));

  ItemRepository withPaymentMethodAdded(String name) =>
      _copyWith(paymentMethods: {...paymentMethods, name}.toList());

  ItemRepository withPaymentMethodRenamed(String oldName, String newName) =>
      _copyWith(
        paymentMethods: _renamed(paymentMethods, oldName, newName),
        colors: _colorsRenamed(
          paymentMethodKey(oldName),
          paymentMethodKey(newName),
        ),
        items: [
          for (final item in items)
            item.paymentMethod == oldName
                ? item.copyWith(paymentMethod: newName)
                : item,
        ],
      );

  ItemRepository withPaymentMethodRemoved(String name) => _copyWith(
    paymentMethods: [...paymentMethods]..remove(name),
    colors: {...colors}..remove(paymentMethodKey(name)),
  );

  ItemRepository withPaymentMethodsReordered(List<String> names) =>
      _copyWith(paymentMethods: _reordered(paymentMethods, names));

  ItemRepository withMemberAdded(String name) =>
      _copyWith(members: {...members, name}.toList());

  ItemRepository withMemberRenamed(String oldName, String newName) => _copyWith(
    members: _renamed(members, oldName, newName),
    colors: _colorsRenamed(memberKey(oldName), memberKey(newName)),
    items: [
      for (final item in items)
        item.payer == oldName ? item.copyWith(payer: newName) : item,
    ],
  );

  ItemRepository withMemberRemoved(String name) => _copyWith(
    members: [...members]..remove(name),
    colors: {...colors}..remove(memberKey(name)),
  );

  ItemRepository withMembersReordered(List<String> names) =>
      _copyWith(members: _reordered(members, names));

  /// Gives [key] the color [rgb], or the default color if it is null.
  ItemRepository withColor(TagKey key, int? rgb) => _copyWith(
    colors: rgb == null ? ({...colors}..remove(key)) : {...colors, key: rgb},
  );

  ItemRepository _withSubcategories(
    String category,
    List<String> Function(List<String> names) change,
  ) {
    final subcategories = categories[category];
    if (subcategories == null) return this;
    return _copyWith(
      categories: {...categories, category: change(subcategories)},
    );
  }

  Map<TagKey, int> _colorsRenamed(TagKey oldKey, TagKey newKey) => {
    for (final MapEntry(:key, :value) in colors.entries)
      key == oldKey ? newKey : key: value,
  };

  static List<String> _renamed(
    List<String> names,
    String oldName,
    String newName,
  ) => {for (final name in names) name == oldName ? newName : name}.toList();

  /// The [current] names in the order of [names], followed by any others.
  static List<String> _reordered(
    Iterable<String> current,
    List<String> names,
  ) => {...names.where(current.contains), ...current}.toList();

  ItemRepository _copyWith({
    Map<String, List<String>>? categories,
    List<String>? paymentMethods,
    List<String>? members,
    Map<TagKey, int>? colors,
    List<Item>? items,
  }) => ItemRepository(
    categories: categories ?? this.categories,
    paymentMethods: paymentMethods ?? this.paymentMethods,
    members: members ?? this.members,
    colors: colors ?? this.colors,
    supportsNamesAndColors: supportsNamesAndColors,
    items: items ?? this.items,
  );
}
