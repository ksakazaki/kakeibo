import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../data/auth_service.dart';
import '../data/device_settings.dart';
import '../data/google_drive_client.dart';
import '../data/google_sheets_client.dart';
import '../data/item.dart';
import '../data/item_filter.dart';
import '../data/item_repository.dart';
import '../data/kakeibo_exception.dart';
import '../data/repository_changes.dart';
import '../data/tag_colors.dart';

/// An item that couldn't be saved, kept so that the user can try again.
final class UnsavedItem {
  final String spreadsheetId;

  /// The item as the user entered it.
  final Item item;

  /// The item that it should have replaced, or null if it is a new one.
  final Item? editedItem;

  /// The reason why it couldn't be saved.
  final String message;

  const UnsavedItem({
    required this.spreadsheetId,
    required this.item,
    required this.editedItem,
    required this.message,
  });
}

/// A change that the sheet doesn't have yet, or that hasn't been read back.
final class _PendingChange {
  final String spreadsheetId;

  /// Applies this change to the data from the sheet, to show it already.
  final ItemRepository Function(ItemRepository repository) apply;
  bool isWritten = false;

  _PendingChange(this.spreadsheetId, this.apply);
}

/// The state of the app.
///
/// The sheet is the source of all data. A change is shown at once, and written
/// to the sheet in the background. After that the sheet is read again, which
/// replaces what the app has assumed. A change that fails is taken back.
///
/// Reads and writes run one after another, so that changes reach the sheet in
/// the order in which they were made.
final class KakeiboController extends ChangeNotifier {
  /// How old the data can get before [refreshIfStale] refreshes it.
  static const _maxAge = Duration(minutes: 1);

  final AuthService _authService;
  final DeviceSettings _deviceSettings;
  final _notices = StreamController<String>.broadcast();

  http.Client? _httpClient;
  late GoogleDriveClient _driveClient;
  late GoogleSheetsClient _sheetsClient;

  bool _isStarting = true;
  int _blockCount = 0;
  int _syncCount = 0;

  /// Whether one of the [_syncCount] is a [refreshQuietly].
  bool _isRefreshingQuietly = false;

  /// Completes when everything that has been asked of Google so far is done.
  Future<void> _lastSync = Future.value();

  /// The message about a failed change, to show once the sheet has been read.
  String? _failureMessage;
  String? _email;
  String? _myName;
  List<SpreadsheetFileInfo> _files = [];
  SpreadsheetFileInfo? _selectedFile;

  /// The file to return to if the session ends without the user's doing.
  String? _lastSpreadsheetId;

  /// The data as it was last read from the sheet.
  ItemRepository? _sheetRepository;

  /// The data in [_sheetRepository] with [_pendingChanges] applied.
  ItemRepository? _repository;
  final _pendingChanges = <_PendingChange>[];
  final _unsavedItems = <UnsavedItem>[];
  ItemFilter _filter = const ItemFilter();
  String? _loadError;
  DateTime? _loadedAt;
  bool _isDisposed = false;

  /// Whether the user knows that this file can't be sorted and updated.
  bool _hasReportedUntidiness = false;

  /// Increases when the account or file changes, to recognize late responses.
  int _generation = 0;

  /// Creates a controller. Call [start] to restore the previous session.
  KakeiboController(this._authService, this._deviceSettings);

  /// The messages to show in passing.
  Stream<String> get notices => _notices.stream;

  /// Whether a previous sign-in is still being restored.
  bool get isStarting => _isStarting;

  /// Whether a user is signed in.
  bool get isSignedIn => _email != null;

  /// Whether the user has to wait for something to finish.
  bool get isBlocked => _blockCount > 0;

  /// Whether the app is reading or writing, possibly in the background.
  ///
  /// Doesn't include [refreshQuietly].
  bool get isSyncing => _syncCount > (_isRefreshingQuietly ? 1 : 0);

  /// The email address of the user, or null if nobody is signed in.
  String? get email => _email;

  /// The spreadsheets to choose from.
  List<SpreadsheetFileInfo> get files => List.unmodifiable(_files);

  /// The spreadsheet to show, or null if there is none.
  SpreadsheetFileInfo? get selectedFile => _selectedFile;

  /// The content of [selectedFile], or null if it hasn't been loaded.
  ///
  /// Includes changes that are still being saved.
  ItemRepository? get repository => _repository;

  /// The items of [selectedFile] that couldn't be saved, oldest first.
  List<UnsavedItem> get unsavedItems => [
    for (final unsavedItem in _unsavedItems)
      if (unsavedItem.spreadsheetId == _selectedFile?.spreadsheetId)
        unsavedItem,
  ];

  /// The choice of which items to show.
  ItemFilter get filter => _filter;

  /// The member who uses this device.
  ///
  /// Null if none of the members in [repository] has been chosen.
  String? get myName =>
      (_repository?.members.contains(_myName) ?? false) ? _myName : null;

  /// The reason why there is nothing to show, or null if nothing went wrong.
  String? get loadError => _loadError;

  /// Restores the previous session, if there is one, and loads its data.
  Future<void> start() async {
    try {
      _myName = await _deviceSettings.loadMyName();
    } on Exception {
      // The app then asks for the name again.
    }
    try {
      final session = await _authService.restore();
      if (session != null) _openSession(session);
    } on KakeiboException catch (e) {
      _showNotice(e.message);
    } on Exception {
      _showNotice('前回のログインを復元できませんでした。');
    }
    _isStarting = false;
    _notifyIfAlive();
    if (isSignedIn) await reloadFiles();
  }

  /// Asks the user to sign in, and loads their data.
  Future<void> signIn() async {
    if (isBlocked) return;
    await _whileBlocked(() async {
      final session = await _authService.signIn();
      if (session != null) _openSession(session);
    });
    if (isSignedIn) await reloadFiles();
  }

  /// Ends the session, once all changes have been saved.
  ///
  /// Doesn't end it if that fails, so that the user can still save them.
  Future<void> signOut() => _whileBlocked(() async {
    if (_pendingChanges.any((change) => !change.isWritten)) {
      await _lastSync;
      if (_unsavedItems.isNotEmpty) {
        _showNotice('保存できなかったデータがあるため、ログアウトしませんでした。');
        return;
      }
    }
    _unsavedItems.clear();
    _closeSession();
    _lastSpreadsheetId = null;
    _notifyIfAlive();
    try {
      await _authService.signOut();
    } on Exception {
      _showNotice('Googleからのログアウトに失敗しました。');
    }
  });

  /// Lists the files again and loads the selected one.
  Future<void> reloadFiles() => _sync(() async {
    final generation = _generation;
    try {
      final files = await _listKakeibo();
      if (generation != _generation) return;
      _files = files;
      final selectedId = _selectedFile?.spreadsheetId;
      if (!files.any((file) => file.spreadsheetId == selectedId)) {
        _select(
          files
                  .where((file) => file.spreadsheetId == _lastSpreadsheetId)
                  .firstOrNull ??
              files.firstOrNull,
        );
      }
      _loadError = null;
    } on KakeiboException catch (e) {
      if (generation == _generation) _handleLoadError(e);
    }
  });

  /// Lists the spreadsheets that have a table with items.
  Future<List<SpreadsheetFileInfo>> _listKakeibo() async {
    final files = await _driveClient.listSpreadsheets();
    final areUsable = await Future.wait(files.map(_isUsable));
    return [
      for (final (index, file) in files.indexed)
        if (areUsable[index]) file,
    ];
  }

  Future<bool> _isUsable(SpreadsheetFileInfo file) async {
    try {
      return await _sheetsClient.hasItemTable(file.spreadsheetId);
    } on KakeiboException {
      // A passing problem shouldn't make a spreadsheet disappear.
      return true;
    }
  }

  /// Reads the selected file again, unless the app is about to do so anyway.
  Future<void> refresh() async {
    if (isSyncing) return;
    await (_selectedFile == null ? reloadFiles() : _sync());
  }

  /// Refreshes if the data was read a while ago.
  ///
  /// For when the user returns to the app.
  Future<void> refreshIfStale() async {
    final loadedAt = _loadedAt;
    if (!isSignedIn || loadedAt == null) return;
    if (DateTime.now().difference(loadedAt) > _maxAge) await refresh();
  }

  /// Looks for changes by others, without showing that it does so.
  ///
  /// Reports no problems either, because this happens again and again. The next
  /// action of the user will. Only the end of the session can't be hidden.
  Future<void> refreshQuietly() async {
    if (_selectedFile == null || _syncCount > 0) return;
    _syncCount++;
    _isRefreshingQuietly = true;
    final refresh = _lastSync.then((_) async {
      try {
        await _load(isQuiet: true);
      } finally {
        _syncCount--;
        _isRefreshingQuietly = false;
        _notifyIfAlive();
      }
    });
    _lastSync = refresh.then((_) {}, onError: (_) {});
    await refresh;
  }

  /// Shows [file] instead of the current one.
  Future<void> selectFile(SpreadsheetFileInfo file) async {
    if (file.spreadsheetId == _selectedFile?.spreadsheetId) return;
    _select(file);
    await _sync();
  }

  /// Creates a spreadsheet called [name] and shows it.
  ///
  /// Throws a [KakeiboException] if it fails.
  Future<void> createFile(String name) => _whileBlocked(
    () => _sync(() async {
      final (:file, :hasSummary) = await _sheetsClient.createSpreadsheet(name);
      if (!hasSummary) _showNotice('スプレッドシートに集計シートを追加できませんでした。');
      _files = [file, ..._files];
      _select(file);
    }),
  );

  /// Shows or hides the items that have [value] in [field].
  void toggleFilter(FilterField field, String value) {
    _filter = _filter.toggled(field, value);
    _notifyIfAlive();
  }

  /// Remembers that [name] uses this device.
  Future<void> setMyName(String name) async {
    _myName = name;
    _notifyIfAlive();
    try {
      await _deviceSettings.saveMyName(name);
    } on Exception {
      _showNotice('この端末の名前を保存できませんでした。');
    }
  }

  void addItem(Item item) => _change(
    apply: (repository) => repository.withItemAdded(item),
    write: (id) => _sheetsClient.addItem(id, item),
    enteredItem: (item: item, editedItem: null),
  );

  void editItem(Item oldItem, Item newItem) {
    if (oldItem == newItem) return;
    _change(
      apply: (repository) => repository.withItemReplaced(oldItem, newItem),
      write: (id) => _sheetsClient.editItem(id, oldItem, newItem),
      enteredItem: (item: newItem, editedItem: oldItem),
    );
  }

  void deleteItem(Item item) => _change(
    apply: (repository) => repository.withItemRemoved(item),
    write: (id) => _sheetsClient.deleteItem(id, item),
  );

  /// Puts [items], which are of one day, in the given order.
  void reorderItems(List<Item> items) => _change(
    apply: (repository) => repository.withItemsReordered(items),
    write: (id) => _sheetsClient.reorderItems(id, items),
  );

  /// Forgets an item that couldn't be saved.
  void discardUnsavedItem(UnsavedItem unsavedItem) {
    _unsavedItems.remove(unsavedItem);
    _notifyIfAlive();
  }

  void addCategory(String category) => _change(
    apply: (repository) => repository.withCategoryAdded(category),
    write: (id) => _sheetsClient.addCategory(id, category),
  );

  void addSubcategory(String category, String subcategory) => _change(
    apply: (repository) =>
        repository.withSubcategoryAdded(category, subcategory),
    write: (id) => _sheetsClient.addSubcategory(id, category, subcategory),
  );

  void renameCategory(String oldName, String newName) {
    _filter = _filter.renamed(FilterField.category, oldName, newName);
    _change(
      apply: (repository) => repository.withCategoryRenamed(oldName, newName),
      write: (id) => _sheetsClient.renameCategory(id, oldName, newName),
      undo: () => _filter = _filter.renamed(
        FilterField.category,
        newName,
        oldName,
      ),
    );
  }

  void renameSubcategory(String category, String oldName, String newName) =>
      _change(
        apply: (repository) =>
            repository.withSubcategoryRenamed(category, oldName, newName),
        write: (id) =>
            _sheetsClient.renameSubcategory(id, category, oldName, newName),
      );

  void deleteCategory(String category) => _change(
    apply: (repository) => repository.withCategoryRemoved(category),
    write: (id) => _sheetsClient.deleteCategory(id, category),
  );

  void deleteSubcategory(String category, String subcategory) => _change(
    apply: (repository) =>
        repository.withSubcategoryRemoved(category, subcategory),
    write: (id) => _sheetsClient.deleteSubcategory(id, category, subcategory),
  );

  void reorderCategories(List<String> names) => _change(
    apply: (repository) => repository.withCategoriesReordered(names),
    write: (id) => _sheetsClient.reorderCategories(id, names),
  );

  void reorderSubcategories(String category, List<String> names) => _change(
    apply: (repository) =>
        repository.withSubcategoriesReordered(category, names),
    write: (id) => _sheetsClient.reorderSubcategories(id, category, names),
  );

  void reorderPaymentMethods(List<String> names) => _change(
    apply: (repository) => repository.withPaymentMethodsReordered(names),
    write: (id) => _sheetsClient.reorderPaymentMethods(id, names),
  );

  void reorderMembers(List<String> names) => _change(
    apply: (repository) => repository.withMembersReordered(names),
    write: (id) => _sheetsClient.reorderMembers(id, names),
  );

  void addPaymentMethod(String name) => _change(
    apply: (repository) => repository.withPaymentMethodAdded(name),
    write: (id) => _sheetsClient.addPaymentMethod(id, name),
  );

  void renamePaymentMethod(String oldName, String newName) {
    _filter = _filter.renamed(FilterField.paymentMethod, oldName, newName);
    _change(
      apply: (repository) =>
          repository.withPaymentMethodRenamed(oldName, newName),
      write: (id) => _sheetsClient.renamePaymentMethod(id, oldName, newName),
      undo: () => _filter = _filter.renamed(
        FilterField.paymentMethod,
        newName,
        oldName,
      ),
    );
  }

  void deletePaymentMethod(String name) => _change(
    apply: (repository) => repository.withPaymentMethodRemoved(name),
    write: (id) => _sheetsClient.deletePaymentMethod(id, name),
  );

  void addMember(String name) => _change(
    apply: (repository) => repository.withMemberAdded(name),
    write: (id) => _sheetsClient.addMember(id, name),
  );

  void renameMember(String oldName, String newName) {
    final isMyName = _myName == oldName;
    if (isMyName) setMyName(newName);
    _filter = _filter.renamed(FilterField.member, oldName, newName);
    _change(
      apply: (repository) => repository.withMemberRenamed(oldName, newName),
      write: (id) => _sheetsClient.renameMember(id, oldName, newName),
      undo: () {
        if (isMyName) setMyName(oldName);
        _filter = _filter.renamed(FilterField.member, newName, oldName);
      },
    );
  }

  void deleteMember(String name) => _change(
    apply: (repository) => repository.withMemberRemoved(name),
    write: (id) => _sheetsClient.deleteMember(id, name),
  );

  /// Gives the tags of [key] the color [rgb], as 0xRRGGBB.
  void setColor(TagKey key, int rgb) => _change(
    apply: (repository) => repository.withColor(key, rgb),
    write: (id) => _sheetsClient.setColor(id, key, rgb),
  );

  /// Gives the tags of [key] the default color again.
  void resetColor(TagKey key) => _change(
    apply: (repository) => repository.withColor(key, null),
    write: (id) => _sheetsClient.resetColor(id, key),
  );

  /// Prepares a spreadsheet from before these features for names and colors.
  ///
  /// Throws a [KakeiboException] if it fails.
  Future<void> addNamesAndColors() async {
    final file = _selectedFile;
    if (file == null) return;
    await _whileBlocked(
      () => _sync(() => _sheetsClient.addNamesAndColors(file.spreadsheetId)),
    );
  }

  /// Shows a change at once, and writes it to the sheet in the background.
  ///
  /// If that fails, the change is taken back, [undo] is called, and the user is
  /// told. An [enteredItem] is then kept in [unsavedItems].
  void _change({
    required ItemRepository Function(ItemRepository repository) apply,
    required Future<void> Function(String spreadsheetId) write,
    VoidCallback? undo,
    ({Item item, Item? editedItem})? enteredItem,
  }) {
    final spreadsheetId = _selectedFile?.spreadsheetId;
    if (spreadsheetId == null) {
      // The session has ended while a screen was open.
      final lastSpreadsheetId = _lastSpreadsheetId;
      if (enteredItem != null && lastSpreadsheetId != null) {
        const message = 'Googleへの再ログインが必要です。';
        _keepUnsavedItem(lastSpreadsheetId, enteredItem, message);
        _showNotice(message);
      } else {
        _showNotice('かけいぼが選択されていないため、保存できませんでした。');
      }
      return;
    }
    final change = _PendingChange(spreadsheetId, apply);
    _pendingChanges.add(change);
    _updateRepository();

    _sync(() async {
      try {
        await write(spreadsheetId);
        change.isWritten = true;
      } on KakeiboException catch (e) {
        _pendingChanges.remove(change);
        undo?.call();
        if (enteredItem == null) {
          _failureMessage = '変更の保存中に問題が発生しました。\n${e.message}';
        } else {
          _keepUnsavedItem(spreadsheetId, enteredItem, e.message);
        }
        if (e is SignInRequiredException) {
          _closeSession();
          _failureMessage = e.message;
        }
        _updateRepository();
      }
    });
  }

  void _keepUnsavedItem(
    String spreadsheetId,
    ({Item item, Item? editedItem}) enteredItem,
    String message,
  ) => _unsavedItems.add(
    UnsavedItem(
      spreadsheetId: spreadsheetId,
      item: enteredItem.item,
      editedItem: enteredItem.editedItem,
      message: message,
    ),
  );

  /// Applies the changes that the sheet might not have to what it has.
  void _updateRepository() {
    final sheetRepository = _sheetRepository;
    if (sheetRepository == null) return;
    _repository = _pendingChanges
        .where((change) => change.spreadsheetId == _selectedFile?.spreadsheetId)
        .fold<ItemRepository>(
          sheetRepository,
          (repository, change) => change.apply(repository),
        );
  }

  /// Runs [action] once everything before it is done, then reads the sheet.
  ///
  /// Leaves the reading to the next one if there is one. Throws what [action]
  /// throws, which doesn't keep later ones from running.
  Future<void> _sync([Future<void> Function()? action]) {
    _syncCount++;
    _notifyIfAlive();
    final sync = _lastSync.then((_) async {
      try {
        await action?.call();
      } finally {
        await _finishSync();
      }
    });
    _lastSync = sync.then((_) {}, onError: (_) {});
    return sync;
  }

  Future<void> _finishSync() async {
    try {
      if (_syncCount == 1) await _load();
    } finally {
      _syncCount--;
      // Last, so that a message from loading doesn't take its place.
      if (_failureMessage case final message?) _showNotice(message);
      _failureMessage = null;
      _notifyIfAlive();
    }
  }

  /// Reads the selected file.
  ///
  /// Reports errors through [loadError] or [notices], unless [isQuiet] is true.
  Future<void> _load({bool isQuiet = false}) async {
    final file = _selectedFile;
    if (file == null) return;
    final generation = _generation;
    try {
      final data = await _sheetsClient.load(file.spreadsheetId);
      if (generation != _generation) return;
      _sheetRepository = data.repository;
      // The data from the sheet already includes these.
      _pendingChanges.removeWhere(
        (change) =>
            change.isWritten && change.spreadsheetId == file.spreadsheetId,
      );
      _updateRepository();
      _loadError = null;
      _loadedAt = DateTime.now();
      if (isQuiet) return;
      if (data.unreadableRowCount > 0) {
        _showNotice('日付または金額を読み取れない行が${data.unreadableRowCount}件あります。');
      }
      if (!data.isTidy && !_hasReportedUntidiness) {
        _hasReportedUntidiness = true;
        _showNotice('スプレッドシートの並べ替えまたはプルダウンの更新ができませんでした。データの保存には影響しません。');
      }
    } on KakeiboException catch (e) {
      if (generation != _generation) return;
      if (!isQuiet || e is SignInRequiredException) _handleLoadError(e);
    }
  }

  void _handleLoadError(KakeiboException e) {
    if (e is SignInRequiredException) {
      _closeSession();
      _showNotice(e.message);
    } else if (_repository == null) {
      _loadError = e.message;
    } else {
      _showNotice('最新のデータを取得できませんでした。表示中の内容は古い可能性があります。\n${e.message}');
    }
  }

  void _openSession(AuthSession session) {
    _closeSession();
    _httpClient = session.client;
    _driveClient = GoogleDriveClient(session.client);
    _sheetsClient = GoogleSheetsClient(session.client);
    _email = session.email;
  }

  void _closeSession() {
    _httpClient?.close();
    _httpClient = null;
    _email = null;
    _files = [];
    _select(null);
  }

  /// Selects [file] and forgets everything about the previous one.
  void _select(SpreadsheetFileInfo? file) {
    _generation++;
    _selectedFile = file;
    if (file != null) _lastSpreadsheetId = file.spreadsheetId;
    _sheetRepository = null;
    _repository = null;
    // Nothing to apply them to, and the next read includes them.
    _pendingChanges.removeWhere((change) => change.isWritten);
    _filter = const ItemFilter();
    _loadError = null;
    _loadedAt = null;
    _hasReportedUntidiness = false;
  }

  /// Runs [action], with [isBlocked] being true in the meantime.
  Future<void> _whileBlocked(Future<void> Function() action) async {
    _blockCount++;
    _notifyIfAlive();
    try {
      await action();
    } finally {
      _blockCount--;
      _notifyIfAlive();
    }
  }

  void _showNotice(String message) {
    if (!_isDisposed) _notices.add(message);
  }

  /// Notifies the listeners, unless this controller has been disposed of while
  /// it was waiting.
  void _notifyIfAlive() {
    if (!_isDisposed) notifyListeners();
  }

  @override
  void dispose() {
    _isDisposed = true;
    _httpClient?.close();
    _notices.close();
    super.dispose();
  }
}
