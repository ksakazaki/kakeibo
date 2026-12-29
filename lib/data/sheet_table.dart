import 'package:flutter/foundation.dart' show listEquals;
import 'package:googleapis/sheets/v4.dart' as sheets;

import 'kakeibo_exception.dart';
import 'sheet_cells.dart';

/// Where a Google Sheets table is and which columns it has.
final class SheetTableInfo {
  final String name;
  final String tableId;
  final String sheetName;
  final int sheetId;

  /// The 0-based sheet row of the header. The body starts right below it.
  final int headerRow;

  /// The 0-based sheet row after the last body row.
  final int endRow;
  final int startColumn;
  final int endColumn;

  /// The column names mapped to their position within the table.
  final Map<String, int> columns;

  /// The columns as the API describes them, in table order.
  final List<sheets.TableColumnProperties> columnProperties;

  const SheetTableInfo({
    required this.name,
    required this.tableId,
    required this.sheetName,
    required this.sheetId,
    required this.headerRow,
    required this.endRow,
    required this.startColumn,
    required this.endColumn,
    required this.columns,
    required this.columnProperties,
  });

  /// Finds the table called [name].
  ///
  /// Throws a [KakeiboException] if there is no such table, or if it lacks one
  /// of the [requiredColumns].
  factory SheetTableInfo.find(
    sheets.Spreadsheet spreadsheet,
    String name,
    List<String> requiredColumns,
  ) =>
      tryFind(spreadsheet, name, requiredColumns) ??
      (throw KakeiboException('スプレッドシートにテーブル「$name」が見つかりません。'));

  /// Like [SheetTableInfo.find], but returns null if there is no such table.
  static SheetTableInfo? tryFind(
    sheets.Spreadsheet spreadsheet,
    String name,
    List<String> requiredColumns,
  ) {
    for (final sheet in spreadsheet.sheets ?? <sheets.Sheet>[]) {
      for (final table in sheet.tables ?? <sheets.Table>[]) {
        if (table.name != name) continue;

        final range = table.range;
        final tableId = table.tableId;
        final sheetName = sheet.properties?.title;
        final endRow = range?.endRowIndex;
        final endColumn = range?.endColumnIndex;
        if (tableId == null ||
            sheetName == null ||
            endRow == null ||
            endColumn == null) {
          continue;
        }

        final columnProperties =
            table.columnProperties ?? <sheets.TableColumnProperties>[];
        final columns = {
          for (final (position, column) in columnProperties.indexed)
            if (column.columnName != null)
              column.columnName!: column.columnIndex ?? position,
        };
        for (final column in requiredColumns) {
          if (!columns.containsKey(column)) {
            throw KakeiboException('テーブル「$name」に「$column」列がありません。');
          }
        }

        return SheetTableInfo(
          name: name,
          tableId: tableId,
          sheetName: sheetName,
          // The API leaves out indexes and IDs that are 0 in some responses.
          sheetId: sheet.properties?.sheetId ?? 0,
          headerRow: range?.startRowIndex ?? 0,
          endRow: endRow,
          startColumn: range?.startColumnIndex ?? 0,
          endColumn: endColumn,
          columns: columns,
          columnProperties: columnProperties,
        );
      }
    }
    return null;
  }

  /// The columns of the table from its header downwards, in A1 notation.
  ///
  /// Has no last row, so it stays the same when rows are added or deleted.
  String get rangeString {
    final sheet = sheetName.replaceAll("'", "''");
    final firstColumn = columnLetters(startColumn);
    final lastColumn = columnLetters(endColumn - 1);
    return "'$sheet'!$firstColumn${headerRow + 1}:$lastColumn";
  }
}

/// The content of a table, and the requests that change it.
///
/// Nothing changes until the requests are sent. An index is the position of a
/// row in [rows].
final class SheetTable {
  final SheetTableInfo info;

  /// The cells of the body, row by row, including blank rows.
  final List<List<Object?>> rows;

  SheetTable(this.info, sheets.ValueRange valueRange)
    : rows = _bodyRows(info, valueRange.values ?? const []);

  static List<List<Object?>> _bodyRows(
    SheetTableInfo info,
    List<List<Object?>> values,
  ) {
    final width = info.endColumn - info.startColumn;
    // The API leaves out blank rows and cells at the end.
    return [
      for (var i = 1; i < info.endRow - info.headerRow; i++)
        [
          for (var j = 0; j < width; j++)
            i < values.length && j < values[i].length ? values[i][j] : null,
        ],
    ];
  }

  int get _firstBodyRow => info.headerRow + 1;

  /// The 0-based sheet row of the row at [index].
  int sheetRow(int index) => _firstBodyRow + index;

  /// The index of the 0-based [sheetRow], or null if it isn't in the body.
  int? indexOfSheetRow(int sheetRow) {
    final index = sheetRow - _firstBodyRow;
    return index >= 0 && index < rows.length ? index : null;
  }

  /// Whether there is a column called [column].
  bool hasColumn(String column) => info.columns.containsKey(column);

  /// The value in [column] as the API returned it.
  Object? cell(int index, String column) => rows[index][info.columns[column]!];

  /// The value in [column] as trimmed text. Empty if the cell is blank.
  String text(int index, String column) => parseTextCell(cell(index, column));

  /// Whether all of the given [columns] are blank.
  bool isBlank(int index, Iterable<String> columns) =>
      columns.every((column) => text(index, column).isEmpty);

  /// The requests that write [values], by column, to the row at [index].
  List<sheets.Request> setCellsRequests(
    int index,
    Map<String, CellValue> values,
  ) => [
    for (final MapEntry(key: column, :value) in values.entries)
      _updateCellRequest(sheetRow(index), column, value),
  ];

  /// The requests that write [text] to [column] in the rows at [indexes].
  List<sheets.Request> fillColumnRequests(
    List<int> indexes,
    String column,
    String text,
  ) => [
    for (final (:start, :end) in _runs(indexes))
      sheets.Request(
        updateCells: sheets.UpdateCellsRequest(
          fields: 'userEnteredValue',
          start: _coordinate(sheetRow(start), column),
          rows: [
            for (var i = start; i < end; i++)
              sheets.RowData(
                values: [
                  sheets.CellData(
                    userEnteredValue: TextValue(text).extendedValue,
                  ),
                ],
              ),
          ],
        ),
      ),
  ];

  /// The requests that add a row with [values], by column.
  ///
  /// The row goes below the last one with a value in one of these columns.
  List<sheets.Request> addRowRequests(Map<String, CellValue> values) {
    var index = rows.length;
    while (index > 0 && isBlank(index - 1, values.keys)) {
      index--;
    }
    if (index < rows.length) return setCellsRequests(index, values);

    final cells = List.generate(
      info.endColumn - info.startColumn,
      (_) => sheets.CellData(),
    );
    for (final MapEntry(key: column, :value) in values.entries) {
      cells[info.columns[column]!].userEnteredValue = value.extendedValue;
    }
    return [
      sheets.Request(
        appendCells: sheets.AppendCellsRequest(
          tableId: info.tableId,
          sheetId: info.sheetId,
          fields: 'userEnteredValue',
          rows: [sheets.RowData(values: cells)],
        ),
      ),
      // Without a format, a date would show up as the day count.
      for (final MapEntry(key: column, :value) in values.entries)
        if (value.format case final format?)
          _formatRequest(
            column,
            format,
            startRow: info.endRow,
            endRow: info.endRow + 1,
          ),
    ];
  }

  /// The request that gives all rows of [column] the given [format].
  sheets.Request formatColumnRequest(String column, sheets.CellFormat format) =>
      _formatRequest(
        column,
        format,
        startRow: _firstBodyRow,
        endRow: info.endRow,
      );

  sheets.Request _formatRequest(
    String column,
    sheets.CellFormat format, {
    required int startRow,
    required int endRow,
  }) => sheets.Request(
    repeatCell: sheets.RepeatCellRequest(
      cell: sheets.CellData(userEnteredFormat: format),
      fields: 'userEnteredFormat.numberFormat',
      range: sheets.GridRange(
        sheetId: info.sheetId,
        startRowIndex: startRow,
        endRowIndex: endRow,
        startColumnIndex: _sheetColumn(column),
        endColumnIndex: _sheetColumn(column) + 1,
      ),
    ),
  );

  /// The requests that delete the rows at [indexes].
  ///
  /// Cells beside the table stay where they are.
  List<sheets.Request> deleteRowsRequests(List<int> indexes) {
    final toDelete = indexes.toSet();
    // A table needs a body row, so the last one is cleared instead.
    final keepsRow = toDelete.length < rows.length;
    if (!keepsRow) toDelete.remove(0);

    return [
      if (!keepsRow)
        sheets.Request(
          updateCells: sheets.UpdateCellsRequest(
            fields: 'userEnteredValue',
            range: _rowRange(0, 1),
          ),
        ),
      // From the bottom up, so that the remaining indexes stay valid.
      for (final (:start, :end) in _runs(toDelete.toList()).reversed)
        sheets.Request(
          deleteRange: sheets.DeleteRangeRequest(
            range: _rowRange(start, end),
            shiftDimension: 'ROWS',
          ),
        ),
    ];
  }

  /// The requests that sort the rows by the date in [column].
  ///
  /// Rows without a readable date come last. Empty if the rows are in order.
  List<sheets.Request> sortByDateRequests(String column) {
    // Mirrors how Sheets sorts: numbers, then text, then blank cells.
    (int group, num value) keyOf(int index) {
      final value = cell(index, column);
      if (value is num) return (0, value);
      final date = parseDateCell(value);
      if (date != null) return (0, dateToSerial(date));
      return (text(index, column).isEmpty ? 2 : 1, 0);
    }

    if (_isSorted([for (var i = 0; i < rows.length; i++) keyOf(i)])) return [];

    return [
      // Sheets would put dates that are stored as text after all others.
      for (var i = 0; i < rows.length; i++)
        if (cell(i, column) is String)
          if (parseDateCell(cell(i, column)) case final date?)
            ...setCellsRequests(i, {column: DateValue(date)}),
      sheets.Request(
        sortRange: sheets.SortRangeRequest(
          range: _rowRange(0, rows.length),
          sortSpecs: [
            sheets.SortSpec(
              dimensionIndex: _sheetColumn(column),
              sortOrder: 'ASCENDING',
            ),
          ],
        ),
      ),
    ];
  }

  /// The requests that turn row `i` into what row `order[i]` was.
  ///
  /// They rewrite the values within the table instead of moving sheet rows,
  /// which would also move whatever is beside the table. Rows that stay in
  /// place aren't touched.
  List<sheets.Request> reorderRowsRequests(List<int> order) {
    final movedIndexes = [
      for (final (index, oldIndex) in order.indexed)
        if (index != oldIndex) index,
    ];
    return [
      for (final (:start, :end) in _runs(movedIndexes))
        sheets.Request(
          updateCells: sheets.UpdateCellsRequest(
            fields: 'userEnteredValue',
            range: _rowRange(start, end),
            rows: [
              for (final oldIndex in order.getRange(start, end))
                sheets.RowData(
                  values: [
                    for (final cell in rows[oldIndex])
                      sheets.CellData(userEnteredValue: _rawValue(cell)),
                  ],
                ),
            ],
          ),
        ),
    ];
  }

  static bool _isSorted(List<(int group, num value)> keys) {
    for (var i = 1; i < keys.length; i++) {
      final (previousGroup, previousValue) = keys[i - 1];
      final (group, value) = keys[i];
      if (group < previousGroup) return false;
      if (group == previousGroup && value < previousValue) return false;
    }
    return true;
  }

  /// The [cell] in the form in which it can be written back.
  static sheets.ExtendedValue? _rawValue(Object? cell) => switch (cell) {
    null || '' => null,
    final num number => sheets.ExtendedValue(numberValue: number.toDouble()),
    final bool flag => sheets.ExtendedValue(boolValue: flag),
    _ => sheets.ExtendedValue(stringValue: cell.toString()),
  };

  sheets.Request _updateCellRequest(int row, String column, CellValue value) {
    final format = value.format;
    return sheets.Request(
      updateCells: sheets.UpdateCellsRequest(
        fields: format == null
            ? 'userEnteredValue'
            : 'userEnteredValue,userEnteredFormat.numberFormat',
        start: _coordinate(row, column),
        rows: [
          sheets.RowData(
            values: [
              sheets.CellData(
                userEnteredValue: value.extendedValue,
                userEnteredFormat: format,
              ),
            ],
          ),
        ],
      ),
    );
  }

  int _sheetColumn(String column) => info.startColumn + info.columns[column]!;

  sheets.GridCoordinate _coordinate(int row, String column) =>
      sheets.GridCoordinate(
        sheetId: info.sheetId,
        rowIndex: row,
        columnIndex: _sheetColumn(column),
      );

  sheets.GridRange _rowRange(int start, int end) => sheets.GridRange(
    sheetId: info.sheetId,
    startRowIndex: sheetRow(start),
    endRowIndex: sheetRow(end),
    startColumnIndex: info.startColumn,
    endColumnIndex: info.endColumn,
  );

  /// Groups [indexes] into runs of neighbours, in ascending order.
  static List<({int start, int end})> _runs(List<int> indexes) {
    final runs = <({int start, int end})>[];
    for (final index in [...indexes]..sort()) {
      if (runs.isNotEmpty && runs.last.end == index) {
        runs.last = (start: runs.last.start, end: index + 1);
      } else {
        runs.add((start: index, end: index + 1));
      }
    }
    return runs;
  }
}

/// The requests that add a text column to the right of a table.
///
/// A new sheet column is inserted for it, so that nothing beside the table is
/// overwritten.
List<sheets.Request> addColumnRequests(
  SheetTableInfo table,
  String name, {
  required int? sheetColumnCount,
}) {
  final column = table.endColumn;
  return [
    if (sheetColumnCount != null && column >= sheetColumnCount)
      // Columns can only be inserted before an existing one.
      sheets.Request(
        appendDimension: sheets.AppendDimensionRequest(
          sheetId: table.sheetId,
          dimension: 'COLUMNS',
          length: 1,
        ),
      )
    else
      sheets.Request(
        insertDimension: sheets.InsertDimensionRequest(
          inheritFromBefore: true,
          range: sheets.DimensionRange(
            sheetId: table.sheetId,
            dimension: 'COLUMNS',
            startIndex: column,
            endIndex: column + 1,
          ),
        ),
      ),
    // The header cell becomes the name of the table column.
    sheets.Request(
      updateCells: sheets.UpdateCellsRequest(
        fields: 'userEnteredValue',
        start: sheets.GridCoordinate(
          sheetId: table.sheetId,
          rowIndex: table.headerRow,
          columnIndex: column,
        ),
        rows: [
          sheets.RowData(
            values: [
              sheets.CellData(userEnteredValue: TextValue(name).extendedValue),
            ],
          ),
        ],
      ),
    ),
    sheets.Request(
      updateTable: sheets.UpdateTableRequest(
        fields: 'range',
        table: sheets.Table(
          tableId: table.tableId,
          range: sheets.GridRange(
            sheetId: table.sheetId,
            startRowIndex: table.headerRow,
            endRowIndex: table.endRow,
            startColumnIndex: table.startColumn,
            endColumnIndex: column + 1,
          ),
        ),
      ),
    ),
  ];
}

const _dropdownType = 'DROPDOWN';

/// The requests that turn columns into dropdowns with the given [options].
///
/// The options are by column. Empty if the dropdowns are up to date.
///
/// A dropdown can't be empty, so a column without options becomes plain text.
/// Leaves dropdowns alone that take their options from a range, which the user
/// must have set up.
List<sheets.Request> dropdownRequests(
  SheetTableInfo table,
  Map<String, List<String>> options,
) {
  var hasChanges = false;
  final newProperties = <sheets.TableColumnProperties>[];
  for (final (index, column) in table.columnProperties.indexed) {
    final columnOptions = options[column.columnName];
    final condition = column.dataValidationRule?.condition;
    final isDropdown = column.columnType == _dropdownType;
    final currentOptions = [
      if (isDropdown)
        for (final value in condition?.values ?? <sheets.ConditionValue>[])
          value.userEnteredValue,
    ];
    final takesOptionsFromRange =
        isDropdown && condition?.type != 'ONE_OF_LIST';
    if (columnOptions == null ||
        takesOptionsFromRange ||
        listEquals(currentOptions, columnOptions)) {
      newProperties.add(column);
      continue;
    }

    hasChanges = true;
    newProperties.add(
      sheets.TableColumnProperties(
        columnIndex: column.columnIndex ?? index,
        columnName: column.columnName,
        columnType: columnOptions.isEmpty ? 'TEXT' : _dropdownType,
        dataValidationRule: columnOptions.isEmpty
            ? null
            : sheets.TableColumnDataValidationRule(
                condition: sheets.BooleanCondition(
                  type: 'ONE_OF_LIST',
                  values: [
                    for (final option in columnOptions)
                      sheets.ConditionValue(userEnteredValue: option),
                  ],
                ),
              ),
      ),
    );
  }
  return [
    if (hasChanges)
      sheets.Request(
        updateTable: sheets.UpdateTableRequest(
          fields: 'columnProperties',
          table: sheets.Table(
            tableId: table.tableId,
            // Replaces all columns, so it has to include the unchanged ones.
            columnProperties: newProperties,
          ),
        ),
      ),
  ];
}
