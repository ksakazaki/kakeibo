import 'package:flutter/material.dart';

import '../../data/item.dart';
import '../../data/item_repository.dart';
import '../core/amount.dart';
import '../core/dialogs.dart';
import '../core/item_card.dart';
import '../core/item_summary.dart';
import 'amount_calculator.dart';
import 'amount_formatter.dart';
import 'date_field.dart';
import 'description_field.dart';
import 'header.dart';
import 'single_choice_scroll_view.dart';

/// A screen that adds an item, or edits an existing one.
///
/// Closes after saving, unless the user chooses to continue with another item.
class ItemDialogScreen extends StatefulWidget {
  final ItemRepository repository;

  /// The item to edit, or null to add one.
  final Item? editedItem;

  /// The values to start with. Those of [editedItem] unless given.
  final Item? initialItem;

  /// The payer to start with if there are no other values.
  final String defaultPayer;

  final ValueChanged<Item> onSave;

  /// Called to delete [editedItem]. Null hides the delete button.
  final VoidCallback? onDelete;

  const ItemDialogScreen({
    super.key,
    required this.repository,
    required this.onSave,
    this.editedItem,
    Item? initialItem,
    this.defaultPayer = '',
    this.onDelete,
  }) : initialItem = initialItem ?? editedItem;

  @override
  State<ItemDialogScreen> createState() => _ItemDialogScreenState();
}

class _ItemDialogScreenState extends State<ItemDialogScreen> {
  final _descriptionController = TextEditingController();
  final _descriptionFocusNode = FocusNode();
  final _amountController = TextEditingController();
  final _amountFocusNode = FocusNode();
  final _memoController = TextEditingController();

  /// Notifies when the user types something.
  late final _textChanges = Listenable.merge([
    _descriptionController,
    _amountController,
    _memoController,
  ]);

  late DateTime _date;
  bool _isIncome = false;
  String _category = '';
  String _subcategory = '';
  String _paymentMethod = '';
  late String _payer;

  @override
  void initState() {
    super.initState();
    _amountFocusNode.addListener(_onAmountFocusChanged);
    final item = widget.initialItem;
    _payer = item == null ? widget.defaultPayer : item.payer;
    _date = item?.date ?? DateUtils.dateOnly(DateTime.now());
    if (item != null) {
      _descriptionController.text = item.description;
      if (item.amount != 0) {
        _amountController.text = amountFormat.format(item.amount.abs());
      }
      _isIncome = item.amount > 0;
      _category = item.category;
      _subcategory = item.subcategory;
      _paymentMethod = item.paymentMethod;
      _memoController.text = item.memo;
    }
  }

  @override
  void dispose() {
    _descriptionController.dispose();
    _descriptionFocusNode.dispose();
    _amountFocusNode.dispose();
    _amountController.dispose();
    _memoController.dispose();
    super.dispose();
  }

  /// The entered amount, which is negative for an expense.
  int get _amount {
    final amount = calculateAmount(_amountController.text);
    return _isIncome ? amount : -amount;
  }

  /// Fills in the fields from [suggestion].
  ///
  /// Fills in the amount only if it is a recurring one. Leaves the payer and
  /// the memo alone: past items may have been paid by someone else, and a memo
  /// is about one item only.
  void _applySuggestion(Suggestion suggestion) {
    final recurringAmount = suggestion.recurringAmount;
    if (recurringAmount != null) {
      _amountController.text = amountFormat.format(recurringAmount.abs());
    }
    setState(() {
      _isIncome = (recurringAmount ?? suggestion.latestAmount) > 0;
      _category = suggestion.category;
      _subcategory = suggestion.subcategory;
      _paymentMethod = suggestion.paymentMethod;
    });
  }

  void _saveAndClose() {
    final item = _readItem();
    if (item == null) return;
    widget.onSave(item);
    Navigator.pop(context);
  }

  /// Saves the item and starts over, with the same date and payer.
  void _saveAndContinue() {
    final item = _readItem();
    if (item == null) return;
    widget.onSave(item);

    _descriptionController.clear();
    _amountController.clear();
    _memoController.clear();
    setState(() {
      _isIncome = false;
      _category = '';
      _subcategory = '';
      _paymentMethod = '';
    });
    _descriptionFocusNode.requestFocus();
    final name = item.description.isEmpty ? item.category : item.description;
    showMessage(
      context,
      '「$name」を追加しました。',
      duration: const Duration(seconds: 2),
    );
  }

  /// The item as entered, or null after telling the user what is missing.
  Item? _readItem() {
    if (_amount == 0) {
      showMessage(context, '金額を入力してください。');
      return null;
    }
    if (_category.isEmpty) {
      showMessage(context, 'カテゴリを選択してください。');
      return null;
    }
    return Item(
      date: _date,
      description: _descriptionController.text.trim(),
      category: _category,
      subcategory: _subcategory,
      amount: _amount,
      paymentMethod: _paymentMethod,
      payer: _payer,
      memo: _memoController.text.trim(),
    );
  }

  Future<void> _delete() async {
    final confirmed = await confirm(
      context,
      title: 'データの削除',
      message: 'このデータをスプレッドシートから削除しますか？',
      confirmLabel: '削除',
    );
    if (!confirmed || !mounted) return;
    widget.onDelete!();
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final isNew = widget.editedItem == null;
    return Scaffold(
      appBar: AppBar(
        title: Text(isNew ? '追加' : '編集'),
        actions: [
          if (isNew)
            TextButton(
              onPressed: _saveAndContinue,
              child: const Text('続けて追加'),
            ),
          if (widget.onDelete != null)
            IconButton(
              icon: const Icon(Icons.delete),
              tooltip: '削除',
              onPressed: _delete,
            ),
          IconButton(
            icon: const Icon(Icons.check),
            tooltip: '保存',
            onPressed: _saveAndClose,
          ),
        ],
      ),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (_, constraints) => Column(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  child: _buildForm(),
                ),
              ),
              ListenableBuilder(
                listenable: _textChanges,
                builder: (_, _) => _buildPreview(),
              ),
              ListenableBuilder(
                listenable: _amountFocusNode,
                builder: (_, _) => _amountFocusNode.hasFocus
                    ? AmountCalculator(
                        controller: _amountController,
                        maxHeight: constraints.maxHeight / 2,
                        onClosed: _amountFocusNode.unfocus,
                      )
                    : const SizedBox.shrink(),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _onAmountFocusChanged() {
    if (!_amountFocusNode.hasFocus) showResult(_amountController);
  }

  Widget _buildForm() {
    final repository = widget.repository;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SegmentedButton<bool>(
          segments: const [
            ButtonSegment(value: false, label: Text('支出')),
            ButtonSegment(value: true, label: Text('収入')),
          ],
          selected: {_isIncome},
          onSelectionChanged: (selection) =>
              setState(() => _isIncome = selection.single),
        ),
        DateField(
          date: _date,
          onChanged: (date) => setState(() => _date = date),
        ),
        DescriptionField(
          controller: _descriptionController,
          focusNode: _descriptionFocusNode,
          autofocus: widget.editedItem == null,
          repository: repository,
          suggestions: repository.suggestions,
          onSuggestionSelected: _applySuggestion,
        ),
        TextField(
          controller: _amountController,
          focusNode: _amountFocusNode,
          decoration: const InputDecoration(
            border: InputBorder.none,
            hintText: '金額',
            prefixIcon: Icon(Icons.currency_yen),
          ),
          style: const TextStyle(fontSize: 20.0),
          // The calculator takes its place. A physical keyboard still works.
          keyboardType: TextInputType.none,
          inputFormatters: [AmountFormatter()],
        ),
        TextField(
          controller: _memoController,
          decoration: const InputDecoration(
            border: InputBorder.none,
            hintText: 'メモ',
            prefixIcon: Icon(Icons.notes),
          ),
          style: const TextStyle(fontSize: 20.0),
        ),
        const Divider(),
        const Header('カテゴリ'),
        if (repository.categories.isEmpty)
          const Text('カテゴリがありません。メニューの「カテゴリの編集」から追加してください。'),
        SingleChoiceScrollView(
          labels: repository.categories.keys.toList(),
          selectedLabel: _category,
          onSelected: (category) => setState(() {
            if (category != _category) _subcategory = '';
            _category = category;
          }),
        ),
        if (_category.isNotEmpty) ...[
          SingleChoiceScrollView(
            labels: repository.categories[_category] ?? const [],
            selectedLabel: _subcategory,
            onSelected: (subcategory) =>
                setState(() => _subcategory = subcategory),
          ),
          ListenableBuilder(
            listenable: _amountController,
            builder: (_, _) => Text(_categorySumText()),
          ),
        ],
        const Divider(),
        const Header('支払方法'),
        SingleChoiceScrollView(
          labels: repository.paymentMethods,
          selectedLabel: _paymentMethod,
          onSelected: (paymentMethod) =>
              setState(() => _paymentMethod = paymentMethod),
        ),
        if (repository.members.isNotEmpty || _payer.isNotEmpty) ...[
          const Divider(),
          const Header('なまえ'),
          SingleChoiceScrollView(
            labels: repository.members,
            selectedLabel: _payer,
            // Tapping the selected name again clears it.
            onSelected: (name) =>
                setState(() => _payer = name == _payer ? '' : name),
          ),
        ],
      ],
    );
  }

  Widget _buildPreview() {
    return ItemCard(
      ItemSummary(
        repository: widget.repository,
        description: _descriptionController.text,
        category: _category,
        subcategory: _subcategory,
        paymentMethod: _paymentMethod,
        amount: _amount,
        payer: _payer,
        memo: _memoController.text.trim(),
      ),
    );
  }

  /// The month's total for the category, as it will be after saving.
  String _categorySumText() {
    final sum =
        _amount +
        widget.repository.categorySum(
          yearMonthOf(_date),
          _category,
          excluding: widget.editedItem,
        );
    return '${_date.month}月の$_category: ${amountFormat.format(sum)}';
  }
}
