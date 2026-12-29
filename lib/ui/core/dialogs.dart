import 'package:flutter/material.dart';

import '../../data/kakeibo_exception.dart';

/// Shows [message] at the bottom of the screen, in place of any other.
void showMessage(
  BuildContext context,
  String message, {
  Duration duration = const Duration(seconds: 6),
}) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message), duration: duration));
}

/// Runs [action] and shows a message if it fails.
///
/// Returns whether it succeeded.
Future<bool> runAndReport(
  BuildContext context,
  Future<void> Function() action,
) async {
  try {
    await action();
    return true;
  } on KakeiboException catch (e) {
    if (context.mounted) showMessage(context, e.message);
    return false;
  }
}

/// Asks the user to confirm something. Returns whether they did.
Future<bool> confirm(
  BuildContext context, {
  required String title,
  required String message,
  required String confirmLabel,
}) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('キャンセル'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context, true),
          child: Text(confirmLabel),
        ),
      ],
    ),
  );
  return confirmed ?? false;
}

/// Asks for a name, which can't be blank.
///
/// The function [validate] can return a message to refuse a name. Returns null
/// if the user cancels.
Future<String?> promptForName(
  BuildContext context, {
  required String title,
  required String confirmLabel,
  String initialValue = '',
  String? Function(String name)? validate,
}) => showDialog<String>(
  context: context,
  builder: (_) => _NameDialog(
    title: title,
    confirmLabel: confirmLabel,
    initialValue: initialValue,
    validate: validate,
  ),
);

class _NameDialog extends StatefulWidget {
  final String title;
  final String confirmLabel;
  final String initialValue;
  final String? Function(String name)? validate;

  const _NameDialog({
    required this.title,
    required this.confirmLabel,
    required this.initialValue,
    required this.validate,
  });

  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  final _formKey = GlobalKey<FormState>();
  late final _controller = TextEditingController(text: widget.initialValue);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    if (!_formKey.currentState!.validate()) return;
    Navigator.pop(context, _controller.text.trim());
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: Form(
        key: _formKey,
        child: TextFormField(
          controller: _controller,
          autofocus: true,
          onFieldSubmitted: (_) => _submit(),
          validator: (value) {
            final name = value?.trim() ?? '';
            if (name.isEmpty) return '名前を入力してください';
            return widget.validate?.call(name);
          },
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('キャンセル'),
        ),
        TextButton(onPressed: _submit, child: Text(widget.confirmLabel)),
      ],
    );
  }
}
