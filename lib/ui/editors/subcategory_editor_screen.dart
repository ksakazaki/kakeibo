import 'package:flutter/material.dart';

import '../../state/kakeibo_controller.dart';
import 'editor_scaffold.dart';

/// A screen that edits the subcategories of one category, and their order.
class SubcategoryEditorScreen extends StatelessWidget {
  final KakeiboController controller;
  final String category;

  const SubcategoryEditorScreen({
    super.key,
    required this.controller,
    required this.category,
  });

  @override
  Widget build(BuildContext context) {
    return EditorScaffold(
      controller: controller,
      title: '「$category」の小項目',
      addLabel: '小項目',
      onAdd: (context) => addSubcategory(context, controller, category),
      emptyText: '小項目がありません。右下のボタンから追加できます。',
      namesOf: (repository) => repository.categories[category] ?? const [],
      onReorder: (names) => controller.reorderSubcategories(category, names),
      buildEntry: (context, _, subcategory, dragHandle) => ListTile(
        title: Text(subcategory),
        trailing: dragHandle,
        onTap: () =>
            showSubcategoryActions(context, controller, category, subcategory),
      ),
    );
  }
}

/// Asks for the name of a new subcategory of [category], and adds it.
Future<void> addSubcategory(
  BuildContext context,
  KakeiboController controller,
  String category,
) => addWithPrompt(
  context,
  title: '「$category」に小項目を追加',
  existingNames: controller.repository?.categories[category] ?? const [],
  add: (name) => controller.addSubcategory(category, name),
);

/// Shows what can be done with [subcategory], and does what the user chooses.
Future<void> showSubcategoryActions(
  BuildContext context,
  KakeiboController controller,
  String category,
  String subcategory,
) => showActions(
  context,
  title: subcategory,
  actions: [
    (
      Icons.edit,
      '名前を変更',
      () => renameWithPrompt(
        context,
        oldName: subcategory,
        existingNames: controller.repository?.categories[category] ?? const [],
        rename: (name) =>
            controller.renameSubcategory(category, subcategory, name),
      ),
    ),
    (
      Icons.delete,
      '削除',
      () => deleteWithConfirmation(
        context,
        controller: controller,
        name: subcategory,
        isUsedBy: (item) =>
            item.category == category && item.subcategory == subcategory,
        delete: () => controller.deleteSubcategory(category, subcategory),
      ),
    ),
  ],
);
