import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:kakeibo/data/auth_service.dart';
import 'package:kakeibo/data/device_settings.dart';

/// Enough of the Drive and Sheets APIs, in memory, to run the app against.
///
/// Each table is on a sheet of its own, with the header in row 0.
class FakeGoogle {
  final files = <String, FakeSpreadsheet>{};
  final requestedPaths = <String>[];

  /// Called before each batch update. Can change data or throw.
  void Function()? onBatchUpdate;

  /// Whether to reject all requests because the user has to sign in again.
  bool isSessionExpired = false;

  /// Whether all requests fail because there is no connection.
  bool isOffline = false;

  /// Holds back all batch updates until it completes.
  Future<void>? writeDelay;

  late final http.Client client = MockClient(_handle);

  Future<http.Response> _handle(http.Request request) async {
    final path = request.url.path;
    requestedPaths.add(path);
    if (isOffline) throw http.ClientException('offline');
    if (isSessionExpired) {
      return _json({
        'error': {'code': 401, 'message': 'expired'},
      }, status: 401);
    }

    if (path.endsWith('/drive/v3/files')) {
      return _json({
        'files': [
          for (final MapEntry(key: id, value: file) in files.entries)
            {'id': id, 'name': file.title},
        ],
      });
    }

    final segments = request.url.pathSegments;
    final position = segments.indexOf('spreadsheets');
    if (position == segments.length - 1) {
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      final id = 'created-${files.length}';
      files[id] = FakeSpreadsheet.fromCreateRequest(body);
      return _json({'spreadsheetId': id});
    }

    final last = segments.last;
    if (last.endsWith(':batchUpdate')) {
      final id = last.substring(0, last.indexOf(':'));
      if (writeDelay case final delay?) await delay;
      onBatchUpdate?.call();
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      files[id]!.apply(body['requests'] as List);
      return _json({'spreadsheetId': id});
    }

    final file = files[segments[position + 1]]!;
    if (last.endsWith(':batchGet')) {
      return _json({
        'valueRanges': [
          for (final range in request.url.queryParametersAll['ranges']!)
            {'values': file.read(range)},
        ],
      });
    }
    return _json(file.toJson());
  }

  static http.Response _json(Object body, {int status = 200}) =>
      http.Response.bytes(
        utf8.encode(jsonEncode(body)),
        status,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
}

class FakeSpreadsheet {
  final String title;
  final Map<int, FakeSheet> sheets;

  FakeSpreadsheet(this.title, this.sheets);

  /// A spreadsheet with the given body rows, columns in the app's own order.
  /// Has no names and colors unless [members] is given.
  factory FakeSpreadsheet.withData({
    String title = 'かけいぼ',
    List<List<Object?>> items = const [],
    List<List<Object?>> categories = const [
      ['食費', '食料品'],
      ['食費', '外食'],
      ['収入', '給与'],
    ],
    List<List<Object?>> paymentMethods = const [
      ['現金'],
      ['カード'],
    ],
    List<List<Object?>>? members,
    List<List<Object?>> colors = const [],
  }) => FakeSpreadsheet(title, {
    0: FakeSheet('データ')
      ..setTable('data', [
        '日付',
        '内容',
        '大項目',
        '小項目',
        '金額',
        '支払方法',
        if (members != null) '名前',
      ], items),
    1: FakeSheet('カテゴリ')
      ..setTable('categories', const ['大項目', '小項目'], categories),
    2: FakeSheet('支払方法')
      ..setTable('paymentmethods', const ['支払方法'], paymentMethods),
    if (members != null) ...{
      3: FakeSheet('名前')..setTable('members', const ['名前'], members),
      4: FakeSheet('色')
        ..setTable('colors', const ['種類', '大項目', '名前', '色'], colors),
    },
  });

  factory FakeSpreadsheet.fromCreateRequest(Map<String, dynamic> json) =>
      FakeSpreadsheet((json['properties'] as Map)['title'] as String, {
        for (final sheet in json['sheets'] as List)
          (sheet as Map)['properties']['sheetId'] as int: FakeSheet(
            sheet['properties']['title'] as String,
            isHidden: sheet['properties']['hidden'] == true,
          ),
      });

  FakeSheet get items => sheets[0]!;
  FakeSheet get categories => sheets[1]!;
  FakeSheet get paymentMethods => sheets[2]!;

  FakeSheet table(String name) =>
      sheets.values.singleWhere((sheet) => sheet.tableName == name);

  Map<String, Object?> toJson() => {
    'sheets': [
      for (final MapEntry(key: id, value: sheet) in sheets.entries)
        sheet.toJson(id),
    ],
  };

  List<List<Object?>> read(String range) {
    final match = RegExp(r"^'(.+)'!A1:[A-Z]+$").firstMatch(range)!;
    final sheet = sheets.values.singleWhere((s) => s.title == match.group(1));
    final rows = [
      for (final row in sheet.cells)
        _trim(row, (cell) => cell == null || cell == ''),
    ];
    return _trim(rows, (row) => row.isEmpty);
  }

  /// Like the real API, leaves out blank values at the end.
  static List<T> _trim<T>(List<T> list, bool Function(T) isBlank) {
    var end = list.length;
    while (end > 0 && isBlank(list[end - 1])) {
      end--;
    }
    return list.sublist(0, end);
  }

  void apply(List<dynamic> requests) {
    for (final request in requests.cast<Map<String, dynamic>>()) {
      final MapEntry(key: type, value: body) = request.entries.single;
      body as Map<String, dynamic>;
      switch (type) {
        case 'updateCells':
          _updateCells(body);
        case 'appendCells':
          final sheet = sheets[body['sheetId'] as int]!;
          for (final row in body['rows'] as List) {
            sheet.cells.add([
              for (final cell in (row as Map)['values'] as List) _value(cell),
            ]);
          }
        case 'deleteRange':
          final range = body['range'] as Map<String, dynamic>;
          sheets[range['sheetId'] as int]!.cells.removeRange(
            range['startRowIndex'] as int,
            range['endRowIndex'] as int,
          );
        case 'addTable':
          final table = body['table'] as Map<String, dynamic>;
          final range = table['range'] as Map<String, dynamic>;
          final sheet = sheets[range['sheetId'] as int]!;
          sheet.tableName = table['name'] as String;
          sheet.columns = [
            for (final column in table['columnProperties'] as List)
              (column as Map)['columnName'] as String,
          ];
          while (sheet.cells.length < (range['endRowIndex'] as int)) {
            sheet.cells.add(List.filled(sheet.columns.length, null));
          }
        case 'addSheet':
          final properties = body['properties'] as Map<String, dynamic>;
          final id = properties['sheetId'] as int;
          if (sheets.containsKey(id)) throw StateError('Duplicate sheet ID');
          sheets[id] = FakeSheet(
            properties['title'] as String,
            isHidden: properties['hidden'] == true,
          );
        case 'sortRange':
          _sortRange(body);
        case 'insertDimension':
          final range = body['range'] as Map<String, dynamic>;
          final cells = sheets[range['sheetId'] as int]!.cells;
          final column = range['startIndex'] as int;
          for (final (i, row) in cells.indexed) {
            if (row.length > column) {
              cells[i] = [...row]..insert(column, null);
            }
          }
        case 'updateDimensionProperties':
          break; // Only changes how the sheet looks.
        case 'updateTable':
          final table = body['table'] as Map<String, dynamic>;
          if (body['fields'] == 'columnProperties') {
            final id = int.parse((table['tableId'] as String).split('-').last);
            sheets[id]!.setDropdowns(table['columnProperties'] as List);
            break;
          }
          final range = table['range'] as Map<String, dynamic>;
          final sheet = sheets[range['sheetId'] as int]!;
          sheet.columns = [
            for (final name in sheet.cells.first.take(
              range['endColumnIndex'] as int,
            ))
              name as String,
          ];
        case 'repeatCell':
          final range = body['range'] as Map<String, dynamic>;
          final sheet = sheets[range['sheetId'] as int]!;
          sheet.formattedCells.add((
            range['startRowIndex'] as int,
            range['startColumnIndex'] as int,
          ));
        default:
          throw UnsupportedError(type);
      }
    }
  }

  /// Sorts numbers before text before blank cells, keeping the order of equals.
  void _sortRange(Map<String, dynamic> body) {
    final range = body['range'] as Map<String, dynamic>;
    final cells = sheets[range['sheetId'] as int]!.cells;
    final start = range['startRowIndex'] as int;
    final end = range['endRowIndex'] as int;
    final spec = (body['sortSpecs'] as List).single as Map;
    final column = spec['dimensionIndex'] as int;
    Object? valueOf(List<Object?> row) =>
        column < row.length ? row[column] : null;

    final numbers = <(int, List<Object?>)>[];
    final texts = <List<Object?>>[];
    final blanks = <List<Object?>>[];
    for (final (i, row) in cells.sublist(start, end).indexed) {
      switch (valueOf(row)) {
        case null || '':
          blanks.add(row);
        case num _:
          numbers.add((i, row));
        default:
          texts.add(row);
      }
    }
    numbers.sort((a, b) {
      final byValue = (valueOf(a.$2)! as num).compareTo(valueOf(b.$2)! as num);
      return byValue != 0 ? byValue : a.$1.compareTo(b.$1);
    });
    cells.replaceRange(start, end, [
      for (final (_, row) in numbers) row,
      ...texts,
      ...blanks,
    ]);
  }

  void _updateCells(Map<String, dynamic> body) {
    if (body['range'] case final Map<String, dynamic> range) {
      final cells = sheets[range['sheetId'] as int]!.cells;
      for (
        var row = range['startRowIndex'] as int;
        row < (range['endRowIndex'] as int);
        row++
      ) {
        cells[row] = List.filled(cells[row].length, null);
      }
      for (final (i, row) in ((body['rows'] as List?) ?? const []).indexed) {
        cells[(range['startRowIndex'] as int) + i] = [
          for (final cell in (row as Map)['values'] as List) _value(cell),
        ];
      }
      return;
    }
    final start = body['start'] as Map<String, dynamic>;
    if (body['fields'] == 'pivotTable') {
      final row = (body['rows'] as List).single as Map;
      final cell = (row['values'] as List).single as Map;
      sheets[start['sheetId'] as int]!.pivotTable =
          cell['pivotTable'] as Map<String, dynamic>;
      return;
    }
    final cells = sheets[start['sheetId'] as int]!.cells;
    for (final (i, row) in (body['rows'] as List).indexed) {
      final rowIndex = (start['rowIndex'] as int) + i;
      while (cells.length <= rowIndex) {
        cells.add([]);
      }
      final newRow = [...cells[rowIndex]];
      for (final (j, cell) in ((row as Map)['values'] as List).indexed) {
        final column = (start['columnIndex'] as int) + j;
        while (newRow.length <= column) {
          newRow.add(null);
        }
        newRow[column] = _value(cell);
      }
      cells[rowIndex] = newRow;
    }
  }

  static Object? _value(dynamic cell) {
    final value = (cell as Map)['userEnteredValue'] as Map?;
    final number = value?['numberValue'] as num?;
    return number?.toInt() ?? value?['stringValue'] ?? value?['formulaValue'];
  }
}

class FakeSheet {
  final String title;
  final bool isHidden;
  final List<List<Object?>> cells = [];
  final formattedCells = <(int row, int column)>[];
  String? tableName;

  /// The definition of the pivot table in the first cell.
  Map<String, dynamic>? pivotTable;
  List<String> columns = [];

  /// The options of the columns that are dropdowns.
  final dropdowns = <String, List<String>>{};

  FakeSheet(this.title, {this.isHidden = false});

  void setTable(String name, List<String> columns, List<List<Object?>> rows) {
    tableName = name;
    this.columns = columns;
    cells
      ..add([...columns])
      ..addAll([
        for (final row in rows) [...row],
      ]);
    if (rows.isEmpty) cells.add(List.filled(columns.length, null));
  }

  void setDropdowns(List<dynamic> columnProperties) {
    if (columnProperties.length != columns.length) {
      throw StateError('Column properties must cover the whole table');
    }
    dropdowns.clear();
    for (final column in columnProperties.cast<Map<String, dynamic>>()) {
      if (column['columnType'] != 'DROPDOWN') continue;
      final rule = column['dataValidationRule'] as Map;
      dropdowns[column['columnName'] as String] = [
        for (final value in (rule['condition'] as Map)['values'] as List)
          (value as Map)['userEnteredValue'] as String,
      ];
    }
  }

  List<List<Object?>> get body => cells.sublist(1);

  Map<String, Object?> toJson(int id) => {
    'properties': {
      'sheetId': id,
      'title': title,
      'gridProperties': {'columnCount': 26},
    },
    if (tableName != null)
      'tables': [
        {
          'name': tableName,
          'tableId': 'table-$id',
          'range': {
            'sheetId': id,
            'startRowIndex': 0,
            'endRowIndex': cells.length,
            'startColumnIndex': 0,
            'endColumnIndex': columns.length,
          },
          'columnProperties': [
            for (final (index, name) in columns.indexed)
              {
                'columnIndex': index,
                'columnName': name,
                if (dropdowns[name] case final options?) ...{
                  'columnType': 'DROPDOWN',
                  'dataValidationRule': {
                    'condition': {
                      'type': 'ONE_OF_LIST',
                      'values': [
                        for (final option in options)
                          {'userEnteredValue': option},
                      ],
                    },
                  },
                },
              },
          ],
        },
      ],
  };
}

class FakeDeviceSettings implements DeviceSettings {
  String? myName;

  FakeDeviceSettings({this.myName});

  @override
  Future<String?> loadMyName() async => myName;

  @override
  Future<void> saveMyName(String name) async => myName = name;
}

class FakeAuthService implements AuthService {
  final FakeGoogle google;
  bool isSignedIn;

  FakeAuthService(this.google, {this.isSignedIn = true});

  AuthSession get _session =>
      AuthSession(email: 'user@example.com', client: google.client);

  @override
  Future<AuthSession?> restore() async => isSignedIn ? _session : null;

  @override
  Future<AuthSession?> signIn() async {
    isSignedIn = true;
    return _session;
  }

  @override
  Future<void> signOut() async => isSignedIn = false;
}
