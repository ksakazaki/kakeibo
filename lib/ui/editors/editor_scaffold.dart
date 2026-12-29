import 'package:flutter/material.dart';

import '../../data/item.dart';
import '../../data/item_repository.dart';
import '../../data/tag_colors.dart';
import '../../state/kakeibo_controller.dart';
import '../core/busy_bar.dart';
import '../core/dialogs.dart';
import 'color_picker.dart';

/// A screen that edits a list of names in the spreadsheet, and their order.
class EditorScaffold extends StatelessWidget {
  final KakeiboController controller;
  final String title;
  final String addLabel;

  /// The text to show while the list is empty.
  final String emptyText;
  final List<String> Function(ItemRepository repository) namesOf;
  final void Function(BuildContext context) onAdd;
  final ValueChanged<List<String>> onReorder;

  /// Builds the entry for `name`. It has to include `dragHandle`.
  final Widget Function(
    BuildContext context,
    ItemRepository repository,
    String name,
    Widget dragHandle,
  )
  buildEntry;

  const EditorScaffold({
    super.key,
    required this.controller,
    required this.title,
    required this.addLabel,
    required this.emptyText,
    required this.namesOf,
    required this.onAdd,
    required this.onReorder,
    required this.buildEntry,
  });

  void _move(List<String> names, int oldIndex, int newIndex) {
    if (oldIndex == newIndex) return;
    final newNames = [...names];
    newNames.insert(newIndex, newNames.removeAt(oldIndex));
    onReorder(newNames);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (_, _) {
        final repository = controller.repository;
        final isBlocked = controller.isBlocked || repository == null;
        return Scaffold(
          appBar: AppBar(
            title: Text(title),
            bottom: BusyBar(isBusy: controller.isSyncing),
          ),
          body: repository == null
              ? null
              : AbsorbPointer(
                  absorbing: isBlocked,
                  child: _buildList(context, repository),
                ),
          floatingActionButton: FloatingActionButton.extended(
            onPressed: isBlocked ? null : () => onAdd(context),
            icon: const Icon(Icons.add),
            label: Text(addLabel),
          ),
        );
      },
    );
  }

  /// Builds the entries with the [context] of the screen.
  ///
  /// An entry itself may be gone by the time an action on it has finished.
  Widget _buildList(BuildContext context, ItemRepository repository) {
    final names = namesOf(repository);
    if (names.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(24.0),
        child: Center(
          child: Text(emptyText, textAlign: TextAlign.center),
        ),
      );
    }
    return ReorderableListView.builder(
      padding: const EdgeInsets.fromLTRB(8, 8, 8, 88),
      buildDefaultDragHandles: false,
      itemCount: names.length,
      onReorderItem: (oldIndex, newIndex) => _move(names, oldIndex, newIndex),
      itemBuilder: (_, index) => KeyedSubtree(
        key: ValueKey(names[index]),
        child: buildEntry(
          context,
          repository,
          names[index],
          ReorderableDragStartListener(
            index: index,
            child: const Padding(
              padding: EdgeInsets.all(12.0),
              child: Icon(Icons.drag_handle, semanticLabel: '並べ替え'),
            ),
          ),
        ),
      ),
    );
  }
}

/// Asks for a name that isn't one of [existingNames], and passes it to [add].
Future<void> addWithPrompt(
  BuildContext context, {
  required String title,
  required Iterable<String> existingNames,
  required ValueChanged<String> add,
}) async {
  final name = await promptForName(
    context,
    title: title,
    confirmLabel: '追加',
    validate: (name) => _validateUnique(name, existingNames),
  );
  if (name != null) add(name);
}

/// Asks for a new name and passes it to [rename], unless it is the old one.
///
/// It can't be another one of [existingNames].
Future<void> renameWithPrompt(
  BuildContext context, {
  required String oldName,
  required Iterable<String> existingNames,
  required ValueChanged<String> rename,
}) async {
  final name = await promptForName(
    context,
    title: '名前の変更',
    confirmLabel: '変更',
    initialValue: oldName,
    validate: (name) =>
        name == oldName ? null : _validateUnique(name, existingNames),
  );
  if (name != null && name != oldName) rename(name);
}

/// The message that refuses [name], or null if it is still available.
String? _validateUnique(String name, Iterable<String> existingNames) =>
    existingNames.contains(name) ? '「$name」はすでにあります' : null;

/// Calls [delete] if the user confirms, having seen how many items use [name].
Future<void> deleteWithConfirmation(
  BuildContext context, {
  required KakeiboController controller,
  required String name,
  required bool Function(Item item) isUsedBy,
  required VoidCallback delete,
}) async {
  final count = controller.repository?.items.where(isUsedBy).length ?? 0;
  final confirmed = await confirm(
    context,
    title: '「$name」の削除',
    message: count == 0
        ? '使用しているデータはありません。'
        : '$count件のデータで使用されています。削除しても、これらのデータの「$name」はそのまま残ります。',
    confirmLabel: '削除',
  );
  if (confirmed) delete();
}

/// Lets the user choose the color of the tag [name].
Future<void> changeColor(
  BuildContext context, {
  required KakeiboController controller,
  required String name,
  required TagKey key,
}) async {
  final isSupported = await ensureNamesAndColors(context, controller);
  if (!isSupported || !context.mounted) return;
  final current = controller.repository?.colors[key];
  final result = await pickColor(
    context,
    title: '「$name」の色',
    current: current,
  );
  if (result == null || result.rgb == current) return;
  if (result.rgb case final rgb?) {
    controller.setColor(key, rgb);
  } else {
    controller.resetColor(key);
  }
}

/// Makes sure that the spreadsheet can hold names and colors.
///
/// Asks before changing one that can't. Returns whether it can now.
Future<bool> ensureNamesAndColors(
  BuildContext context,
  KakeiboController controller,
) async {
  if (controller.repository?.supportsNamesAndColors ?? false) return true;
  final confirmed = await confirm(
    context,
    title: 'スプレッドシートの更新',
    message:
        '名前と色を保存するため、「data」テーブルに「名前」列を、'
        'スプレッドシートに「名前」と「色」のシートを追加します。既存のデータは変更しません。',
    confirmLabel: '更新',
  );
  if (!confirmed || !context.mounted) return false;
  final succeeded = await runAndReport(context, controller.addNamesAndColors);
  return succeeded && (controller.repository?.supportsNamesAndColors ?? false);
}

/// Shows [actions], and runs the one the user taps.
Future<void> showActions(
  BuildContext context, {
  required String title,
  required List<(IconData icon, String label, VoidCallback onSelected)> actions,
}) async {
  final action = await showDialog<VoidCallback>(
    context: context,
    builder: (context) => SimpleDialog(
      title: Text(title),
      children: [
        for (final (icon, label, onSelected) in actions)
          ListTile(
            leading: Icon(icon),
            title: Text(label),
            onTap: () => Navigator.pop(context, onSelected),
          ),
      ],
    ),
  );
  if (context.mounted) action?.call();
}
