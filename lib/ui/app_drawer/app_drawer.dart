import 'package:flutter/material.dart';

import '../../config.dart';
import '../../data/google_drive_client.dart';
import '../../data/item_filter.dart';
import '../../data/item_repository.dart';
import '../../data/tag_colors.dart';
import '../core/tag.dart';

/// The menu: the spreadsheets, what to show of them, and ways to edit them.
class AppDrawer extends StatelessWidget {
  final String email;
  final List<SpreadsheetFileInfo> files;
  final SpreadsheetFileInfo? selectedFile;

  /// The content of [selectedFile], or null if it hasn't been loaded.
  final ItemRepository? repository;
  final ItemFilter filter;

  /// The sections that are open.
  ///
  /// This widget updates the set when the user opens or closes one.
  final Set<FilterField> expandedSections;
  final ValueChanged<SpreadsheetFileInfo> onFileTapped;
  final VoidCallback onNewFileTapped;
  final VoidCallback onRefreshTapped;
  final void Function(FilterField field, String value) onFilterTapped;
  final VoidCallback onEditCategoriesTapped;
  final VoidCallback onEditPaymentMethodsTapped;
  final VoidCallback onEditMembersTapped;
  final VoidCallback onShareTapped;
  final VoidCallback onSignOutTapped;

  const AppDrawer({
    super.key,
    required this.email,
    required this.files,
    required this.selectedFile,
    required this.repository,
    required this.filter,
    required this.expandedSections,
    required this.onFileTapped,
    required this.onNewFileTapped,
    required this.onRefreshTapped,
    required this.onFilterTapped,
    required this.onEditCategoriesTapped,
    required this.onEditPaymentMethodsTapped,
    required this.onEditMembersTapped,
    required this.onShareTapped,
    required this.onSignOutTapped,
  });

  @override
  Widget build(BuildContext context) {
    void closeAnd(VoidCallback action) {
      Navigator.pop(context);
      action();
    }

    return Drawer(
      // The same as that of the strip in web/index.html.
      backgroundColor: Theme.of(context).colorScheme.surface,
      child: SafeArea(
        // On iOS, that strip covers the top 12 pixels of the web version.
        minimum: const EdgeInsets.only(top: 12.0),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16.0, 8.0, 16.0, 0.0),
          children: [
            for (final file in files)
              ListTile(
                title: Text(file.fileName),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(40.0),
                ),
                selected: file.spreadsheetId == selectedFile?.spreadsheetId,
                selectedTileColor: Colors.blue[100],
                dense: true,
                onTap: () => closeAnd(() => onFileTapped(file)),
              ),
            ListTile(
              title: const Text('新しいかけいぼの作成'),
              leading: const Icon(Icons.add),
              dense: true,
              onTap: () => closeAnd(onNewFileTapped),
            ),
            const Divider(),
            ListTile(
              title: const Text('更新'),
              leading: const Icon(Icons.refresh),
              dense: true,
              onTap: () => closeAnd(onRefreshTapped),
            ),
            if (repository case final repository?) ...[
              const Divider(),
              _buildSection(
                repository,
                FilterField.category,
                title: 'カテゴリ',
                editLabel: 'カテゴリの編集',
                onEdit: () => closeAnd(onEditCategoriesTapped),
              ),
              _buildSection(
                repository,
                FilterField.paymentMethod,
                title: '支払方法',
                editLabel: '支払方法の編集',
                onEdit: () => closeAnd(onEditPaymentMethodsTapped),
              ),
              _buildSection(
                repository,
                FilterField.member,
                title: '名前',
                editLabel: '名前の編集',
                onEdit: () => closeAnd(onEditMembersTapped),
              ),
              const Divider(),
              ListTile(
                title: const Text('ほかの人と共有'),
                subtitle: const Text('スプレッドシートを開いて共有します'),
                leading: const Icon(Icons.person_add),
                dense: true,
                onTap: () => closeAnd(onShareTapped),
              ),
            ],
            const Divider(),
            ListTile(
              title: const Text('ログアウト'),
              subtitle: Text(email),
              leading: const Icon(Icons.logout),
              dense: true,
              onTap: () => closeAnd(onSignOutTapped),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 16.0),
              child: Text(
                'バージョン $appVersion',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Builds a collapsible list of the values of [field], each with a checkbox.
  Widget _buildSection(
    ItemRepository repository,
    FilterField field, {
    required String title,
    required String editLabel,
    required VoidCallback onEdit,
  }) {
    final names = repository.namesOf(field);
    final hiddenCount = names
        .where((name) => filter.isHidden(field, name))
        .length;
    return ExpansionTile(
      key: ValueKey(field),
      title: Text(title),
      // Also tells the user about hidden items while the section is closed.
      subtitle: hiddenCount == 0 ? null : Text('$hiddenCount件を非表示'),
      dense: true,
      shape: const Border(),
      initiallyExpanded: expandedSections.contains(field),
      onExpansionChanged: (isExpanded) => isExpanded
          ? expandedSections.add(field)
          : expandedSections.remove(field),
      children: [
        for (final name in names)
          CheckboxListTile(
            title: Text(name),
            value: !filter.isHidden(field, name),
            activeColor: tagColor(
              repository.colors[switch (field) {
                FilterField.category => categoryKey(name),
                FilterField.paymentMethod => paymentMethodKey(name),
                FilterField.member => memberKey(name),
              }],
            ),
            controlAffinity: ListTileControlAffinity.leading,
            dense: true,
            onChanged: (_) => onFilterTapped(field, name),
          ),
        ListTile(
          title: Text(editLabel),
          leading: const Icon(Icons.edit),
          dense: true,
          onTap: onEdit,
        ),
      ],
    );
  }
}
