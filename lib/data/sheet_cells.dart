import 'package:googleapis/sheets/v4.dart' as sheets;

/// A value to write to a cell.
sealed class CellValue {
  const CellValue();

  /// This value as the API expects it.
  sheets.ExtendedValue get extendedValue;

  /// How Sheets shows this value, or null to keep the format of the cell.
  sheets.CellFormat? get format => null;
}

/// Text, which stays text even if it looks like a formula, such as "=A1".
final class TextValue extends CellValue {
  final String text;

  const TextValue(this.text);

  @override
  sheets.ExtendedValue get extendedValue =>
      sheets.ExtendedValue(stringValue: text);
}

/// An amount of money. See [amountCellFormat].
final class NumberValue extends CellValue {
  final int number;

  const NumberValue(this.number);

  @override
  sheets.ExtendedValue get extendedValue =>
      sheets.ExtendedValue(numberValue: number.toDouble());

  @override
  sheets.CellFormat get format => amountCellFormat;
}

/// A date, which Sheets stores as a number. See [dateCellFormat].
final class DateValue extends CellValue {
  final DateTime date;

  const DateValue(this.date);

  @override
  sheets.ExtendedValue get extendedValue =>
      sheets.ExtendedValue(numberValue: dateToSerial(date).toDouble());

  @override
  sheets.CellFormat get format => dateCellFormat;
}

/// The format that makes Sheets show amounts with thousands separators.
final amountCellFormat = sheets.CellFormat(
  numberFormat: sheets.NumberFormat(type: 'NUMBER', pattern: '#,##0'),
);

/// The format that makes Sheets show a [DateValue] as a date.
final dateCellFormat = sheets.CellFormat(
  numberFormat: sheets.NumberFormat(type: 'DATE', pattern: 'yyyy/m/d'),
);

/// The number that Sheets stores for [date]: the days since 1899-12-30.
int dateToSerial(DateTime date) => DateTime.utc(
  date.year,
  date.month,
  date.day,
).difference(DateTime.utc(1899, 12, 30)).inDays;

final _datePattern = RegExp(
  r'^(\d{4})\s*[/\-.年]\s*(\d{1,2})\s*[/\-.月]\s*(\d{1,2})\s*日?$',
);

/// The date in [cell], which can be a real date or text.
///
/// Null if it isn't a date, for example "2026/2/30".
DateTime? parseDateCell(Object? cell) {
  if (cell is num) return DateTime(1899, 12, 30 + cell.floor());
  if (cell is! String) return null;

  final match = _datePattern.firstMatch(cell.trim());
  if (match == null) return null;
  final [year, month, day] = [
    for (var i = 1; i <= 3; i++) int.parse(match.group(i)!),
  ];
  final date = DateTime(year, month, day);
  // DateTime turns 2026/2/30 into March 2.
  return date.month == month && date.day == day ? date : null;
}

/// What people add to a number to make it easier to read.
final _amountDecoration = RegExp(r'[,¥￥\s]');

/// The amount in [cell], which can be a number or text such as "¥1,200".
///
/// Null if it isn't an amount.
int? parseAmountCell(Object? cell) {
  if (cell is num) return cell.round();
  if (cell is! String) return null;
  return num.tryParse(cell.replaceAll(_amountDecoration, ''))?.round();
}

/// The trimmed text in [cell]. Empty if the cell is blank.
String parseTextCell(Object? cell) {
  // JSON numbers may arrive as doubles; show 5.0 as 5.
  if (cell is double && cell == cell.roundToDouble() && cell.abs() < 1e15) {
    return cell.toInt().toString();
  }
  return cell?.toString().trim() ?? '';
}

/// The letters that Sheets shows for the 0-based [column].
///
/// These are A to Z, then AA, AB and so on.
String columnLetters(int column) {
  const letterCount = 26;
  final letter = String.fromCharCode(
    'A'.codeUnitAt(0) + column % letterCount,
  );
  return column < letterCount
      ? letter
      : '${columnLetters(column ~/ letterCount - 1)}$letter';
}
