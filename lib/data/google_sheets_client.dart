import 'package:flutter/foundation.dart' show listEquals;
import 'package:googleapis/sheets/v4.dart' as sheets;
import 'package:http/http.dart' as http;

import 'api_errors.dart';
import 'google_drive_client.dart';
import 'item.dart';
import 'item_repository.dart';
import 'kakeibo_exception.dart';
import 'new_spreadsheet.dart';
import 'sheet_cells.dart';
import 'sheet_schema.dart';
import 'sheet_table.dart';
import 'summary_sheet.dart';
import 'tag_colors.dart';

/// The content of a spreadsheet, and how well it could be processed.
typedef SpreadsheetData = ({
  ItemRepository repository,

  /// How many item rows have no usable date or amount.
  int unreadableRowCount,

  /// Whether the rows are in order and the dropdowns offer the current names.
  ///
  /// False if the app couldn't change the sheet accordingly.
  bool isTidy,
});

typedef _TableInfos = ({
  SheetTableInfo items,
  SheetTableInfo categories,
  SheetTableInfo paymentMethods,
  SheetTableInfo? members,
  SheetTableInfo? colors,
});

typedef _Tables = ({
  SheetTable items,
  SheetTable categories,
  SheetTable paymentMethods,

  // Null in spreadsheets from before names and colors were added.
  SheetTable? members,
  SheetTable? colors,
});

/// Without the name and memo columns, which older spreadsheets don't have.
const _itemColumns = [
  dateColumn,
  descriptionColumn,
  categoryColumn,
  subcategoryColumn,
  amountColumn,
  paymentMethodColumn,
];
const _categoryColumns = [categoryColumn, subcategoryColumn];
const _colorColumns = [kindColumn, categoryColumn, nameColumn, colorColumn];

/// Reads and writes kakeibo spreadsheets.
///
/// The sheet is the only place where data is kept, and it can be edited by
/// others at any time. So each write first reads the current state of the
/// sheet, and is then sent as one batch that applies as a whole or not at all.
final class GoogleSheetsClient {
  final sheets.SheetsApi _sheetsApi;

  /// Where the tables of each spreadsheet were the last time.
  final _lastRanges = <String, List<String>>{};

  /// Creates a client that sends its requests through [client].
  GoogleSheetsClient(http.Client client)
    : _sheetsApi = sheets.SheetsApi(client);

  /// Whether a spreadsheet has the table with the items.
  Future<bool> hasItemTable(String spreadsheetId) =>
      translateReadErrors(() async {
        final spreadsheet = await _sheetsApi.spreadsheets.get(
          spreadsheetId,
          $fields: 'sheets(tables(name))',
        );
        return [
          for (final sheet in spreadsheet.sheets ?? <sheets.Sheet>[])
            ...?sheet.tables,
        ].any((table) => table.name == itemTable);
      });

  /// Reads a spreadsheet, and tidies it up if necessary.
  ///
  /// Rows can be out of order after any change, whether by the app or in the
  /// sheet itself.
  Future<SpreadsheetData> load(String spreadsheetId) async {
    var tables = await _readTablesQuickly(spreadsheetId);
    var isSorted = true;
    if (_sortRequests(tables).isNotEmpty) {
      // Changes have to be based on a reliable read.
      tables = await _readTables(spreadsheetId);
      isSorted = await _tryWrite(spreadsheetId, _sortRequests(tables));
      // The items have to know their new rows.
      if (isSorted) tables = await _readTables(spreadsheetId);
    }
    // Also picks up names that were entered in the sheet itself.
    final hasCurrentDropdowns = await _updateDropdowns(spreadsheetId, tables);

    final (:items, :unreadableRowCount) = _readItems(tables.items);

    return (
      repository: ItemRepository(
        categories: _readCategories(tables.categories),
        paymentMethods: _readNames(tables.paymentMethods, paymentMethodColumn),
        members: switch (tables.members) {
          final table? => _readNames(table, nameColumn),
          null => const [],
        },
        colors: switch (tables.colors) {
          final table? => _readColors(table),
          null => const {},
        },
        supportsNamesAndColors:
            tables.members != null &&
            tables.colors != null &&
            tables.items.hasColumn(nameColumn),
        items: items,
      ),
      unreadableRowCount: unreadableRowCount,
      isTidy: isSorted && hasCurrentDropdowns,
    );
  }

  /// Creates a spreadsheet without any data.
  ///
  /// In the result, `hasSummary` is false if everything is there except for the
  /// summary sheet, which the app itself doesn't need.
  Future<({SpreadsheetFileInfo file, bool hasSummary})> createSpreadsheet(
    String title,
  ) async {
    final spreadsheet = await translateWriteErrors(
      () => _sheetsApi.spreadsheets.create(
        newSpreadsheet(title),
        $fields: 'spreadsheetId',
      ),
    );
    final spreadsheetId = spreadsheet.spreadsheetId!;
    try {
      await _write(spreadsheetId, newSpreadsheetTableRequests());
    } on KakeiboException catch (e) {
      throw KakeiboException(
        '「$title」を作成しましたが、表の準備に失敗しました。Googleドライブから削除して、もう一度お試しください。\n$e',
      );
    }
    final hasSummary = await _tryWrite(spreadsheetId, summarySheetRequests());
    if (hasSummary) await _tryWrite(spreadsheetId, summaryFormatRequests());
    return (
      file: (spreadsheetId: spreadsheetId, fileName: title),
      hasSummary: hasSummary,
    );
  }

  /// Adds [item] below the other items.
  Future<void> addItem(String spreadsheetId, Item item) async {
    final tables = await _readTablesFor(spreadsheetId, item);
    _checkPayer(tables.items, item);
    await _updateDropdowns(spreadsheetId, tables, _dropdownValues(item));
    await _write(spreadsheetId, [
      _amountFormatRequest(tables.items),
      ...tables.items.addRowRequests({
        dateColumn: DateValue(item.date),
        descriptionColumn: TextValue(item.description),
        categoryColumn: TextValue(item.category),
        subcategoryColumn: TextValue(item.subcategory),
        amountColumn: NumberValue(item.amount),
        paymentMethodColumn: TextValue(item.paymentMethod),
        if (tables.items.hasColumn(nameColumn))
          nameColumn: TextValue(item.payer),
        if (tables.items.hasColumn(memoColumn))
          memoColumn: TextValue(item.memo),
      }),
    ]);
  }

  /// Replaces [oldItem] with [newItem].
  ///
  /// Writes only the cells that differ, so other columns and unchanged cells
  /// keep their formulas.
  Future<void> editItem(
    String spreadsheetId,
    Item oldItem,
    Item newItem,
  ) async {
    if (oldItem == newItem) return;
    final tables = await _readTablesFor(spreadsheetId, newItem);
    final index = _findItem(tables.items, oldItem);
    _checkPayer(tables.items, newItem);
    await _updateDropdowns(spreadsheetId, tables, _dropdownValues(newItem));
    final changedCells = {
      if (newItem.date != oldItem.date) dateColumn: DateValue(newItem.date),
      if (newItem.description != oldItem.description)
        descriptionColumn: TextValue(newItem.description),
      if (newItem.category != oldItem.category)
        categoryColumn: TextValue(newItem.category),
      if (newItem.subcategory != oldItem.subcategory)
        subcategoryColumn: TextValue(newItem.subcategory),
      if (newItem.amount != oldItem.amount)
        amountColumn: NumberValue(newItem.amount),
      if (newItem.paymentMethod != oldItem.paymentMethod)
        paymentMethodColumn: TextValue(newItem.paymentMethod),
      if (newItem.payer != oldItem.payer) nameColumn: TextValue(newItem.payer),
      if (newItem.memo != oldItem.memo) memoColumn: TextValue(newItem.memo),
    };
    await _write(spreadsheetId, [
      _amountFormatRequest(tables.items),
      ...tables.items.setCellsRequests(index, changedCells),
    ]);
  }

  /// The request that formats all amounts like those in the app.
  ///
  /// Goes along with every change of an item, because the rows may come from an
  /// older version or have been entered in the sheet.
  static sheets.Request _amountFormatRequest(SheetTable items) =>
      items.formatColumnRequest(amountColumn, amountCellFormat);

  /// Removes the row of [item].
  Future<void> deleteItem(String spreadsheetId, Item item) async {
    final tables = await _readTables(spreadsheetId);
    final index = _findItem(tables.items, item);
    await _write(spreadsheetId, tables.items.deleteRowsRequests([index]));
  }

  /// Puts [items], which are of one day, in the given order.
  ///
  /// They share the rows that they have now, so all others stay in place.
  Future<void> reorderItems(String spreadsheetId, List<Item> items) async {
    final table = (await _readTables(spreadsheetId)).items;
    final rowIndexes = locateItems(items, [
      for (var i = 0; i < table.rows.length; i++) _readItem(table, i),
    ]);
    if (rowIndexes == null) throw const ItemConflictException();
    await _write(
      spreadsheetId,
      table.reorderRowsRequests(_orderWith(table, rowIndexes)),
    );
  }

  /// Adds [category] without any subcategories.
  Future<void> addCategory(String spreadsheetId, String category) async {
    final table = (await _readTables(spreadsheetId)).categories;
    if (_categoryRowIndexes(table, category).isNotEmpty) {
      _throwDuplicate(category);
    }
    await _write(
      spreadsheetId,
      table.addRowRequests({
        categoryColumn: TextValue(category),
        subcategoryColumn: const TextValue(''),
      }),
    );
  }

  /// Adds [subcategory] to [category].
  Future<void> addSubcategory(
    String spreadsheetId,
    String category,
    String subcategory,
  ) async {
    final table = (await _readTables(spreadsheetId)).categories;
    final rowIndexes = _requireCategoryRowIndexes(table, category);
    if (_subcategoryRowIndexes(table, category, subcategory).isNotEmpty) {
      _throwDuplicate(subcategory);
    }
    // A category without subcategories has a row with a blank one.
    final blankRowIndex = rowIndexes
        .where((i) => table.text(i, subcategoryColumn).isEmpty)
        .firstOrNull;
    await _write(
      spreadsheetId,
      blankRowIndex != null
          ? table.setCellsRequests(blankRowIndex, {
              subcategoryColumn: TextValue(subcategory),
            })
          : table.addRowRequests({
              categoryColumn: TextValue(category),
              subcategoryColumn: TextValue(subcategory),
            }),
    );
  }

  /// Renames [oldName] in the category table, in all items and in the colors.
  Future<void> renameCategory(
    String spreadsheetId,
    String oldName,
    String newName,
  ) async {
    final tables = await _readTables(spreadsheetId);
    final rowIndexes = _requireCategoryRowIndexes(tables.categories, oldName);
    if (_categoryRowIndexes(tables.categories, newName).isNotEmpty) {
      _throwDuplicate(newName);
    }
    await _updateDropdowns(spreadsheetId, tables, {categoryColumn: newName});
    await _write(spreadsheetId, [
      ...tables.categories.fillColumnRequests(
        rowIndexes,
        categoryColumn,
        newName,
      ),
      ...tables.items.fillColumnRequests(
        _categoryRowIndexes(tables.items, oldName),
        categoryColumn,
        newName,
      ),
      if (tables.colors case final colors?)
        ...colors.fillColumnRequests(
          _categoryRowIndexes(colors, oldName),
          categoryColumn,
          newName,
        ),
    ]);
  }

  /// Renames [oldName] of [category] in the category table and in all items.
  Future<void> renameSubcategory(
    String spreadsheetId,
    String category,
    String oldName,
    String newName,
  ) async {
    final tables = await _readTables(spreadsheetId);
    final rowIndexes = _requireSubcategoryRowIndexes(
      tables.categories,
      category,
      oldName,
    );
    final duplicates = _subcategoryRowIndexes(
      tables.categories,
      category,
      newName,
    );
    if (duplicates.isNotEmpty) {
      _throwDuplicate(newName);
    }
    await _updateDropdowns(spreadsheetId, tables, {subcategoryColumn: newName});
    await _write(spreadsheetId, [
      ...tables.categories.fillColumnRequests(
        rowIndexes,
        subcategoryColumn,
        newName,
      ),
      ...tables.items.fillColumnRequests(
        _subcategoryRowIndexes(tables.items, category, oldName),
        subcategoryColumn,
        newName,
      ),
    ]);
  }

  /// Removes [category] and its color. Items keep its name.
  Future<void> deleteCategory(String spreadsheetId, String category) async {
    final tables = await _readTables(spreadsheetId);
    final rowIndexes = _requireCategoryRowIndexes(tables.categories, category);
    await _write(spreadsheetId, [
      ...tables.categories.deleteRowsRequests(rowIndexes),
      if (tables.colors case final colors?)
        ...colors.deleteRowsRequests(_categoryRowIndexes(colors, category)),
    ]);
  }

  /// Removes [subcategory] from the category table. Items keep its name.
  Future<void> deleteSubcategory(
    String spreadsheetId,
    String category,
    String subcategory,
  ) async {
    final tables = await _readTables(spreadsheetId);
    final table = tables.categories;
    final rowIndexes = _requireSubcategoryRowIndexes(
      table,
      category,
      subcategory,
    );
    final isLast =
        rowIndexes.length == _categoryRowIndexes(table, category).length;
    await _write(spreadsheetId, [
      // Deleting all of its rows would delete the category as well.
      if (isLast)
        ...table.fillColumnRequests(rowIndexes, subcategoryColumn, '')
      else
        ...table.deleteRowsRequests(rowIndexes),
    ]);
  }

  /// Puts the categories in the order of [names].
  ///
  /// Their subcategories move along and keep their order.
  Future<void> reorderCategories(
    String spreadsheetId,
    List<String> names,
  ) async {
    final table = (await _readTables(spreadsheetId)).categories;
    await _write(spreadsheetId, _reorderRequests(table, categoryColumn, names));
  }

  /// Puts the subcategories of [category] in the order of [names].
  Future<void> reorderSubcategories(
    String spreadsheetId,
    String category,
    List<String> names,
  ) async {
    final table = (await _readTables(spreadsheetId)).categories;
    final rowIndexes = _requireCategoryRowIndexes(table, category);
    final sortedIndexes = _sortedByName(
      table,
      subcategoryColumn,
      names,
      rowIndexes,
    );
    await _write(
      spreadsheetId,
      table.reorderRowsRequests(_orderWith(table, sortedIndexes)),
    );
  }

  /// Puts the payment methods in the order of [names].
  Future<void> reorderPaymentMethods(
    String spreadsheetId,
    List<String> names,
  ) async {
    final table = (await _readTables(spreadsheetId)).paymentMethods;
    await _write(
      spreadsheetId,
      _reorderRequests(table, paymentMethodColumn, names),
    );
  }

  /// Puts the members in the order of [names].
  Future<void> reorderMembers(String spreadsheetId, List<String> names) async {
    final table = _requireTable((await _readTables(spreadsheetId)).members);
    await _write(spreadsheetId, _reorderRequests(table, nameColumn, names));
  }

  /// Adds a payment method called [name].
  Future<void> addPaymentMethod(String spreadsheetId, String name) async {
    final table = (await _readTables(spreadsheetId)).paymentMethods;
    await _write(
      spreadsheetId,
      _addNameRequests(table, paymentMethodColumn, name),
    );
  }

  /// Renames [oldName] in the payment methods, in all items and in the colors.
  Future<void> renamePaymentMethod(
    String spreadsheetId,
    String oldName,
    String newName,
  ) async {
    final tables = await _readTables(spreadsheetId);
    final renameRequests = _renameNameRequests(
      tables.paymentMethods,
      paymentMethodColumn,
      oldName,
      newName,
    );
    await _updateDropdowns(spreadsheetId, tables, {
      paymentMethodColumn: newName,
    });
    await _write(spreadsheetId, [
      ...renameRequests,
      ...tables.items.fillColumnRequests(
        _rowIndexesWith(tables.items, paymentMethodColumn, oldName),
        paymentMethodColumn,
        newName,
      ),
      if (tables.colors case final colors?)
        ...colors.fillColumnRequests(
          _colorRowIndexes(colors, paymentMethodKey(oldName)),
          nameColumn,
          newName,
        ),
    ]);
  }

  /// Removes a payment method and its color. Items keep its name.
  Future<void> deletePaymentMethod(String spreadsheetId, String name) async {
    final tables = await _readTables(spreadsheetId);
    await _write(spreadsheetId, [
      ..._deleteNameRequests(tables.paymentMethods, paymentMethodColumn, name),
      if (tables.colors case final colors?)
        ...colors.deleteRowsRequests(
          _colorRowIndexes(colors, paymentMethodKey(name)),
        ),
    ]);
  }

  /// Adds a member called [name].
  Future<void> addMember(String spreadsheetId, String name) async {
    final table = _requireTable((await _readTables(spreadsheetId)).members);
    await _write(spreadsheetId, _addNameRequests(table, nameColumn, name));
  }

  /// Renames [oldName] in the members, in all items and in the colors.
  Future<void> renameMember(
    String spreadsheetId,
    String oldName,
    String newName,
  ) async {
    final tables = await _readTables(spreadsheetId);
    final renameRequests = _renameNameRequests(
      _requireTable(tables.members),
      nameColumn,
      oldName,
      newName,
    );
    await _updateDropdowns(spreadsheetId, tables, {nameColumn: newName});
    await _write(spreadsheetId, [
      ...renameRequests,
      if (tables.items.hasColumn(nameColumn))
        ...tables.items.fillColumnRequests(
          _rowIndexesWith(tables.items, nameColumn, oldName),
          nameColumn,
          newName,
        ),
      if (tables.colors case final colors?)
        ...colors.fillColumnRequests(
          _colorRowIndexes(colors, memberKey(oldName)),
          nameColumn,
          newName,
        ),
    ]);
  }

  /// Removes a member and their color. Items keep the name.
  Future<void> deleteMember(String spreadsheetId, String name) async {
    final tables = await _readTables(spreadsheetId);
    await _write(spreadsheetId, [
      ..._deleteNameRequests(_requireTable(tables.members), nameColumn, name),
      if (tables.colors case final colors?)
        ...colors.deleteRowsRequests(_colorRowIndexes(colors, memberKey(name))),
    ]);
  }

  /// Gives the tags of [key] the color [rgb], as 0xRRGGBB.
  Future<void> setColor(String spreadsheetId, TagKey key, int rgb) async {
    final table = _requireTable((await _readTables(spreadsheetId)).colors);
    final rowIndexes = _colorRowIndexes(table, key);
    final color = formatHexColor(rgb);
    await _write(
      spreadsheetId,
      rowIndexes.isNotEmpty
          ? table.fillColumnRequests(rowIndexes, colorColumn, color)
          : table.addRowRequests({
              kindColumn: TextValue(key.kind.label),
              categoryColumn: TextValue(key.category),
              nameColumn: TextValue(key.name),
              colorColumn: TextValue(color),
            }),
    );
  }

  /// Gives the tags of [key] the default color again.
  Future<void> resetColor(String spreadsheetId, TagKey key) async {
    final table = _requireTable((await _readTables(spreadsheetId)).colors);
    await _write(
      spreadsheetId,
      table.deleteRowsRequests(_colorRowIndexes(table, key)),
    );
  }

  /// Adds what [ItemRepository.supportsNamesAndColors] asks for.
  ///
  /// As far as they are missing, these are a name column in the item table, and
  /// two sheets with a table each.
  Future<void> addNamesAndColors(String spreadsheetId) async {
    final spreadsheet = await _readLayout(spreadsheetId);
    final items = SheetTableInfo.find(spreadsheet, itemTable, _itemColumns);
    final members = SheetTableInfo.tryFind(spreadsheet, memberTable, const [
      nameColumn,
    ]);
    final colors = SheetTableInfo.tryFind(
      spreadsheet,
      colorTable,
      _colorColumns,
    );

    final properties = [
      for (final sheet in spreadsheet.sheets ?? <sheets.Sheet>[])
        ?sheet.properties,
    ];
    await _write(spreadsheetId, [
      if (!items.columns.containsKey(nameColumn))
        ..._addItemColumnRequests(spreadsheet, items, nameColumn),
      if (members == null)
        ..._addSheetRequests(
          properties,
          memberSheetTitle,
          memberTableRequests,
        ),
      if (colors == null)
        ..._addSheetRequests(properties, colorSheetTitle, colorTableRequests),
    ]);
  }

  /// Reads the tables, after adding a memo column if [item] needs it.
  Future<_Tables> _readTablesFor(String spreadsheetId, Item item) async {
    final tables = await _readTables(spreadsheetId);
    if (item.memo.isEmpty || tables.items.hasColumn(memoColumn)) return tables;

    final spreadsheet = await _readLayout(spreadsheetId);
    final items = SheetTableInfo.find(spreadsheet, itemTable, _itemColumns);
    if (!items.columns.containsKey(memoColumn)) {
      await _write(
        spreadsheetId,
        _addItemColumnRequests(spreadsheet, items, memoColumn),
      );
    }
    return _readTables(spreadsheetId);
  }

  /// Reads where the tables are and how large the sheets are.
  Future<sheets.Spreadsheet> _readLayout(String spreadsheetId) =>
      translateReadErrors(
        () => _sheetsApi.spreadsheets.get(
          spreadsheetId,
          $fields: 'sheets(properties(sheetId,title,gridProperties),tables)',
        ),
      );

  /// The requests that add a column called [name] to the table [items].
  static List<sheets.Request> _addItemColumnRequests(
    sheets.Spreadsheet spreadsheet,
    SheetTableInfo items,
    String name,
  ) {
    final sheet = spreadsheet.sheets!.firstWhere(
      (sheet) => (sheet.properties?.sheetId ?? 0) == items.sheetId,
    );
    return addColumnRequests(
      items,
      name,
      sheetColumnCount: sheet.properties?.gridProperties?.columnCount,
    );
  }

  /// The requests that add a hidden sheet with the given [content].
  ///
  /// Adds the sheet to [existing] as well, so that a second one doesn't get the
  /// same ID.
  static List<sheets.Request> _addSheetRequests(
    List<sheets.SheetProperties> existing,
    String title,
    List<sheets.Request> Function(int sheetId) content,
  ) {
    final ids = {for (final sheet in existing) sheet.sheetId ?? 0};
    final titles = {for (final sheet in existing) sheet.title};
    var id = 1;
    while (ids.contains(id)) {
      id++;
    }
    var uniqueTitle = title;
    for (var i = 2; titles.contains(uniqueTitle); i++) {
      uniqueTitle = '$title$i';
    }
    final properties = sheets.SheetProperties(
      sheetId: id,
      title: uniqueTitle,
      gridProperties: sheets.GridProperties(
        rowCount: 1000,
        columnCount: 26,
        frozenRowCount: 1,
      ),
      hidden: true,
    );
    existing.add(properties);
    return [
      sheets.Request(addSheet: sheets.AddSheetRequest(properties: properties)),
      ...content(id),
    ];
  }

  /// Reads the current state of the tables, reliably enough to change them.
  ///
  /// Reads the values after the layout. The other way round, a row that someone
  /// adds in between would seem to be blank, and could be overwritten.
  Future<_Tables> _readTables(String spreadsheetId) =>
      translateReadErrors(() async {
        final infos = await _readInfos(spreadsheetId);
        final ranges = _rangesOf(infos);
        return _toTables(infos, await _readValues(spreadsheetId, ranges));
      });

  /// Reads the tables in half the time of [_readTables], only to show them.
  ///
  /// Reads the values along with the layout, guessing that the tables are where
  /// they were the last time. A row that someone adds at the same moment can be
  /// missing.
  Future<_Tables> _readTablesQuickly(String spreadsheetId) =>
      translateReadErrors(() async {
        final lastRanges = _lastRanges[spreadsheetId];
        final guessedValues = lastRanges == null
            ? null
            : _tryReadValues(spreadsheetId, lastRanges);
        final infos = await _readInfos(spreadsheetId);
        final ranges = _rangesOf(infos);
        final values = listEquals(ranges, lastRanges)
            ? await guessedValues
            : null;
        _lastRanges[spreadsheetId] = ranges;
        return _toTables(
          infos,
          values ?? await _readValues(spreadsheetId, ranges),
        );
      });

  Future<_TableInfos> _readInfos(String spreadsheetId) async {
    final spreadsheet = await _sheetsApi.spreadsheets.get(
      spreadsheetId,
      $fields: 'sheets(properties(sheetId,title),tables)',
    );
    return (
      items: SheetTableInfo.find(spreadsheet, itemTable, _itemColumns),
      categories: SheetTableInfo.find(
        spreadsheet,
        categoryTable,
        _categoryColumns,
      ),
      paymentMethods: SheetTableInfo.find(
        spreadsheet,
        paymentMethodTable,
        const [paymentMethodColumn],
      ),
      members: SheetTableInfo.tryFind(spreadsheet, memberTable, const [
        nameColumn,
      ]),
      colors: SheetTableInfo.tryFind(spreadsheet, colorTable, _colorColumns),
    );
  }

  /// The ranges of all tables, in the order that [_toTables] expects.
  static List<String> _rangesOf(_TableInfos infos) => [
    infos.items.rangeString,
    infos.categories.rangeString,
    infos.paymentMethods.rangeString,
    ?infos.members?.rangeString,
    ?infos.colors?.rangeString,
  ];

  Future<List<sheets.ValueRange>> _readValues(
    String spreadsheetId,
    List<String> ranges,
  ) async {
    final response = await _sheetsApi.spreadsheets.values.batchGet(
      spreadsheetId,
      ranges: ranges,
      majorDimension: 'ROWS',
      valueRenderOption: 'UNFORMATTED_VALUE',
      // Doesn't depend on how the date column is formatted.
      dateTimeRenderOption: 'SERIAL_NUMBER',
    );
    final valueRanges = response.valueRanges;
    if (valueRanges == null || valueRanges.length != ranges.length) {
      throw const KakeiboException('スプレッドシートを読み込めませんでした。');
    }
    return valueRanges;
  }

  /// Like [_readValues], but returns null if it fails, for example because a
  /// sheet has been renamed.
  Future<List<sheets.ValueRange>?> _tryReadValues(
    String spreadsheetId,
    List<String> ranges,
  ) async {
    try {
      return await _readValues(spreadsheetId, ranges);
    } on Exception {
      return null;
    }
  }

  static _Tables _toTables(_TableInfos infos, List<sheets.ValueRange> values) {
    final members = infos.members;
    final colors = infos.colors;
    return (
      items: SheetTable(infos.items, values[0]),
      categories: SheetTable(infos.categories, values[1]),
      paymentMethods: SheetTable(infos.paymentMethods, values[2]),
      members: members == null ? null : SheetTable(members, values[3]),
      colors: colors == null ? null : SheetTable(colors, values.last),
    );
  }

  /// The requests that sort the items by date and group the categories.
  static List<sheets.Request> _sortRequests(_Tables tables) => [
    ...tables.items.sortByDateRequests(dateColumn),
    ..._reorderRequests(
      tables.categories,
      categoryColumn,
      _readNames(tables.categories, categoryColumn),
    ),
  ];

  /// Makes the item table's dropdowns offer the names in the other tables.
  ///
  /// [additions] are names by column that are about to be written and might not
  /// be in the other tables. The next [load] removes them again if so.
  ///
  /// Returns whether it worked.
  Future<bool> _updateDropdowns(
    String spreadsheetId,
    _Tables tables, [
    Map<String, String> additions = const {},
  ]) async {
    final options = {
      categoryColumn: _readNames(tables.categories, categoryColumn),
      subcategoryColumn: _readNames(tables.categories, subcategoryColumn),
      paymentMethodColumn: _readNames(
        tables.paymentMethods,
        paymentMethodColumn,
      ),
      nameColumn: switch (tables.members) {
        final table? => _readNames(table, nameColumn),
        null => <String>[],
      },
    };
    for (final MapEntry(key: column, value: name) in additions.entries) {
      final names = options[column]!;
      if (name.isNotEmpty && !names.contains(name)) names.add(name);
    }
    return _tryWrite(
      spreadsheetId,
      dropdownRequests(tables.items.info, options),
    );
  }

  /// Like [_write], but returns whether it worked instead of throwing.
  ///
  /// For conveniences that must not keep data from being read or saved.
  Future<bool> _tryWrite(
    String spreadsheetId,
    List<sheets.Request> requests,
  ) async {
    try {
      await _write(spreadsheetId, requests);
      return true;
    } on KakeiboException {
      return false;
    }
  }

  /// The values of [item] by column, for the columns that are dropdowns.
  static Map<String, String> _dropdownValues(Item item) => {
    categoryColumn: item.category,
    subcategoryColumn: item.subcategory,
    paymentMethodColumn: item.paymentMethod,
    nameColumn: item.payer,
  };

  /// Sends [requests] as one batch.
  Future<void> _write(
    String spreadsheetId,
    List<sheets.Request> requests,
  ) async {
    if (requests.isEmpty) return;
    await translateWriteErrors(
      () => _sheetsApi.spreadsheets.batchUpdate(
        sheets.BatchUpdateSpreadsheetRequest(requests: requests),
        spreadsheetId,
        $fields: 'spreadsheetId',
      ),
    );
  }

  static ({List<Item> items, int unreadableRowCount}) _readItems(
    SheetTable table,
  ) {
    final items = <Item>[];
    var unreadableRowCount = 0;
    for (var i = 0; i < table.rows.length; i++) {
      if (table.isBlank(i, _itemColumns)) continue;
      final item = _readItem(table, i);
      if (item == null) {
        unreadableRowCount++;
      } else {
        items.add(item);
      }
    }
    return (items: items, unreadableRowCount: unreadableRowCount);
  }

  /// The item in row [index], or null if it has no readable date or amount.
  static Item? _readItem(SheetTable table, int index) {
    final date = parseDateCell(table.cell(index, dateColumn));
    final amount = parseAmountCell(table.cell(index, amountColumn));
    if (date == null || amount == null) return null;
    return Item(
      date: date,
      description: table.text(index, descriptionColumn),
      category: table.text(index, categoryColumn),
      subcategory: table.text(index, subcategoryColumn),
      amount: amount,
      paymentMethod: table.text(index, paymentMethodColumn),
      payer: table.hasColumn(nameColumn) ? table.text(index, nameColumn) : '',
      memo: table.hasColumn(memoColumn) ? table.text(index, memoColumn) : '',
      rowIndex: table.sheetRow(index),
    );
  }

  /// The categories mapped to their subcategories.
  static Map<String, List<String>> _readCategories(SheetTable table) {
    final categories = <String, List<String>>{};
    for (var i = 0; i < table.rows.length; i++) {
      final category = table.text(i, categoryColumn);
      if (category.isEmpty) continue;
      final subcategories = categories.putIfAbsent(category, () => []);
      final subcategory = table.text(i, subcategoryColumn);
      if (subcategory.isNotEmpty && !subcategories.contains(subcategory)) {
        subcategories.add(subcategory);
      }
    }
    return categories;
  }

  /// The distinct values of [column] that aren't blank.
  static List<String> _readNames(SheetTable table, String column) => ({
    for (var i = 0; i < table.rows.length; i++) table.text(i, column),
  }..remove('')).toList();

  static Map<TagKey, int> _readColors(SheetTable table) => {
    for (var i = 0; i < table.rows.length; i++)
      for (final kind in TagKind.values)
        if (kind.label == table.text(i, kindColumn))
          (
            kind: kind,
            category: table.text(i, categoryColumn),
            name: table.text(i, nameColumn),
          ): ?parseHexColor(
            table.text(i, colorColumn),
          ),
  };

  /// Throws if [table] can't hold the payer of [item].
  ///
  /// Someone may have removed the name column since the app last read it.
  static void _checkPayer(SheetTable table, Item item) {
    if (item.payer.isNotEmpty && !table.hasColumn(nameColumn)) {
      throw const KakeiboException(
        'スプレッドシートの「$itemTable」テーブルに「$nameColumn」列がありません。',
      );
    }
  }

  static SheetTable _requireTable(SheetTable? table) =>
      table ??
      (throw const KakeiboException('このスプレッドシートには、名前と色のための表がまだありません。'));

  /// The requests that sort [table] by the position of [column] in [names].
  static List<sheets.Request> _reorderRequests(
    SheetTable table,
    String column,
    List<String> names,
  ) => table.reorderRowsRequests(
    _sortedByName(table, column, names, [
      for (var i = 0; i < table.rows.length; i++) i,
    ]),
  );

  /// The order of all rows after those at [rowIndexes] have been put in the
  /// given order, sharing their places among themselves.
  static List<int> _orderWith(SheetTable table, List<int> rowIndexes) {
    final order = [for (var i = 0; i < table.rows.length; i++) i];
    final places = [...rowIndexes]..sort();
    for (final (position, place) in places.indexed) {
      order[place] = rowIndexes[position];
    }
    return order;
  }

  /// The [rowIndexes] sorted by the position of [column] in [names].
  ///
  /// Names that someone else has just added follow, and blank rows are last.
  static List<int> _sortedByName(
    SheetTable table,
    String column,
    List<String> names,
    List<int> rowIndexes,
  ) {
    final positionsByName = {
      for (final (position, name) in names.indexed) name: position,
    };
    int positionOf(int rowIndex) {
      final name = table.text(rowIndex, column);
      if (name.isEmpty) return names.length + 1;
      return positionsByName[name] ?? names.length;
    }

    final positions = {
      for (final rowIndex in rowIndexes) rowIndex: positionOf(rowIndex),
    };
    return [...rowIndexes]..sort((a, b) {
      final byPosition = positions[a]!.compareTo(positions[b]!);
      return byPosition != 0 ? byPosition : a.compareTo(b);
    });
  }

  static List<sheets.Request> _addNameRequests(
    SheetTable table,
    String column,
    String name,
  ) {
    if (_rowIndexesWith(table, column, name).isNotEmpty) _throwDuplicate(name);
    return table.addRowRequests({column: TextValue(name)});
  }

  static List<sheets.Request> _renameNameRequests(
    SheetTable table,
    String column,
    String oldName,
    String newName,
  ) {
    final rowIndexes = _rowIndexesWith(table, column, oldName);
    if (rowIndexes.isEmpty) _throwMissing(oldName);
    if (_rowIndexesWith(table, column, newName).isNotEmpty) {
      _throwDuplicate(newName);
    }
    return table.fillColumnRequests(rowIndexes, column, newName);
  }

  static List<sheets.Request> _deleteNameRequests(
    SheetTable table,
    String column,
    String name,
  ) {
    final rowIndexes = _rowIndexesWith(table, column, name);
    if (rowIndexes.isEmpty) _throwMissing(name);
    return table.deleteRowsRequests(rowIndexes);
  }

  /// The index of the row that currently holds [item].
  ///
  /// This is the row it was read from, or if that has changed, the only other
  /// row with the same content. An item that hasn't been read back since it was
  /// added is in the last such row. Throws an [ItemConflictException] if the
  /// row can't be determined.
  static int _findItem(SheetTable table, Item item) {
    // Nearly always still in place, so look there before reading all rows.
    final lastSheetRow = item.rowIndex;
    final lastIndex = lastSheetRow == null
        ? null
        : table.indexOfSheetRow(lastSheetRow);
    if (lastIndex != null && _readItem(table, lastIndex) == item) {
      return lastIndex;
    }

    final matches = [
      for (var i = 0; i < table.rows.length; i++)
        if (_readItem(table, i) == item) i,
    ];
    final isNew = lastSheetRow == null;
    if (matches.length == 1 || (isNew && matches.isNotEmpty)) {
      return matches.last;
    }
    throw const ItemConflictException();
  }

  /// The indexes of the rows whose [column] contains exactly [text].
  static List<int> _rowIndexesWith(
    SheetTable table,
    String column,
    String text,
  ) => [
    for (var i = 0; i < table.rows.length; i++)
      if (table.text(i, column) == text) i,
  ];

  static List<int> _categoryRowIndexes(SheetTable table, String category) =>
      _rowIndexesWith(table, categoryColumn, category);

  static List<int> _colorRowIndexes(SheetTable table, TagKey key) => [
    for (final i in _rowIndexesWith(table, kindColumn, key.kind.label))
      if (table.text(i, categoryColumn) == key.category &&
          table.text(i, nameColumn) == key.name)
        i,
  ];

  static List<int> _subcategoryRowIndexes(
    SheetTable table,
    String category,
    String subcategory,
  ) => [
    for (final i in _categoryRowIndexes(table, category))
      if (table.text(i, subcategoryColumn) == subcategory) i,
  ];

  /// Like [_categoryRowIndexes], but throws if there are none.
  static List<int> _requireCategoryRowIndexes(
    SheetTable table,
    String category,
  ) {
    final rowIndexes = _categoryRowIndexes(table, category);
    if (rowIndexes.isEmpty) _throwMissing(category);
    return rowIndexes;
  }

  /// Like [_subcategoryRowIndexes], but throws if there are none.
  static List<int> _requireSubcategoryRowIndexes(
    SheetTable table,
    String category,
    String subcategory,
  ) {
    final rowIndexes = _subcategoryRowIndexes(table, category, subcategory);
    if (rowIndexes.isEmpty) _throwMissing(subcategory);
    return rowIndexes;
  }

  static Never _throwDuplicate(String name) =>
      throw KakeiboException('「$name」はすでにあります。');

  static Never _throwMissing(String name) =>
      throw KakeiboException('「$name」がスプレッドシートに見つかりません。');
}
