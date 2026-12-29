import 'package:flutter/material.dart';

import '../../data/item_repository.dart';
import '../../data/monthly_summary.dart';
import '../core/amount.dart';
import 'summary_table.dart';

/// A panel at the bottom of the screen with the summary of one month.
///
/// Shows only its title at first. The user pulls it up, or taps the title, to
/// see the income and expenses by category, subcategory and member. It covers
/// all items, including those that are hidden in the list.
class MonthlySummarySheet extends StatefulWidget {
  final ItemRepository repository;
  final YearMonth month;

  /// The height that this panel takes up when it is pulled up all the way.
  final double maxHeight;

  const MonthlySummarySheet({
    super.key,
    required this.repository,
    required this.month,
    required this.maxHeight,
  });

  /// The height of the part that is always visible.
  static double collapsedHeightOf(BuildContext context) =>
      32.0 + MediaQuery.textScalerOf(context).scale(24.0);

  @override
  State<MonthlySummarySheet> createState() => _MonthlySummarySheetState();
}

class _MonthlySummarySheetState extends State<MonthlySummarySheet> {
  static const _maxSize = 1.0;

  final _controller = DraggableScrollableController();

  /// Whether more than the title is visible.
  bool _isOpen = false;

  /// The size when collapsed, as a fraction of the maximum height.
  double get _minSize {
    final collapsedHeight = MonthlySummarySheet.collapsedHeightOf(context);
    return (collapsedHeight / widget.maxHeight).clamp(0.0, _maxSize);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _animateTo(double size) {
    _controller.animateTo(
      size,
      duration: const Duration(milliseconds: 250),
      curve: Curves.easeOut,
    );
  }

  bool _onSizeChanged(DraggableScrollableNotification notification) {
    final isOpen = notification.extent > notification.minExtent;
    if (isOpen != _isOpen) setState(() => _isOpen = isOpen);
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final summary = MonthlySummary.of(widget.repository, widget.month);
    final minSize = _minSize;
    return PopScope(
      // The back button closes this panel before it closes the app.
      canPop: !_isOpen,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _animateTo(minSize);
      },
      child: NotificationListener<DraggableScrollableNotification>(
        onNotification: _onSizeChanged,
        child: DraggableScrollableSheet(
          controller: _controller,
          initialChildSize: minSize,
          minChildSize: minSize,
          maxChildSize: _maxSize,
          snap: true,
          builder: (context, scrollController) => Material(
            elevation: 8.0,
            clipBehavior: Clip.antiAlias,
            borderRadius: const BorderRadius.vertical(
              top: Radius.circular(16.0),
            ),
            child: CustomScrollView(
              controller: scrollController,
              slivers: [
                PinnedHeaderSliver(child: _buildTitle(summary)),
                SliverPadding(
                  padding: const EdgeInsets.only(bottom: 16.0),
                  sliver: SliverToBoxAdapter(
                    child: SummaryTable(
                      repository: widget.repository,
                      summary: summary,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTitle(MonthlySummary summary) {
    final style = Theme.of(context).textTheme.titleMedium;
    return Material(
      child: InkWell(
        onTap: () => _animateTo(_isOpen ? _minSize : _maxSize),
        child: SizedBox(
          height: MonthlySummarySheet.collapsedHeightOf(context),
          child: Column(
            children: [
              const SizedBox(height: 8.0),
              const _DragHandle(),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16.0),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text('${widget.month.month}月の集計', style: style),
                      ),
                      Text(
                        '収支 ${amountFormat.format(summary.balance())}',
                        style: style,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The bar that shows that the panel can be pulled up.
class _DragHandle extends StatelessWidget {
  const _DragHandle();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 32.0,
      height: 4.0,
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.outlineVariant,
        borderRadius: BorderRadius.circular(2.0),
      ),
    );
  }
}
