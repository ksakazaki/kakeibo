import 'package:googleapis/sheets/v4.dart' as sheets;

import 'new_spreadsheet.dart';
import 'sheet_cells.dart';
import 'sheet_schema.dart';

const _summarySheetId = 5;
const _sourceSheetId = 6;

const _unsetName = '未設定';

// The columns of the source sheet, in this order.
const _monthColumn = '年月';
const _categoryOrderColumn = '大項目順';
const _subcategoryOrderColumn = '小項目順';
const _sourceColumns = [
  _monthColumn,
  _categoryOrderColumn,
  categoryColumn,
  _subcategoryOrderColumn,
  subcategoryColumn,
  nameColumn,
  amountColumn,
];

/// The number of header rows of the pivot table: titles, months and members.
const _headerRowCount = 3;

/// The number of row headings of the pivot table, including the order columns.
const _headingColumnCount = 4;

/// The requests that add a visible sheet with a pivot table to a new
/// spreadsheet.
///
/// The table has a row per category and subcategory, and a column per month and
/// member. A pivot table can only sort by its own values, so it reads the items
/// from a hidden sheet that adds the position of each category and subcategory.
List<sheets.Request> summarySheetRequests() => [
  ..._sourceSheetRequests(),
  sheets.Request(
    addSheet: sheets.AddSheetRequest(
      properties: sheets.SheetProperties(
        sheetId: _summarySheetId,
        title: '集計',
        index: 1, // Right after the sheet with the items.
        gridProperties: sheets.GridProperties(
          rowCount: 1000,
          columnCount: 300,
          frozenRowCount: _headerRowCount,
          frozenColumnCount: _headingColumnCount,
        ),
      ),
    ),
  ),
  sheets.Request(
    updateCells: sheets.UpdateCellsRequest(
      fields: 'pivotTable',
      start: sheets.GridCoordinate(
        sheetId: _summarySheetId,
        rowIndex: 0,
        columnIndex: 0,
      ),
      rows: [
        sheets.RowData(values: [sheets.CellData(pivotTable: _pivotTable())]),
      ],
    ),
  ),
];

/// The requests that make the pivot table easier to read.
///
/// The table works without them.
List<sheets.Request> summaryFormatRequests() => [
  _numberFormatRequest(
    '#,##0',
    sheets.GridRange(
      sheetId: _summarySheetId,
      startRowIndex: _headerRowCount,
      startColumnIndex: _headingColumnCount,
    ),
  ),
  // The first column has the positions of the categories, but also the heading
  // of the grand total. So it can't be hidden, but this format hides numbers.
  _numberFormatRequest(
    ';;;@',
    sheets.GridRange(
      sheetId: _summarySheetId,
      startRowIndex: _headerRowCount,
      startColumnIndex: 0,
      endColumnIndex: 1,
    ),
  ),
  _columnRequest(0, sheets.DimensionProperties(pixelSize: 60), 'pixelSize'),
  // The positions of the subcategories.
  _columnRequest(
    2,
    sheets.DimensionProperties(hiddenByUser: true),
    'hiddenByUser',
  ),
];

sheets.PivotTable _pivotTable() => sheets.PivotTable(
  // Has no last row, so that it covers items added later.
  source: sheets.GridRange(
    sheetId: _sourceSheetId,
    startRowIndex: 0,
    startColumnIndex: 0,
    endColumnIndex: _sourceColumns.length,
  ),
  // Leaves out the blank rows below the items.
  filterSpecs: [
    sheets.PivotFilterSpec(
      columnOffsetIndex: _sourceColumns.indexOf(_monthColumn),
      filterCriteria: sheets.PivotFilterCriteria(
        condition: sheets.BooleanCondition(type: 'NOT_BLANK'),
        visibleByDefault: true,
      ),
    ),
  ],
  // The totals of a group add up its members within the group before it. So
  // those of the first group are the grand total, and those of the third are
  // the totals of the categories. The others would only repeat a single row.
  rows: [
    _pivotGroup(_categoryOrderColumn, showTotals: true, label: '順'),
    _pivotGroup(categoryColumn, showTotals: false),
    _pivotGroup(_subcategoryOrderColumn, showTotals: true),
    _pivotGroup(subcategoryColumn, showTotals: false),
  ],
  columns: [
    _pivotGroup(_monthColumn, showTotals: true)
      ..groupRule = sheets.PivotGroupRule(
        dateTimeRule: sheets.DateTimeRule(type: 'YEAR_MONTH'),
      ),
    _pivotGroup(nameColumn, showTotals: true),
  ],
  values: [
    sheets.PivotValue(
      sourceColumnOffset: _sourceColumns.indexOf(amountColumn),
      summarizeFunction: 'SUM',
      name: '合計金額',
    ),
  ],
  valueLayout: 'HORIZONTAL',
);

sheets.PivotGroup _pivotGroup(
  String column, {
  required bool showTotals,
  String? label,
}) => sheets.PivotGroup(
  sourceColumnOffset: _sourceColumns.indexOf(column),
  label: label,
  showTotals: showTotals,
  sortOrder: 'ASCENDING',
);

/// The requests that add the hidden sheet that the pivot table reads.
///
/// Its formulas list the items along with the positions of their categories.
List<sheets.Request> _sourceSheetRequests() => [
  sheets.Request(
    addSheet: sheets.AddSheetRequest(
      properties: sheets.SheetProperties(
        sheetId: _sourceSheetId,
        title: '集計用データ',
        gridProperties: sheets.GridProperties(
          rowCount: 20000,
          columnCount: _sourceColumns.length,
          frozenRowCount: 1,
        ),
        hidden: true,
      ),
    ),
  ),
  sheets.Request(
    updateCells: sheets.UpdateCellsRequest(
      fields: 'userEnteredValue',
      start: sheets.GridCoordinate(
        sheetId: _sourceSheetId,
        rowIndex: 0,
        columnIndex: 0,
      ),
      rows: [
        sheets.RowData(
          values: [
            for (final column in _sourceColumns)
              sheets.CellData(
                userEnteredValue: TextValue(column).extendedValue,
              ),
          ],
        ),
        sheets.RowData(
          values: [
            for (final formula in _sourceFormulas())
              sheets.CellData(
                userEnteredValue: sheets.ExtendedValue(formulaValue: formula),
              ),
          ],
        ),
      ],
    ),
  ),
  // Grouping by month needs dates rather than plain numbers.
  sheets.Request(
    repeatCell: sheets.RepeatCellRequest(
      cell: sheets.CellData(userEnteredFormat: dateCellFormat),
      fields: 'userEnteredFormat.numberFormat',
      range: sheets.GridRange(
        sheetId: _sourceSheetId,
        startRowIndex: 1,
        startColumnIndex: 0,
        endColumnIndex: 1,
      ),
    ),
  ),
];

/// The formula for each of the [_sourceColumns]. Each fills its whole column.
///
/// They refer to entire columns, because such references stay the same when
/// rows are added, deleted or sorted.
List<String> _sourceFormulas() {
  String itemsIn(String column) {
    final position = newItemColumns.indexWhere((c) => c.$1 == column);
    final letters = columnLetters(position);
    return "'$itemSheetTitle'!$letters:$letters";
  }

  final hasDate = 'ISNUMBER(${itemsIn(dateColumn)})';
  String valuesOf(String column) =>
      '=IFERROR(FILTER(${itemsIn(column)},$hasDate))';
  String namesOf(String column) {
    final names = itemsIn(column);
    return '=IFERROR(ARRAYFORMULA('
        'FILTER(IF($names="","$_unsetName",$names),$hasDate)))';
  }

  // The rows of the category table are in the user's order. Names that aren't
  // in it come after the others, and items without a name come last.
  String positionsOf(String names, String keys, String sortedKeys) =>
      '=ARRAYFORMULA(IF(A2:A="",,IF($names="$_unsetName",1000001,'
      'IFNA(XMATCH($keys,$sortedKeys),1000000))))';
  const categories = "'$categorySheetTitle'!A:A";
  const subcategories = "'$categorySheetTitle'!B:B";

  return [
    valuesOf(dateColumn),
    positionsOf('C2:C', 'C2:C', categories),
    namesOf(categoryColumn),
    positionsOf('E2:E', 'C2:C&"/"&E2:E', '$categories&"/"&$subcategories'),
    namesOf(subcategoryColumn),
    namesOf(nameColumn),
    valuesOf(amountColumn),
  ];
}

sheets.Request _numberFormatRequest(String pattern, sheets.GridRange range) =>
    sheets.Request(
      repeatCell: sheets.RepeatCellRequest(
        cell: sheets.CellData(
          userEnteredFormat: sheets.CellFormat(
            numberFormat: sheets.NumberFormat(type: 'NUMBER', pattern: pattern),
          ),
        ),
        fields: 'userEnteredFormat.numberFormat',
        range: range,
      ),
    );

/// The request that sets [fields] of a column of the pivot table.
sheets.Request _columnRequest(
  int column,
  sheets.DimensionProperties properties,
  String fields,
) => sheets.Request(
  updateDimensionProperties: sheets.UpdateDimensionPropertiesRequest(
    range: sheets.DimensionRange(
      sheetId: _summarySheetId,
      dimension: 'COLUMNS',
      startIndex: column,
      endIndex: column + 1,
    ),
    properties: properties,
    fields: fields,
  ),
);
