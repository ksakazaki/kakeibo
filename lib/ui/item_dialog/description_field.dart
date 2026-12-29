import 'package:flutter/material.dart';

import '../../data/item_repository.dart';
import '../core/item_summary.dart';

/// A text field that lists the past items matching its text.
class DescriptionField extends StatelessWidget {
  final TextEditingController controller;
  final FocusNode focusNode;

  /// Whether to put the cursor in this field when it first appears.
  final bool autofocus;
  final ItemRepository repository;
  final List<Suggestion> suggestions;
  final ValueChanged<Suggestion> onSuggestionSelected;

  const DescriptionField({
    super.key,
    required this.controller,
    required this.focusNode,
    this.autofocus = false,
    required this.repository,
    required this.suggestions,
    required this.onSuggestionSelected,
  });

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) => Autocomplete<Suggestion>(
        textEditingController: controller,
        focusNode: focusNode,
        displayStringForOption: (suggestion) => suggestion.description,
        optionsBuilder: (value) => matchSuggestions(suggestions, value.text),
        onSelected: onSuggestionSelected,
        optionsViewBuilder: (context, onSelected, options) => Align(
          alignment: Alignment.topLeft,
          child: Material(
            elevation: 4,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: constraints.maxWidth,
                maxHeight: 260,
              ),
              child: ListView(
                padding: EdgeInsets.zero,
                shrinkWrap: true,
                children: [
                  for (final option in options)
                    ListTile(
                      title: ItemSummary(
                        repository: repository,
                        description: option.description,
                        category: option.category,
                        subcategory: option.subcategory,
                        paymentMethod: option.paymentMethod,
                        amount: option.recurringAmount,
                      ),
                      minTileHeight: 40.0,
                      onTap: () => onSelected(option),
                    ),
                ],
              ),
            ),
          ),
        ),
        fieldViewBuilder: (context, controller, focusNode, onSubmitted) =>
            TextField(
              controller: controller,
              focusNode: focusNode,
              autofocus: autofocus,
              decoration: const InputDecoration(
                border: InputBorder.none,
                hintText: '内容',
                prefixIcon: Icon(Icons.edit),
              ),
              style: const TextStyle(fontSize: 20.0),
            ),
      ),
    );
  }
}
