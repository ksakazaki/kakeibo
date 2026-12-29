import 'package:flutter/material.dart';

import '../../data/item_repository.dart';
import '../../data/tag_colors.dart';
import '../../state/kakeibo_controller.dart';
import '../core/tag.dart';
import 'editor_scaffold.dart';
import 'subcategory_editor_screen.dart';

/// A screen that edits the categories and their subcategories.
class CategoryEditorScreen extends StatelessWidget {
  final KakeiboController controller;

  const CategoryEditorScreen({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    return EditorScaffold(
      controller: controller,
      title: 'カテゴリの編集',
      addLabel: 'カテゴリ',
      onAdd: (context) => addWithPrompt(
        context,
        title: 'カテゴリの追加',
        existingNames: controller.repository?.categories.keys ?? const [],
        add: controller.addCategory,
      ),
      emptyText: 'カテゴリがありません。右下のボタンから追加できます。',
      namesOf: (repository) => repository.categories.keys.toList(),
      onReorder: controller.reorderCategories,
      buildEntry: _buildCategory,
    );
  }

  Widget _buildCategory(
    BuildContext context,
    ItemRepository repository,
    String category,
    Widget dragHandle,
  ) {
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ListTile(
            leading: Icon(
              Icons.circle,
              color: tagColor(repository.colors[categoryKey(category)]),
            ),
            title: Text(category),
            trailing: dragHandle,
            onTap: () => _showCategoryActions(context, category),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: Wrap(
              spacing: 8.0,
              children: [
                for (final subcategory
                    in repository.categories[category] ?? const <String>[])
                  _buildSubcategory(context, category, subcategory),
                ActionChip(
                  avatar: const Icon(Icons.add),
                  label: const Text('小項目'),
                  onPressed: () =>
                      addSubcategory(context, controller, category),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSubcategory(
    BuildContext context,
    String category,
    String subcategory,
  ) {
    return ActionChip(
      label: Text(subcategory),
      onPressed: () =>
          showSubcategoryActions(context, controller, category, subcategory),
    );
  }

  void _showCategoryActions(BuildContext context, String category) {
    showActions(
      context,
      title: category,
      actions: [
        (
          Icons.edit,
          '名前を変更',
          () => renameWithPrompt(
            context,
            oldName: category,
            existingNames: controller.repository?.categories.keys ?? const [],
            rename: (name) => controller.renameCategory(category, name),
          ),
        ),
        (
          Icons.swap_vert,
          '小項目を並べ替え',
          () => Navigator.push<void>(
            context,
            MaterialPageRoute(
              builder: (_) => SubcategoryEditorScreen(
                controller: controller,
                category: category,
              ),
            ),
          ),
        ),
        (
          Icons.palette,
          '色を変更',
          () => changeColor(
            context,
            controller: controller,
            name: category,
            key: categoryKey(category),
          ),
        ),
        (
          Icons.delete,
          '削除',
          () => deleteWithConfirmation(
            context,
            controller: controller,
            name: category,
            isUsedBy: (item) => item.category == category,
            delete: () => controller.deleteCategory(category),
          ),
        ),
      ],
    );
  }
}
