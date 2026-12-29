import 'package:flutter/material.dart';

/// A row of chips of which one can be selected.
///
/// Scrolls to the selected chip at first, and when the selection changes.
class SingleChoiceScrollView extends StatefulWidget {
  /// The labels to choose from, each of which is different.
  final List<String> labels;

  /// The selected label, or an empty string if there is none.
  final String selectedLabel;
  final ValueChanged<String> onSelected;

  const SingleChoiceScrollView({
    super.key,
    required this.labels,
    required this.selectedLabel,
    required this.onSelected,
  });

  @override
  State<SingleChoiceScrollView> createState() => _SingleChoiceScrollViewState();
}

class _SingleChoiceScrollViewState extends State<SingleChoiceScrollView> {
  final _chipKeys = <String, GlobalKey>{};

  @override
  void initState() {
    super.initState();
    _scrollToSelection();
  }

  @override
  void didUpdateWidget(SingleChoiceScrollView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.selectedLabel != oldWidget.selectedLabel) {
      _scrollToSelection(duration: const Duration(milliseconds: 200));
    }
  }

  /// Scrolls the selected chip to the middle, as far as possible.
  void _scrollToSelection({Duration duration = Duration.zero}) {
    // The chip has no position before it has been laid out.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final chipContext = _chipKeys[widget.selectedLabel]?.currentContext;
      if (!mounted || chipContext == null) return;
      // Scrollable.ensureVisible would scroll the form around this row as well.
      Scrollable.of(chipContext).position.ensureVisible(
        chipContext.findRenderObject()!,
        alignment: 0.5,
        duration: duration,
        curve: Curves.easeOut,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final labels = widget.labels;
    final selectedLabel = widget.selectedLabel;
    // A past item can have a value that has since been removed from the sheet.
    final isUnlisted =
        selectedLabel.isNotEmpty && !labels.contains(selectedLabel);
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Wrap(
        spacing: 5.0,
        children: [
          for (final label in [...labels, if (isUnlisted) selectedLabel])
            ChoiceChip(
              key: _chipKeys.putIfAbsent(label, GlobalKey.new),
              label: Text(label),
              padding: EdgeInsets.zero,
              selected: label == selectedLabel,
              onSelected: (_) => widget.onSelected(label),
            ),
        ],
      ),
    );
  }
}
