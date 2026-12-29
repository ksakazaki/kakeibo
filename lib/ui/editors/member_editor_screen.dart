import 'package:flutter/material.dart';

import '../../data/tag_colors.dart';
import '../../state/kakeibo_controller.dart';
import '../core/member_icon.dart';
import '../core/tag.dart';
import 'editor_scaffold.dart';

/// A screen that edits the names that can be chosen as the person who paid.
class MemberEditorScreen extends StatelessWidget {
  final KakeiboController controller;

  const MemberEditorScreen({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    return EditorScaffold(
      controller: controller,
      title: '名前の編集',
      addLabel: '名前',
      onAdd: _add,
      emptyText: 'かけいぼを一緒に使う人の名前を追加すると、支払った人を記録できます。',
      namesOf: (repository) => repository.members,
      onReorder: controller.reorderMembers,
      buildEntry: (context, repository, member, dragHandle) => ListTile(
        leading: MemberIcon(
          member,
          tagColor(repository.colors[memberKey(member)]),
        ),
        title: Text(member),
        subtitle: member == controller.myName
            ? const Text('この端末を使う人')
            : null,
        trailing: dragHandle,
        onTap: () => _showActions(context, member),
      ),
    );
  }

  Future<void> _add(BuildContext context) async {
    final isSupported = await ensureNamesAndColors(context, controller);
    if (!isSupported || !context.mounted) return;
    await addWithPrompt(
      context,
      title: '名前の追加',
      existingNames: controller.repository?.members ?? const [],
      add: controller.addMember,
    );
  }

  void _showActions(BuildContext context, String member) {
    showActions(
      context,
      title: member,
      actions: [
        (Icons.person, 'この端末を使う人にする', () => controller.setMyName(member)),
        (
          Icons.edit,
          '名前を変更',
          () => renameWithPrompt(
            context,
            oldName: member,
            existingNames: controller.repository?.members ?? const [],
            rename: (name) => controller.renameMember(member, name),
          ),
        ),
        (
          Icons.palette,
          '色を変更',
          () => changeColor(
            context,
            controller: controller,
            name: member,
            key: memberKey(member),
          ),
        ),
        (
          Icons.delete,
          '削除',
          () => deleteWithConfirmation(
            context,
            controller: controller,
            name: member,
            isUsedBy: (item) => item.payer == member,
            delete: () => controller.deleteMember(member),
          ),
        ),
      ],
    );
  }
}
