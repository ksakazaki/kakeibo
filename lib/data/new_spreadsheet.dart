import 'package:googleapis/sheets/v4.dart' as sheets;

import 'sheet_cells.dart';
import 'sheet_schema.dart';

const _itemSheetId = 0;
const _categorySheetId = 1;
const _paymentMethodSheetId = 2;
const _memberSheetId = 3;
const _colorSheetId = 4;

/// The title of the sheet with the items.
const itemSheetTitle = 'データ';

/// The title of the sheet with the categories.
const categorySheetTitle = 'カテゴリ';

/// The title of the sheet with the members.
const memberSheetTitle = '名前';

/// The title of the sheet with the tag colors.
const colorSheetTitle = '色';

/// The columns of the item table in a [newSpreadsheet], with their types.
const newItemColumns = [
  (dateColumn, 'DATE'),
  (descriptionColumn, 'TEXT'),
  (categoryColumn, 'TEXT'),
  (subcategoryColumn, 'TEXT'),
  (amountColumn, 'DOUBLE'),
  (paymentMethodColumn, 'TEXT'),
  (nameColumn, 'TEXT'),
  (memoColumn, 'TEXT'),
];

/// An empty spreadsheet with one sheet per table.
///
/// Only the one with the items is visible, since the others are edited in the
/// app.
sheets.Spreadsheet newSpreadsheet(String title) => sheets.Spreadsheet(
  properties: sheets.SpreadsheetProperties(
    title: title,
    locale: 'ja_JP',
    timeZone: 'Asia/Tokyo',
  ),
  sheets: [
    for (final (id, name) in const [
      (_itemSheetId, itemSheetTitle),
      (_categorySheetId, categorySheetTitle),
      (_paymentMethodSheetId, '支払方法'),
      (_memberSheetId, memberSheetTitle),
      (_colorSheetId, colorSheetTitle),
    ])
      sheets.Sheet(
        properties: sheets.SheetProperties(
          sheetId: id,
          title: name,
          gridProperties: sheets.GridProperties(frozenRowCount: 1),
          hidden: id != _itemSheetId,
        ),
      ),
  ],
);

/// The requests that add the tables, all of them empty, to a [newSpreadsheet].
List<sheets.Request> newSpreadsheetTableRequests() => [
  ..._tableRequests(_itemSheetId, itemTable, newItemColumns),
  _amountFormatRequest(),
  ..._tableRequests(_categorySheetId, categoryTable, const [
    (categoryColumn, 'TEXT'),
    (subcategoryColumn, 'TEXT'),
  ]),
  ..._tableRequests(_paymentMethodSheetId, paymentMethodTable, const [
    (paymentMethodColumn, 'TEXT'),
  ]),
  ...memberTableRequests(_memberSheetId),
  ...colorTableRequests(_colorSheetId),
];

/// The request that formats the amounts, including those entered later.
sheets.Request _amountFormatRequest() {
  final column = newItemColumns.indexWhere((c) => c.$1 == amountColumn);
  return sheets.Request(
    repeatCell: sheets.RepeatCellRequest(
      cell: sheets.CellData(userEnteredFormat: amountCellFormat),
      fields: 'userEnteredFormat.numberFormat',
      range: sheets.GridRange(
        sheetId: _itemSheetId,
        startRowIndex: 1,
        startColumnIndex: column,
        endColumnIndex: column + 1,
      ),
    ),
  );
}

/// The requests that add the member table to an empty sheet.
List<sheets.Request> memberTableRequests(int sheetId) =>
    _tableRequests(sheetId, memberTable, const [(nameColumn, 'TEXT')]);

/// The requests that add the color table to an empty sheet.
List<sheets.Request> colorTableRequests(int sheetId) =>
    _tableRequests(sheetId, colorTable, const [
      (kindColumn, 'TEXT'),
      (categoryColumn, 'TEXT'),
      (nameColumn, 'TEXT'),
      (colorColumn, 'TEXT'),
    ]);

/// The requests that add an empty table called [name] to an empty sheet.
List<sheets.Request> _tableRequests(
  int sheetId,
  String name,
  List<(String name, String type)> columns,
) => [
  sheets.Request(
    updateCells: sheets.UpdateCellsRequest(
      fields: 'userEnteredValue',
      start: sheets.GridCoordinate(
        sheetId: sheetId,
        rowIndex: 0,
        columnIndex: 0,
      ),
      rows: [
        sheets.RowData(
          values: [
            for (final (name, _) in columns)
              sheets.CellData(userEnteredValue: TextValue(name).extendedValue),
          ],
        ),
      ],
    ),
  ),
  sheets.Request(
    addTable: sheets.AddTableRequest(
      table: sheets.Table(
        name: name,
        range: sheets.GridRange(
          sheetId: sheetId,
          startRowIndex: 0,
          // A table needs at least one body row.
          endRowIndex: 2,
          startColumnIndex: 0,
          endColumnIndex: columns.length,
        ),
        columnProperties: [
          for (final (index, (name, type)) in columns.indexed)
            sheets.TableColumnProperties(
              columnIndex: index,
              columnName: name,
              columnType: type,
            ),
        ],
      ),
    ),
  ),
];
