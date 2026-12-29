import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'package:kakeibo/data/google_sheets_client.dart';
import 'package:kakeibo/data/item.dart';
import 'package:kakeibo/data/item_filter.dart';
import 'package:kakeibo/data/kakeibo_exception.dart';
import 'package:kakeibo/data/sheet_cells.dart';
import 'package:kakeibo/data/tag_colors.dart';

import 'fake_google.dart';

final _day1 = DateTime(2026, 12, 1);
final _day2 = DateTime(2026, 12, 2);
final _serial1 = dateToSerial(_day1);
final _serial2 = dateToSerial(_day2);

Item _lunch({int amount = -900, DateTime? date}) => Item(
  date: date ?? _day2,
  description: '昼食',
  category: '食費',
  subcategory: '外食',
  amount: amount,
  paymentMethod: '現金',
);

void main() {
  late FakeGoogle google;
  late FakeSpreadsheet file;
  late GoogleSheetsClient client;

  void useFile(FakeSpreadsheet spreadsheet) {
    file = spreadsheet;
    google = FakeGoogle()..files['id'] = file;
    client = GoogleSheetsClient(google.client);
  }

  Future<List<Item>> loadItems() async =>
      (await client.load('id')).repository.items;

  setUp(() {
    useFile(
      FakeSpreadsheet.withData(
        items: [
          [_serial1, 'スーパー', '食費', '食料品', -3000, 'カード'],
          [_serial2, '昼食', '食費', '外食', -900, '現金'],
        ],
      ),
    );
  });

  test('dates and serial numbers convert both ways', () {
    expect(dateToSerial(DateTime(1900, 1, 1)), 2);
    expect(dateToSerial(DateTime(2026, 1, 1)), 46023);
    expect(parseDateCell(46023), DateTime(2026));
    expect(parseDateCell('2026/1/2'), DateTime(2026, 1, 2));
    expect(parseDateCell('2026年1月2日'), DateTime(2026, 1, 2));
    expect(parseDateCell('2026/2/30'), isNull);
    expect(parseDateCell(''), isNull);
  });

  test('loads items, categories and payment methods', () async {
    final data = await client.load('id');

    expect(data.unreadableRowCount, 0);
    expect(data.repository.items, hasLength(2));
    expect(data.repository.items.last, _lunch());
    expect(data.repository.categories, {
      '食費': ['食料品', '外食'],
      '収入': ['給与'],
    });
    expect(data.repository.paymentMethods, ['現金', 'カード']);
  });

  test('copes with blank cells, blank rows and unreadable rows', () async {
    useFile(
      FakeSpreadsheet.withData(
        items: [
          ['2026/12/1', '', '', '', -100],
          [],
          ['不明', 'x', '食費', '', -100, '現金'],
        ],
      ),
    );

    final data = await client.load('id');
    expect(data.repository.items.single.paymentMethod, '');
    expect(data.unreadableRowCount, 1);
  });

  test('appends a row and formats its date and amount', () async {
    await client.addItem('id', _lunch(amount: -500));

    expect(file.items.body.last, [_serial2, '昼食', '食費', '外食', -500, '現金']);
    // All amounts, and the date and amount of the new row.
    expect(file.items.formattedCells, [(1, 4), (3, 0), (3, 4)]);
    expect(await loadItems(), hasLength(3));
  });

  test('uses the blank row of an empty table', () async {
    useFile(FakeSpreadsheet.withData());
    await client.addItem('id', _lunch());

    expect(file.items.body, hasLength(1));
    expect(await loadItems(), [_lunch()]);
  });

  test('edits only the matching row', () async {
    final item = (await loadItems()).last;
    await client.editItem('id', item, _lunch(amount: -950));

    expect(file.items.body.first[4], -3000);
    expect(file.items.body.last[4], -950);
  });

  test('finds a row that has moved since it was read', () async {
    final item = (await loadItems()).last;
    file.items.cells.insert(1, [_serial1, '新規', '食費', '外食', -1, '現金']);
    await client.deleteItem('id', item);

    expect([for (final row in file.items.body) row[1]], ['新規', 'スーパー']);
  });

  test('refuses to touch a row that has changed since it was read', () async {
    final item = (await loadItems()).last;
    file.items.cells[2][4] = -901;

    await expectLater(
      client.deleteItem('id', item),
      throwsA(isA<ItemConflictException>()),
    );
    expect(file.items.body, hasLength(2));
  });

  test('clears the only row instead of deleting it', () async {
    useFile(
      FakeSpreadsheet.withData(
        items: [
          [_serial2, '昼食', '食費', '外食', -900, '現金'],
        ],
      ),
    );
    await client.deleteItem('id', (await loadItems()).single);

    expect(file.items.body, hasLength(1));
    expect(await loadItems(), isEmpty);
  });

  test('renames a category in items too', () async {
    await client.renameCategory('id', '食費', '食べ物');

    expect((await client.load('id')).repository.categories.keys, [
      '食べ物',
      '収入',
    ]);
    expect((await loadItems()).map((item) => item.category).toSet(), {'食べ物'});
  });

  test('renames a subcategory only within its category', () async {
    file.categories.cells.add(['収入', '外食']);
    await client.renameSubcategory('id', '食費', '外食', 'レストラン');

    expect((await client.load('id')).repository.categories, {
      '食費': ['食料品', 'レストラン'],
      '収入': ['給与', '外食'],
    });
    expect((await loadItems()).last.subcategory, 'レストラン');
  });

  test('refuses a name that is taken', () async {
    await expectLater(
      client.renameCategory('id', '食費', '収入'),
      throwsA(isA<KakeiboException>()),
    );
    await expectLater(
      client.addSubcategory('id', '食費', '外食'),
      throwsA(isA<KakeiboException>()),
    );
  });

  test('a category survives without subcategories', () async {
    await client.deleteSubcategory('id', '収入', '給与');
    expect((await client.load('id')).repository.categories['収入'], isEmpty);

    await client.addSubcategory('id', '収入', '賞与');
    expect((await client.load('id')).repository.categories['収入'], ['賞与']);
    expect(file.categories.body, hasLength(3));
  });

  test('deleting a category keeps its items', () async {
    await client.deleteCategory('id', '食費');

    final repository = (await client.load('id')).repository;
    expect(repository.categories.keys, ['収入']);
    expect(repository.items, hasLength(2));
    expect(repository.namesOf(FilterField.category), ['収入', '食費']);
  });

  test('keeps the dropdowns in line with the other tables', () async {
    useFile(
      FakeSpreadsheet.withData(
        members: [
          ['花子'],
        ],
      ),
    );
    expect((await client.load('id')).isTidy, isTrue);
    expect(file.items.dropdowns, {
      '大項目': ['食費', '収入'],
      '小項目': ['食料品', '外食', '給与'],
      '支払方法': ['現金', 'カード'],
      '名前': ['花子'],
    });

    // Loading again has nothing to change.
    google.onBatchUpdate = () => fail('unexpected write');
    await client.load('id');
    google.onBatchUpdate = null;

    await client.renameCategory('id', '食費', '食べ物');
    await client.deletePaymentMethod('id', '現金');
    await client.deletePaymentMethod('id', 'カード');
    await client.load('id');
    expect(file.items.dropdowns['大項目'], ['食べ物', '収入']);
    expect(file.items.dropdowns, isNot(contains('支払方法')));
  });

  test('requests the values without waiting for the layout when loading '
      'again', () async {
    await client.load('id');
    file.items.cells.add([_serial2, 'パン', '食費', '食料品', -300, '現金']);
    google.requestedPaths.clear();

    expect(await loadItems(), hasLength(3));
    expect(google.requestedPaths, hasLength(2));
    expect(google.requestedPaths.first, endsWith('values:batchGet'));
  });

  test('loads even if the dropdowns cannot be updated', () async {
    google.onBatchUpdate = () => throw http.ClientException('lost');

    final data = await client.load('id');
    expect(data.isTidy, isFalse);
    expect(data.repository.items, hasLength(2));
  });

  test('creates an empty spreadsheet that can be used right away', () async {
    final (file: created, :hasSummary) = await client.createSpreadsheet(
      'かけいぼ2027',
    );
    expect(hasSummary, isTrue);
    expect(
      [
        for (final sheet in google.files[created.spreadsheetId]!.sheets.values)
          if (!sheet.isHidden) sheet.title,
      ],
      ['データ', '集計'],
    );
    final empty = (await client.load(created.spreadsheetId)).repository;
    expect(empty.categories, isEmpty);
    expect(empty.paymentMethods, isEmpty);
    expect(empty.supportsNamesAndColors, isTrue);

    await client.addCategory(created.spreadsheetId, '食費');
    await client.addSubcategory(created.spreadsheetId, '食費', '外食');
    await client.addPaymentMethod(created.spreadsheetId, '現金');
    await client.addItem(created.spreadsheetId, _lunch());

    final repository = (await client.load(created.spreadsheetId)).repository;
    expect(repository.items, [_lunch()]);
    expect(repository.categories, {
      '食費': ['外食'],
    });
  });

  test('renames a payment method in items and colors', () async {
    useFile(
      FakeSpreadsheet.withData(
        items: [
          [_serial1, 'スーパー', '食費', '食料品', -3000, 'カード', '花子'],
        ],
        members: [
          ['花子'],
        ],
        colors: [
          ['支払方法', '', 'カード', '#112233'],
        ],
      ),
    );
    await client.renamePaymentMethod('id', 'カード', 'VISA');

    final repository = (await client.load('id')).repository;
    expect(repository.paymentMethods, ['現金', 'VISA']);
    expect(repository.items.single.paymentMethod, 'VISA');
    expect(repository.colors, {paymentMethodKey('VISA'): 0x112233});
  });

  test('adds and deletes payment methods', () async {
    await client.addPaymentMethod('id', 'PayPay');
    await client.deletePaymentMethod('id', 'カード');

    final repository = (await client.load('id')).repository;
    expect(repository.paymentMethods, ['現金', 'PayPay']);
    expect(repository.items.first.paymentMethod, 'カード');
    await expectLater(
      client.addPaymentMethod('id', 'PayPay'),
      throwsA(isA<KakeiboException>()),
    );
  });

  test('keeps the items sorted by date', () async {
    // Dates stored as text have to be sorted in as well.
    file.items.cells.add(['2026/11/30', '電車', '食費', '外食', -200, '現金']);
    await client.addItem('id', _lunch(date: DateTime(2026, 11, 1)));

    final items = await loadItems();
    expect([for (final row in file.items.body) row[0]], [
      dateToSerial(DateTime(2026, 11, 1)),
      dateToSerial(DateTime(2026, 11, 30)),
      _serial1,
      _serial2,
    ]);
    expect(items.map((item) => item.rowIndex), [1, 2, 3, 4]);

    google.onBatchUpdate = () => fail('unexpected write');
    await client.load('id');
  });

  test('keeps the rows of a category together', () async {
    await client.addSubcategory('id', '食費', '菓子');
    await client.load('id');

    expect(file.categories.body, [
      ['食費', '食料品'],
      ['食費', '外食'],
      ['食費', '菓子'],
      ['収入', '給与'],
    ]);
  });

  test('reorders categories together with their subcategories', () async {
    file.categories.cells
      ..add([null, null])
      ..add(['食費', '菓子'])
      ..add(['新規', '']);
    await client.reorderCategories('id', ['収入', '食費']);

    expect(file.categories.body, [
      ['収入', '給与'],
      ['食費', '食料品'],
      ['食費', '外食'],
      ['食費', '菓子'],
      // Added by someone else in the meantime.
      ['新規', null],
      [null, null],
    ]);
  });

  test('reorders the items of a day and leaves the others alone', () async {
    file.items.cells.addAll([
      [_serial2, 'b', '食費', '外食', -1, '現金'],
      [_serial2, 'c', '食費', '外食', -2, '現金'],
    ]);
    final [_, lunch, b, c] = await loadItems();
    await client.reorderItems('id', [c, lunch, b]);

    expect([for (final row in file.items.body) row[1]], [
      'スーパー',
      'c',
      '昼食',
      'b',
    ]);

    // Without b, which might be hidden in the app.
    await client.reorderItems('id', [lunch, c]);
    expect([for (final item in await loadItems()) item.description], [
      'スーパー',
      '昼食',
      'c',
      'b',
    ]);
  });

  test('refuses to reorder items that have changed', () async {
    final items = await loadItems();
    file.items.cells[2][4] = -901;

    await expectLater(
      client.reorderItems('id', [items.last]),
      throwsA(isA<ItemConflictException>()),
    );
  });

  test('changes an item that has not been read back since it was '
      'added', () async {
    await client.addItem('id', _lunch());
    await client.editItem('id', _lunch(), _lunch(amount: -1));

    // The older one of the equal items stays the same.
    expect([for (final row in file.items.body) row[4]], [-3000, -900, -1]);
  });

  test('reorders subcategories only within their category', () async {
    file.categories.cells.add(['収入', '賞与']);
    await client.reorderSubcategories('id', '食費', ['外食', '食料品']);
    await client.reorderSubcategories('id', '収入', ['賞与', '給与']);

    expect((await client.load('id')).repository.categories, {
      '食費': ['外食', '食料品'],
      '収入': ['賞与', '給与'],
    });
  });

  test('reorders payment methods and their dropdown', () async {
    await client.reorderPaymentMethods('id', ['カード', '現金']);

    expect((await client.load('id')).repository.paymentMethods, ['カード', '現金']);
    expect(file.items.dropdowns['支払方法'], ['カード', '現金']);

    // The order is already right.
    google.onBatchUpdate = () => fail('unexpected write');
    await client.reorderPaymentMethods('id', ['カード', '現金']);
  });

  test('sets, changes and resets colors', () async {
    useFile(
      FakeSpreadsheet.withData(
        members: [
          ['花子'],
        ],
        // From when subcategories had colors of their own.
        colors: [
          ['小項目', '食費', '外食', '#0000FF'],
        ],
      ),
    );
    Future<Map<TagKey, int>> colors() async =>
        (await client.load('id')).repository.colors;
    expect(await colors(), isEmpty);

    await client.setColor('id', categoryKey('食費'), 0x00FF00);
    await client.setColor('id', memberKey('花子'), 0x0000FF);
    await client.setColor('id', categoryKey('食費'), 0xFF0000);
    expect(await colors(), {
      categoryKey('食費'): 0xFF0000,
      memberKey('花子'): 0x0000FF,
    });

    await client.renameCategory('id', '食費', '食べ物');
    await client.renameMember('id', '花子', 'はなこ');
    expect(await colors(), {
      categoryKey('食べ物'): 0xFF0000,
      memberKey('はなこ'): 0x0000FF,
    });

    await client.resetColor('id', categoryKey('食べ物'));
    expect(await colors(), {memberKey('はなこ'): 0x0000FF});
    await client.deleteMember('id', 'はなこ');
    expect(await colors(), isEmpty);
  });

  test('prepares an older spreadsheet for names and colors', () async {
    // Something the user keeps beside the table.
    file.items.cells[1].add('メモ');
    expect(
      (await client.load('id')).repository.supportsNamesAndColors,
      isFalse,
    );

    await client.addNamesAndColors('id');
    await client.addMember('id', '太郎');
    await client.addItem(
      'id',
      Item(
        date: _day2,
        description: 'パン',
        category: '食費',
        subcategory: '食料品',
        amount: -300,
        paymentMethod: '現金',
        payer: '太郎',
      ),
    );

    final repository = (await client.load('id')).repository;
    expect(repository.supportsNamesAndColors, isTrue);
    expect(repository.members, ['太郎']);
    expect(repository.items.map((item) => item.payer), ['', '', '太郎']);
    expect(file.items.cells[1].last, 'メモ');
    expect(file.table('members').isHidden, isTrue);
    expect(file.table('colors').isHidden, isTrue);
    expect(file.categories.isHidden, isFalse);

    // Nothing is left to do the second time.
    await client.load('id');
    google.onBatchUpdate = () => fail('unexpected write');
    await client.addNamesAndColors('id');
  });

  test('adds a memo column when the first memo is saved', () async {
    // Something the user keeps beside the table.
    file.items.cells[1].add('自分用');
    Item lunchWithMemo(String memo) => Item(
      date: _day2,
      description: '昼食',
      category: '食費',
      subcategory: '外食',
      amount: -900,
      paymentMethod: '現金',
      memo: memo,
    );
    await client.editItem('id', _lunch(), lunchWithMemo('同僚と'));

    expect(file.items.columns.last, 'メモ');
    expect(file.items.cells[1].last, '自分用');
    expect((await loadItems()).map((item) => item.memo), ['', '同僚と']);

    await client.addItem('id', lunchWithMemo('一人で'));
    await client.editItem('id', lunchWithMemo('同僚と'), _lunch());
    expect((await loadItems()).map((item) => item.memo), ['', '', '一人で']);
    expect(file.items.columns.where((name) => name == 'メモ'), hasLength(1));
  });

  test('adds no memo column without a memo', () async {
    await client.addItem('id', _lunch());

    expect(file.items.columns, isNot(contains('メモ')));
  });

  test('renames a person in items too', () async {
    useFile(
      FakeSpreadsheet.withData(
        items: [
          [_serial1, 'スーパー', '食費', '食料品', -3000, 'カード', '花子'],
          [_serial2, '昼食', '食費', '外食', -900, '現金', '太郎'],
        ],
        members: [
          ['花子'],
          ['太郎'],
        ],
      ),
    );
    await client.renameMember('id', '花子', 'はなこ');

    final repository = (await client.load('id')).repository;
    expect(repository.members, ['はなこ', '太郎']);
    expect(repository.items.map((item) => item.payer), ['はなこ', '太郎']);
  });

  test('new spreadsheets summarize the right columns', () async {
    final created = await client.createSpreadsheet('かけいぼ2027');
    final sheets = google.files[created.file.spreadsheetId]!.sheets.values;
    FakeSheet sheetCalled(String title) =>
        sheets.singleWhere((sheet) => sheet.title == title);
    final sourceCells = sheetCalled('集計用データ').cells;
    final columns = sourceCells.first;
    final pivotTable = sheetCalled('集計').pivotTable!;
    List<Object?> sourcesOf(String part) => [
      for (final group in pivotTable[part] as List)
        columns[(group as Map)['sourceColumnOffset'] as int],
    ];

    expect(sourcesOf('rows'), ['大項目順', '大項目', '小項目順', '小項目']);
    expect(sourcesOf('columns'), ['年月', '名前']);
    expect(sourcesOf('values'), ['金額']);
    expect(pivotTable['source'], isNot(contains('endRowIndex')));

    expect(sourceCells[1], hasLength(columns.length));
    expect(
      sourceCells[1].last,
      "=IFERROR(FILTER('データ'!E:E,ISNUMBER('データ'!A:A)))",
    );
  });

  test('a new spreadsheet is usable without its summary', () async {
    var writeCount = 0;
    google.onBatchUpdate = () {
      if (++writeCount == 2) throw http.ClientException('lost');
    };

    final created = await client.createSpreadsheet('かけいぼ2027');
    expect(created.hasSummary, isFalse);
    expect(
      (await client.load(created.file.spreadsheetId)).repository.items,
      isEmpty,
    );
  });

  test('reports a lost connection during a write as unconfirmed', () async {
    google.onBatchUpdate = () => throw http.ClientException('lost');

    await expectLater(
      client.addItem('id', _lunch()),
      throwsA(isA<UnconfirmedWriteException>()),
    );
  });

  test('explains which table is missing', () async {
    file.categories.tableName = 'other';

    await expectLater(
      client.load('id'),
      throwsA(
        isA<KakeiboException>().having(
          (e) => e.message,
          'message',
          contains('categories'),
        ),
      ),
    );
  });
}
