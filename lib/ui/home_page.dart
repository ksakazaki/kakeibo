import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../config.dart';
import '../data/item.dart';
import '../data/item_filter.dart';
import '../data/item_repository.dart';
import '../data/sheet_schema.dart';
import '../state/kakeibo_controller.dart';
import 'app_drawer/app_drawer.dart';
import 'core/busy_bar.dart';
import 'core/dialogs.dart';
import 'editors/category_editor_screen.dart';
import 'editors/member_editor_screen.dart';
import 'editors/payment_method_editor_screen.dart';
import 'item_dialog/item_dialog_screen.dart';
import 'item_list_tab/item_list_tab.dart';
import 'summary/monthly_summary_sheet.dart';

/// The main screen: the items by month, or what is missing to show them.
class HomePage extends StatefulWidget {
  final KakeiboController controller;

  const HomePage({super.key, required this.controller});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> with TickerProviderStateMixin {
  /// How often to look for changes by others.
  ///
  /// Google allows each user 60 reads a minute, of which each time takes two.
  static const _refreshInterval = Duration(seconds: 30);

  late final StreamSubscription<String> _noticeSubscription;
  late final AppLifecycleListener _lifecycleListener;
  Timer? _refreshTimer;
  late TabController _tabController;
  List<YearMonth> _months = [];
  String? _shownSpreadsheetId;
  bool _areMonthsVisible = false;

  /// The open sections of the drawer.
  ///
  /// Kept here because the drawer is rebuilt each time it opens.
  final _expandedSections = {FilterField.category};

  KakeiboController get _controller => widget.controller;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(vsync: this, length: 0);
    _updateTabs();
    _controller.addListener(_onControllerChanged);
    _noticeSubscription = _controller.notices.listen((message) {
      if (mounted) showMessage(context, message);
    });
    // The sheet may have been edited elsewhere in the meantime.
    _lifecycleListener = AppLifecycleListener(
      onResume: _controller.refreshIfStale,
      onShow: _startRefreshing,
      onHide: _stopRefreshing,
    );
    _startRefreshing();
  }

  void _startRefreshing() {
    _refreshTimer?.cancel();
    _refreshTimer = Timer.periodic(
      _refreshInterval,
      (_) => _controller.refreshQuietly(),
    );
  }

  void _stopRefreshing() => _refreshTimer?.cancel();

  @override
  void dispose() {
    _stopRefreshing();
    _lifecycleListener.dispose();
    _noticeSubscription.cancel();
    _controller.removeListener(_onControllerChanged);
    _tabController.dispose();
    super.dispose();
  }

  void _onControllerChanged() => setState(_updateTabs);

  /// Matches the tabs to the months that have items.
  ///
  /// Stays on the selected month if possible, and otherwise shows the latest.
  void _updateTabs() {
    final spreadsheetId = _controller.selectedFile?.spreadsheetId;
    final months =
        _controller.repository?.months(filter: _controller.filter) ?? [];
    final isSameFile = spreadsheetId == _shownSpreadsheetId;
    if (isSameFile && listEquals(months, _months)) return;

    final selectedMonth = isSameFile && _months.isNotEmpty
        ? _months[_tabController.index]
        : null;
    final selectedIndex = selectedMonth == null
        ? -1
        : months.indexOf(selectedMonth);
    final latestIndex = months.isEmpty ? 0 : months.length - 1;

    // The widgets still use the old controller until the next build.
    final oldTabController = _tabController;
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => oldTabController.dispose(),
    );
    _tabController = TabController(
      vsync: this,
      length: months.length,
      initialIndex: selectedIndex >= 0 ? selectedIndex : latestIndex,
    );
    _months = months;
    _shownSpreadsheetId = spreadsheetId;
  }

  void _showMonth(YearMonth month) {
    // The tabs may have changed, which takes effect with the next frame.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final index = _months.indexOf(month);
      if (index >= 0) _tabController.animateTo(index);
    });
  }

  void _toggleMonths() =>
      setState(() => _areMonthsVisible = !_areMonthsVisible);

  /// Asks once who uses this device, so that new items get that name.
  Future<void> _askForMyName() async {
    final members = _controller.repository!.members;
    if (members.isEmpty || _controller.myName != null) return;
    final name = await showDialog<String>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('この端末を使う人は？'),
        children: [
          for (final member in members)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, member),
              child: Text(member),
            ),
        ],
      ),
    );
    if (name != null) await _controller.setMyName(name);
  }

  Future<void> _addItem() async {
    await _askForMyName();
    if (mounted && _controller.repository != null) await _openItemDialog();
  }

  /// Opens the screen that edits [item], or adds one if it is null.
  ///
  /// To try again with an [unsavedItem], starts with what the user entered.
  Future<void> _openItemDialog({Item? item, UnsavedItem? unsavedItem}) async {
    var repository = _controller.repository!;
    Item? lastSavedItem;

    void save(Item newItem) {
      lastSavedItem = newItem;
      if (unsavedItem != null) _controller.discardUnsavedItem(unsavedItem);
      if (item == null) {
        _controller.addItem(newItem);
      } else {
        _controller.editItem(item, newItem);
      }
    }

    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        fullscreenDialog: true,
        // Several items can be added in a row, and each counts for the next.
        builder: (_) => ListenableBuilder(
          listenable: _controller,
          builder: (_, _) {
            repository = _controller.repository ?? repository;
            return ItemDialogScreen(
              repository: repository,
              editedItem: item,
              initialItem: unsavedItem?.item,
              defaultPayer: _controller.myName ?? '',
              onSave: save,
              onDelete: item == null
                  ? null
                  : () => _controller.deleteItem(item),
            );
          },
        ),
      ),
    );
    if (lastSavedItem case final savedItem? when mounted) {
      _showMonth(yearMonthOf(savedItem.date));
    }
  }

  /// Lets the user try again to save [unsavedItem].
  ///
  /// If the item that it should have replaced is gone, adds it as a new one.
  void _retry(UnsavedItem unsavedItem) {
    final editedItem = _controller.repository?.items
        .where((item) => item == unsavedItem.editedItem)
        .firstOrNull;
    _openItemDialog(item: editedItem, unsavedItem: unsavedItem);
  }

  Future<void> _createFile() async {
    final name = await promptForName(
      context,
      title: '新しいかけいぼの作成',
      confirmLabel: '作成',
      initialValue: spreadsheetNameKeyword,
      // Google Drive only matches the start of a word, so a keyword in the
      // middle might not be found again.
      validate: (name) => name.startsWith(spreadsheetNameKeyword)
          ? null
          : '「$spreadsheetNameKeyword」で始まる名前にしてください',
    );
    if (name == null || !mounted) return;
    await runAndReport(context, () => _controller.createFile(name));
  }

  void _openScreen(Widget screen) {
    Navigator.push<void>(context, MaterialPageRoute(builder: (_) => screen));
  }

  /// Opens the spreadsheet in Google Sheets, which can share it.
  Future<void> _openSpreadsheet() async {
    final id = _controller.selectedFile!.spreadsheetId;
    var isOpened = false;
    try {
      isOpened = await launchUrl(
        Uri.https('docs.google.com', '/spreadsheets/d/$id/edit'),
        mode: LaunchMode.externalApplication,
      );
    } on PlatformException {
      // Reported below.
    }
    if (!isOpened && mounted) {
      showMessage(context, 'スプレッドシートを開けませんでした。');
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_controller.isSignedIn) return _buildSignInScreen();

    final repository = _controller.repository;
    return Stack(
      children: [
        Scaffold(
          appBar: _buildAppBar(),
          body: Column(
            children: [
              if (repository != null)
                if (_controller.unsavedItems.firstOrNull case final item?)
                  _buildUnsavedItemBanner(item),
              Expanded(child: _buildBody(repository)),
            ],
          ),
          drawer: _buildDrawer(repository),
          // With items, the button is behind the summary instead.
          floatingActionButton: repository == null || _months.isNotEmpty
              ? null
              : _buildAddButton(),
        ),
        if (_controller.isBlocked)
          const ModalBarrier(dismissible: false, color: Colors.black26),
      ],
    );
  }

  AppBar _buildAppBar() {
    final busyBar = BusyBar(isBusy: _controller.isSyncing);
    return AppBar(
      title: _buildTitle(),
      bottom: PreferredSize(
        preferredSize: Size.fromHeight(
          (_areMonthsVisible ? kTextTabBarHeight : 0.0) +
              busyBar.preferredSize.height,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_areMonthsVisible)
              // Keeps the space free, so that nothing jumps when they appear.
              if (_months.isEmpty)
                const SizedBox(height: kTextTabBarHeight)
              else
                _buildTabBar(),
            busyBar,
          ],
        ),
      ),
    );
  }

  /// Builds the year, which shows or hides the months when tapped.
  ///
  /// Includes the month while the tabs are hidden. Stays blank until there is
  /// something to show.
  Widget? _buildTitle() {
    if (_controller.repository == null) return null;
    if (_months.isEmpty) return Text(_controller.selectedFile!.fileName);
    return Tooltip(
      message: _areMonthsVisible ? '月を隠す' : '月を表示',
      child: InkWell(
        borderRadius: BorderRadius.circular(8.0),
        onTap: _toggleMonths,
        child: Padding(
          padding: const EdgeInsets.all(8.0),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListenableBuilder(
                listenable: _tabController,
                builder: (_, _) {
                  final (:year, :month) = _months[_tabController.index];
                  return Text(
                    _areMonthsVisible ? '$year年' : '$year年$month月',
                  );
                },
              ),
              Icon(_areMonthsVisible ? Icons.expand_less : Icons.expand_more),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildUnsavedItemBanner(UnsavedItem unsavedItem) {
    final Item(:description, :category) = unsavedItem.item;
    final name = description.isEmpty ? category : description;
    return MaterialBanner(
      content: Text('「$name」の保存中に問題が発生しました。\n${unsavedItem.message}'),
      actions: [
        TextButton(
          onPressed: () => _controller.discardUnsavedItem(unsavedItem),
          child: const Text('破棄'),
        ),
        TextButton(
          onPressed: () => _retry(unsavedItem),
          child: const Text('やり直す'),
        ),
      ],
    );
  }

  AppDrawer _buildDrawer(ItemRepository? repository) {
    return AppDrawer(
      email: _controller.email!,
      files: _controller.files,
      selectedFile: _controller.selectedFile,
      repository: repository,
      filter: _controller.filter,
      expandedSections: _expandedSections,
      onFileTapped: _controller.selectFile,
      onNewFileTapped: _createFile,
      onRefreshTapped: _controller.refresh,
      onFilterTapped: _controller.toggleFilter,
      onEditCategoriesTapped: () =>
          _openScreen(CategoryEditorScreen(controller: _controller)),
      onEditPaymentMethodsTapped: () =>
          _openScreen(PaymentMethodEditorScreen(controller: _controller)),
      onEditMembersTapped: () =>
          _openScreen(MemberEditorScreen(controller: _controller)),
      onShareTapped: _openSpreadsheet,
      onSignOutTapped: _controller.signOut,
    );
  }

  Widget _buildTabBar() {
    return TabBar(
      controller: _tabController,
      isScrollable: true,
      tabAlignment: TabAlignment.start,
      labelPadding: const EdgeInsets.symmetric(horizontal: 16.0),
      indicatorSize: TabBarIndicatorSize.tab,
      tabs: [
        for (final month in _months)
          SizedBox(width: 30, child: Tab(text: month.month.toString())),
      ],
    );
  }

  Widget _buildBody(ItemRepository? repository) {
    if (repository == null) {
      if (_controller.loadError case final error?) {
        return _Placeholder(
          text: error,
          buttonLabel: '再試行',
          onPressed: _controller.refresh,
        );
      }
      if (_controller.isSyncing) return const SizedBox.shrink();
      return _Placeholder(
        text:
            '名前に「$spreadsheetNameKeyword」を含み、「$itemTable」テーブルのある'
            'スプレッドシートがありません。',
        buttonLabel: '新しいかけいぼの作成',
        onPressed: _createFile,
      );
    }
    if (repository.items.isEmpty && repository.categories.isEmpty) {
      return _Placeholder(
        text: 'まず、カテゴリを追加してください。支払方法はメニューから追加できます。',
        buttonLabel: 'カテゴリの編集',
        onPressed: () =>
            _openScreen(CategoryEditorScreen(controller: _controller)),
      );
    }
    if (_months.isEmpty) {
      return _Placeholder(
        text: repository.items.isEmpty
            ? 'データがありません。右下のボタンから追加できます。'
            : '表示するデータがありません。メニューのチェックを確認してください。',
      );
    }
    return _buildItems(repository);
  }

  Widget _buildAddButton() {
    return FloatingActionButton(
      mini: true,
      tooltip: '追加',
      onPressed: _addItem,
      child: const Icon(Icons.add),
    );
  }

  /// Builds the items by month, with the summary of the month in front.
  Widget _buildItems(ItemRepository repository) {
    final collapsedHeight = MonthlySummarySheet.collapsedHeightOf(context);
    return SafeArea(
      top: false,
      child: LayoutBuilder(
        builder: (context, constraints) => Stack(
          children: [
            Padding(
              padding: EdgeInsets.only(bottom: collapsedHeight),
              child: _buildTabBarView(repository),
            ),
            Positioned(
              right: 16.0,
              bottom: collapsedHeight + 16.0,
              child: _buildAddButton(),
            ),
            ListenableBuilder(
              listenable: _tabController,
              builder: (_, _) => MonthlySummarySheet(
                // Starts over when the screen is turned, since the size of the
                // panel is relative to the height.
                key: ValueKey(constraints.maxHeight),
                repository: repository,
                month: _months[_tabController.index],
                maxHeight: constraints.maxHeight,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTabBarView(ItemRepository repository) {
    return TabBarView(
      controller: _tabController,
      children: [
        for (final month in _months)
          ItemListTab(
            key: ValueKey((_shownSpreadsheetId, month)),
            repository: repository,
            month: month,
            filter: _controller.filter,
            onItemTapped: (item) => _openItemDialog(item: item),
            onItemsReordered: _controller.reorderItems,
          ),
      ],
    );
  }

  Widget _buildSignInScreen() {
    return Scaffold(
      body: _controller.isStarting || _controller.isBlocked
          ? const Center(child: CircularProgressIndicator())
          : _Placeholder(
              text: 'Googleスプレッドシートで家計簿を管理します。',
              buttonLabel: 'Googleでログイン',
              onPressed: () => runAndReport(context, _controller.signIn),
            ),
    );
  }
}

/// A text in place of the items, with a button if something can be done.
class _Placeholder extends StatelessWidget {
  final String text;
  final String? buttonLabel;
  final VoidCallback? onPressed;

  const _Placeholder({required this.text, this.buttonLabel, this.onPressed});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32.0),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(text, textAlign: TextAlign.center),
            if (buttonLabel case final label?) ...[
              const SizedBox(height: 16),
              FilledButton(onPressed: onPressed, child: Text(label)),
            ],
          ],
        ),
      ),
    );
  }
}
