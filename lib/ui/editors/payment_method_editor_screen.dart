import 'package:flutter/material.dart';

import '../../data/tag_colors.dart';
import '../../state/kakeibo_controller.dart';
import '../core/tag.dart';
import 'editor_scaffold.dart';

/// A screen that edits the payment methods.
class PaymentMethodEditorScreen extends StatelessWidget {
  final KakeiboController controller;

  const PaymentMethodEditorScreen({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    return EditorScaffold(
      controller: controller,
      title: '支払方法の編集',
      addLabel: '支払方法',
      onAdd: (context) => addWithPrompt(
        context,
        title: '支払方法の追加',
        existingNames: controller.repository?.paymentMethods ?? const [],
        add: controller.addPaymentMethod,
      ),
      emptyText: '支払方法がありません。右下のボタンから追加できます。',
      namesOf: (repository) => repository.paymentMethods,
      onReorder: controller.reorderPaymentMethods,
      buildEntry: (context, repository, paymentMethod, dragHandle) => ListTile(
        leading: CircleAvatar(
          radius: 12.0,
          backgroundColor: tagColor(
            repository.colors[paymentMethodKey(paymentMethod)],
          ),
        ),
        title: Text(paymentMethod),
        trailing: dragHandle,
        onTap: () => _showActions(context, paymentMethod),
      ),
    );
  }

  void _showActions(BuildContext context, String paymentMethod) {
    showActions(
      context,
      title: paymentMethod,
      actions: [
        (
          Icons.edit,
          '名前を変更',
          () => renameWithPrompt(
            context,
            oldName: paymentMethod,
            existingNames: controller.repository?.paymentMethods ?? const [],
            rename: (name) =>
                controller.renamePaymentMethod(paymentMethod, name),
          ),
        ),
        (
          Icons.palette,
          '色を変更',
          () => changeColor(
            context,
            controller: controller,
            name: paymentMethod,
            key: paymentMethodKey(paymentMethod),
          ),
        ),
        (
          Icons.delete,
          '削除',
          () => deleteWithConfirmation(
            context,
            controller: controller,
            name: paymentMethod,
            isUsedBy: (item) => item.paymentMethod == paymentMethod,
            delete: () => controller.deletePaymentMethod(paymentMethod),
          ),
        ),
      ],
    );
  }
}
