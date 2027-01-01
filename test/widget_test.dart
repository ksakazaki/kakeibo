import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:intl/date_symbol_data_local.dart';

import 'package:kakeibo/app.dart';
import 'package:kakeibo/data/sheet_cells.dart';
import 'package:kakeibo/state/kakeibo_controller.dart';
import 'package:kakeibo/ui/core/member_icon.dart';
import 'package:kakeibo/ui/core/tag.dart';

import 'fake_google.dart';

void main() {
  late FakeGoogle google;
  late FakeSpreadsheet file;

  setUpAll(() => initializeDateFormatting('ja'));

  setUp(() {
    file = FakeSpreadsheet.withData(
      items: [
        [dateToSerial(DateTime(2026, 11, 5)), '昼食', '食費', '外食', -900, '現金'],
        [dateToSerial(DateTime(2026, 12, 5)), '給料', '収入', '給与', 5000, ''],
      ],
    );
    google = FakeGoogle()..files['id'] = file;
  });

  Future<void> openApp(
    WidgetTester tester, {
    bool isSignedIn = true,
    String? myName,
  }) async {
    final controller = KakeiboController(
      FakeAuthService(google, isSignedIn: isSignedIn),
      FakeDeviceSettings(myName: myName),
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(KakeiboApp(controller: controller));
    controller.start();
    await tester.pumpAndSettle();
  }

  Finder fieldWithHint(String hint) => find.byWidgetPredicate(
    (widget) => widget is TextField && widget.decoration?.hintText == hint,
  );

  /// The color in which [text] is drawn, including what it inherits.
  Color? textColorOf(WidgetTester tester, String text) => tester
      .widget<RichText>(
        find.descendant(of: find.text(text), matching: find.byType(RichText)),
      )
      .text
      .style
      ?.color;

  bool isChosen(WidgetTester tester, String label) => tester
      .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, label))
      .selected;

  testWidgets('signs in and shows the latest month', (tester) async {
    await openApp(tester, isSignedIn: false);
    await tester.tap(find.text('Googleでログイン'));
    await tester.pumpAndSettle();

    expect(find.text('2026年12月'), findsOneWidget);
    expect(find.text('給料'), findsOneWidget);
    expect(textColorOf(tester, '+5,000'), textColorOf(tester, '給料'));
    expect(find.text('昼食'), findsNothing);
  });

  testWidgets('fills in a past item except for the amount', (tester) async {
    await openApp(tester);
    await tester.tap(find.byTooltip('追加'));
    await tester.pumpAndSettle();
    await tester.enterText(fieldWithHint('内容'), '昼食');
    await tester.pumpAndSettle();
    expect(find.text('900'), findsNothing);
    await tester.tap(find.widgetWithText(ListTile, '外食'));
    await tester.pumpAndSettle();

    expect(isChosen(tester, '食費'), isTrue);
    expect(isChosen(tester, '外食'), isTrue);
    expect(isChosen(tester, '現金'), isTrue);
    expect(
      tester.widget<TextField>(fieldWithHint('金額')).controller!.text,
      isEmpty,
    );

    await tester.enterText(fieldWithHint('金額'), '1200');
    await tester.tap(find.byTooltip('保存'));
    await tester.pumpAndSettle();

    final now = DateTime.now();
    expect(file.items.body.last.take(6), [
      dateToSerial(now),
      '昼食',
      '食費',
      '外食',
      -1200,
      '現金',
    ]);
    expect(find.byTooltip('保存'), findsNothing);
  });

  testWidgets('asks who uses the device and keeps that name when a past item '
      'is picked', (tester) async {
    google.files['id'] = file = FakeSpreadsheet.withData(
      items: [
        [
          dateToSerial(DateTime(2026, 12, 5)),
          '昼食',
          '食費',
          '外食',
          -900,
          '現金',
          '花子',
        ],
      ],
      members: [
        ['花子'],
        ['太郎'],
      ],
    );
    await openApp(tester);
    await tester.tap(find.byTooltip('追加'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(SimpleDialogOption, '太郎'));
    await tester.pumpAndSettle();
    await tester.enterText(fieldWithHint('内容'), '昼食');
    await tester.pumpAndSettle();
    expect(find.text('900'), findsNothing);
    await tester.tap(find.widgetWithText(ListTile, '外食'));
    await tester.pumpAndSettle();
    await tester.enterText(fieldWithHint('金額'), '700');
    await tester.tap(find.byTooltip('保存'));
    await tester.pumpAndSettle();

    expect(file.items.body.last[6], '太郎');
  });

  testWidgets('shows items in the color of their category, with an icon '
      'for the person', (
    tester,
  ) async {
    google.files['id'] = FakeSpreadsheet.withData(
      items: [
        [
          dateToSerial(DateTime(2026, 12, 5)),
          '昼食',
          '食費',
          '外食',
          -900,
          '現金',
          '花子',
        ],
      ],
      members: [
        ['花子', '#1E88E5'],
      ],
      categories: [
        ['食費', '外食', '#E53935'],
      ],
    );
    await openApp(tester);

    final card = tester.widget<Card>(find.widgetWithText(Card, '昼食'));
    expect(card.color, const Color(0xFFE53935));
    expect(
      find.descendant(of: find.byType(Card), matching: find.text('花子')),
      findsNothing,
    );
    expect(
      tester.widget<MemberIcon>(find.widgetWithText(MemberIcon, '花')).color,
      const Color(0xFF1E88E5),
    );
    expect(
      tester.widget<Tag>(find.widgetWithText(Tag, '外食')).color,
      const Color(0xFFE53935),
    );
    expect(find.widgetWithText(Tag, '現金'), findsOneWidget);
    expect(textColorOf(tester, '900'), Colors.white);
    expect(textColorOf(tester, '昼食'), Colors.white);
  });

  testWidgets('summarizes a month by category and member', (tester) async {
    List<Object?> row(int month, String category, int amount, String payer) => [
      dateToSerial(DateTime(2026, month, 5)),
      '',
      category,
      '',
      amount,
      '現金',
      payer,
    ];
    google.files['id'] = FakeSpreadsheet.withData(
      items: [
        row(11, '食費', -111, '花子'),
        row(12, '食費', -1000, '花子'),
        row(12, '食費', -200, '太郎'),
        row(12, '収入', 5000, '太郎'),
      ],
      members: [
        ['花子'],
        ['太郎'],
      ],
    );
    await openApp(tester);
    expect(find.text('収支 3,800'), findsOneWidget);
    await tester.tap(find.text('2026年12月'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('12月の集計'));
    await tester.pumpAndSettle();

    final table = tester.widget<Table>(find.byType(Table));
    List<String> amountsOf(int row) => [
      // The first row has the headings, and the first cell the name.
      for (final cell in table.children[row + 1].children.skip(1))
        ((cell as Padding).child! as Text).data!,
    ];
    expect(amountsOf(0), ['-1,000', '-200', '-1,200']); // 食費
    expect(amountsOf(1), ['', '5,000', '5,000']); // 収入 (category)
    expect(amountsOf(2), ['0', '5,000', '5,000']); // Income
    expect(amountsOf(3), ['-1,000', '-200', '-1,200']); // Expenses
    expect(amountsOf(4), ['-1,000', '4,800', '3,800']); // Balance

    // The months stay within reach.
    await tester.tap(find.widgetWithText(Tab, '11'));
    await tester.pumpAndSettle();
    expect(find.text('11月の集計'), findsOneWidget);
    expect(find.text('-111'), findsWidgets);
  });

  testWidgets('pulls the summary up, and closes it with the back button', (
    tester,
  ) async {
    await openApp(tester);
    final title = find.text('12月の集計');
    final collapsedTop = tester.getTopLeft(title).dy;

    await tester.drag(title, const Offset(0, -400));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(title).dy, lessThan(collapsedTop - 300));

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(title).dy, collapsedTop);
  });

  testWidgets('reads the sheet again from the menu', (tester) async {
    await openApp(tester);
    file.items.cells.last[1] = '賞与';
    await tester.tap(find.byIcon(Icons.menu));
    await tester.pumpAndSettle();
    await tester.tap(find.text('更新'));
    await tester.pumpAndSettle();

    expect(find.text('賞与'), findsOneWidget);
    expect(find.text('給料'), findsNothing);
  });

  testWidgets('shows changes by others while it is open', (tester) async {
    await openApp(tester);
    file.items.cells.last[1] = '賞与';
    await tester.pump(const Duration(seconds: 31));
    await tester.pumpAndSettle();
    expect(find.text('賞与'), findsOneWidget);

    // A lost connection doesn't interrupt the user.
    google.isOffline = true;
    await tester.pump(const Duration(seconds: 31));
    await tester.pumpAndSettle();
    expect(find.text('賞与'), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('hides the items of a payment method from the menu', (
    tester,
  ) async {
    await openApp(tester);
    await tester.tap(find.text('2026年12月'));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.menu));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(CheckboxListTile, '現金'), findsNothing);

    await tester.tap(find.text('支払方法'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.widgetWithText(CheckboxListTile, '現金'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(CheckboxListTile, '現金'));
    await tester.pumpAndSettle();

    // Only the item of November was paid in cash.
    expect(find.text('1件を非表示'), findsOneWidget);
    expect(find.widgetWithText(Tab, '11'), findsNothing);
    expect(find.widgetWithText(Tab, '12'), findsOneWidget);
  });

  testWidgets('reorders payment methods by dragging', (tester) async {
    await openApp(tester);
    await tester.tap(find.byIcon(Icons.menu));
    await tester.pumpAndSettle();
    await tester.tap(find.text('支払方法'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('支払方法の編集'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('支払方法の編集'));
    await tester.pumpAndSettle();

    final handle = find.byIcon(Icons.drag_handle).first;
    final gesture = await tester.startGesture(tester.getCenter(handle));
    await tester.pump(const Duration(milliseconds: 100));
    for (var i = 0; i < 10; i++) {
      await gesture.moveBy(const Offset(0, 10));
      await tester.pump(const Duration(milliseconds: 50));
    }
    await gesture.up();
    await tester.pumpAndSettle();

    expect([for (final row in file.paymentMethods.body) row.first], [
      'カード',
      '現金',
    ]);
  });

  testWidgets('sets a tag color', (tester) async {
    await openApp(tester);
    await tester.tap(find.byIcon(Icons.menu));
    await tester.pumpAndSettle();
    await tester.tap(find.text('支払方法'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('支払方法の編集'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('支払方法の編集'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('カード'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('色を変更'));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('#E95145'));
    await tester.pumpAndSettle();

    expect(file.paymentMethods.body.last, ['カード', '#E95145']);
  });

  testWidgets('fills in the amount of a recurring payment', (tester) async {
    file.items.cells.add([
      dateToSerial(DateTime(2026, 12, 6)),
      '昼食',
      '食費',
      '外食',
      -900,
      '現金',
    ]);
    await openApp(tester);
    await tester.tap(find.byTooltip('追加'));
    await tester.pumpAndSettle();
    await tester.enterText(fieldWithHint('内容'), '昼食');
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ListTile, '900'));
    await tester.pumpAndSettle();

    expect(
      tester.widget<TextField>(fieldWithHint('金額')).controller!.text,
      '900',
    );
  });

  testWidgets('saves a memo and shows it below the item', (tester) async {
    await openApp(tester);
    await tester.tap(find.text('給料'));
    await tester.pumpAndSettle();
    await tester.enterText(fieldWithHint('メモ'), '賞与を含む');
    await tester.tap(find.byTooltip('保存'));
    await tester.pumpAndSettle();

    expect(file.items.body.last.last, '賞与を含む');
    expect(
      tester.getTopLeft(find.text('賞与を含む')).dy,
      greaterThanOrEqualTo(tester.getBottomLeft(find.text('給料')).dy),
    );
  });

  testWidgets('calculates an amount', (tester) async {
    await openApp(tester);
    await tester.tap(find.text('給料'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextButton, '='), findsNothing);
    await tester.tap(fieldWithHint('金額'));
    await tester.pumpAndSettle();

    Future<void> press(List<String> keys) async {
      for (final key in keys) {
        await tester.tap(find.widgetWithText(TextButton, key));
        await tester.pump();
      }
    }

    String amountText() =>
        tester.widget<TextField>(fieldWithHint('金額')).controller!.text;

    await press(['C', '1', '2', '00', '5']);
    await tester.tap(find.bySemanticsLabel('1文字削除'));
    await press(['×', '3']);
    expect(amountText(), '1,200×3');
    await press(['=']);
    expect(amountText(), '3,600');

    // Saving works without pressing = first.
    await press(['+', '4', '00']);
    await tester.tap(find.byTooltip('保存'));
    await tester.pumpAndSettle();
    expect(file.items.body.last[4], 4000);
  });

  testWidgets('adds several items in a row', (tester) async {
    await openApp(tester);
    await tester.tap(find.byTooltip('追加'));
    await tester.pumpAndSettle();

    bool isDescriptionFocused() =>
        tester.widget<TextField>(fieldWithHint('内容')).focusNode!.hasFocus;
    expect(isDescriptionFocused(), isTrue);

    for (final (name, amount) in [('パン', '300'), ('牛乳', '200')]) {
      await tester.enterText(fieldWithHint('内容'), name);
      await tester.enterText(fieldWithHint('金額'), amount);
      await tester.ensureVisible(find.widgetWithText(ChoiceChip, '食費'));
      await tester.tap(find.widgetWithText(ChoiceChip, '食費'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('続けて追加'));
      await tester.pumpAndSettle();

      expect(isDescriptionFocused(), isTrue);
      expect(
        tester.widget<TextField>(fieldWithHint('金額')).controller!.text,
        isEmpty,
      );
      expect(isChosen(tester, '食費'), isFalse);
    }

    expect(
      [for (final row in file.items.body.skip(2)) (row[1], row[4])],
      [('パン', -300), ('牛乳', -200)],
    );
  });

  testWidgets('lists only spreadsheets with a data table', (tester) async {
    google.files
      ..clear()
      ..['other'] = FakeSpreadsheet('かけいぼメモ', {0: FakeSheet('メモ')})
      ..['id'] = file;
    await openApp(tester);
    expect(find.text('給料'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.menu));
    await tester.pumpAndSettle();
    expect(find.text('かけいぼ'), findsOneWidget);
    expect(find.text('かけいぼメモ'), findsNothing);
  });

  /// Holds the item [text] until it can be moved, and drags it by [offset].
  Future<void> holdAndDrag(
    WidgetTester tester,
    String text,
    Offset offset,
  ) async {
    final gesture = await tester.startGesture(
      tester.getCenter(find.text(text)),
    );
    await tester.pump(const Duration(seconds: 1));
    for (var i = 0; i < 10; i++) {
      await gesture.moveBy(offset / 10);
      await tester.pump(const Duration(milliseconds: 50));
    }
    await gesture.up();
    await tester.pumpAndSettle();
  }

  List<Object?> descriptions() => [for (final row in file.items.body) row[1]];

  testWidgets('reorders the items of a day by holding and dragging', (
    tester,
  ) async {
    for (final name in ['昇給', '返金']) {
      file.items.cells.add([
        dateToSerial(DateTime(2026, 12, 5)),
        name,
        '収入',
        '給与',
        100,
        '',
      ]);
    }
    await openApp(tester);
    await holdAndDrag(tester, '給料', const Offset(0, 300));

    expect(descriptions(), ['昼食', '昇給', '返金', '給料']);
    expect(
      tester.getTopLeft(find.text('給料')).dy,
      greaterThan(tester.getTopLeft(find.text('返金')).dy),
    );
  });

  testWidgets('shows and hides the months by tapping the year', (tester) async {
    await openApp(tester);
    expect(find.byType(Tab), findsNothing);

    await tester.tap(find.text('2026年12月'));
    await tester.pumpAndSettle();
    expect(find.byType(Tab), findsNWidgets(2));

    await tester.tap(find.text('2026年'));
    await tester.pumpAndSettle();
    expect(find.byType(Tab), findsNothing);
  });

  testWidgets('shows a change before the sheet has it', (tester) async {
    await openApp(tester);
    final delay = Completer<void>();
    google.writeDelay = delay.future;
    await tester.tap(find.text('給料'));
    await tester.pumpAndSettle();
    await tester.enterText(fieldWithHint('金額'), '6000');
    await tester.tap(find.byTooltip('保存'));
    // The progress bar keeps moving, so this can't wait for it to settle.
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    expect(find.byTooltip('保存'), findsNothing);
    expect(find.text('+6,000'), findsOneWidget);
    expect(file.items.body.last[4], 5000);

    // Can be changed again right away.
    await tester.tap(find.text('給料'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.enterText(fieldWithHint('金額'), '7000');
    await tester.tap(find.byTooltip('保存'));
    await tester.pump();
    delay.complete();
    await tester.pumpAndSettle();

    expect(file.items.body.last[4], 7000);
    expect(find.text('+7,000'), findsOneWidget);
  });

  testWidgets('scrolls to the selected category', (tester) async {
    google.files['id'] = file = FakeSpreadsheet.withData(
      items: [
        [dateToSerial(DateTime(2026, 12, 5)), '猫', 'カテゴリ29', '', -900, '現金'],
      ],
      categories: [
        for (var i = 0; i < 30; i++) ['カテゴリ$i', ''],
      ],
    );
    await openApp(tester);
    await tester.tap(find.text('猫'));
    await tester.pumpAndSettle();

    final chip = tester.getRect(find.widgetWithText(ChoiceChip, 'カテゴリ29'));
    final screen = tester.getRect(find.byType(MaterialApp));
    expect(chip.left, greaterThanOrEqualTo(screen.left));
    expect(chip.right, lessThanOrEqualTo(screen.right));
  });

  testWidgets('keeps the entered data if saving fails', (tester) async {
    await openApp(tester);
    await tester.tap(find.text('給料'));
    await tester.pumpAndSettle();
    await tester.enterText(fieldWithHint('金額'), '6000');
    google.onBatchUpdate = () => throw http.ClientException('lost');
    await tester.tap(find.byTooltip('保存'));
    await tester.pumpAndSettle();

    expect(find.textContaining('保存できたか確認できませんでした'), findsOneWidget);
    expect(find.text('+5,000'), findsOneWidget);
    expect(file.items.body.last[4], 5000);

    google.onBatchUpdate = null;
    await tester.tap(find.text('やり直す'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<TextField>(fieldWithHint('金額')).controller!.text,
      '6,000',
    );
    await tester.tap(find.byTooltip('保存'));
    await tester.pumpAndSettle();
    expect(file.items.body, hasLength(2));
    expect(file.items.body.last[4], 6000);
    expect(find.text('やり直す'), findsNothing);
  });

  testWidgets('keeps new items if the session ends while adding them', (
    tester,
  ) async {
    await openApp(tester);
    await tester.tap(find.byTooltip('追加'));
    await tester.pumpAndSettle();
    google.isSessionExpired = true;
    // The second one is saved when the session has already been closed.
    for (final (name, button) in [
      ('パン', find.text('続けて追加')),
      ('牛乳', find.byTooltip('保存')),
    ]) {
      await tester.enterText(fieldWithHint('内容'), name);
      await tester.enterText(fieldWithHint('金額'), '300');
      await tester.ensureVisible(find.widgetWithText(ChoiceChip, '食費'));
      await tester.tap(find.widgetWithText(ChoiceChip, '食費'));
      await tester.pumpAndSettle();
      await tester.tap(button);
      await tester.pumpAndSettle();
    }

    google.isSessionExpired = false;
    await tester.tap(find.text('Googleでログイン'));
    await tester.pumpAndSettle();
    for (final name in ['パン', '牛乳']) {
      expect(find.textContaining('「$name」の保存中に'), findsOneWidget);
      await tester.tap(find.text('やり直す'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('保存'));
      await tester.pumpAndSettle();
    }
    expect([for (final row in file.items.body.skip(2)) row[1]], ['パン', '牛乳']);
  });

  testWidgets('deletes an item from the sheet', (tester) async {
    await openApp(tester);
    await tester.tap(find.text('給料'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('削除'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, '削除'));
    await tester.pumpAndSettle();

    expect(file.items.body, hasLength(1));
    expect(find.text('昼食'), findsOneWidget);
  });

  testWidgets('creates a spreadsheet when there is none', (tester) async {
    google.files.clear();
    await openApp(tester);
    await tester.tap(find.text('新しいかけいぼの作成'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('作成'));
    await tester.pumpAndSettle();

    expect(google.files, hasLength(1));
    expect(find.textContaining('まず、カテゴリを追加'), findsOneWidget);
  });
}
