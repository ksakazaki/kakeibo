import 'package:flutter/material.dart';

import '../../data/item_repository.dart';
import '../../data/tag_colors.dart';
import 'amount.dart';
import 'member_icon.dart';
import 'tag.dart';

/// One line with an item's description, tags, amount and payer.
///
/// Its memo is on a second line, if it has one.
class ItemSummary extends StatelessWidget {
  /// The source of the tag colors.
  final ItemRepository repository;
  final String description;
  final String category;
  final String subcategory;
  final String paymentMethod;

  /// The amount, or null to leave it out.
  final int? amount;

  /// The person who paid, or an empty string if that isn't known.
  ///
  /// Null to leave out the icon.
  final String? payer;
  final String memo;

  const ItemSummary({
    super.key,
    required this.repository,
    required this.description,
    required this.category,
    required this.subcategory,
    required this.paymentMethod,
    this.amount,
    this.payer,
    this.memo = '',
  });

  @override
  Widget build(BuildContext context) {
    final mainLine = _buildMainLine();
    if (memo.isEmpty) return mainLine;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        mainLine,
        Text(
          memo,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 11.0, height: 1.3),
        ),
      ],
    );
  }

  Widget _buildMainLine() {
    final tags = _buildTags();
    return Row(
      children: [
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) => Row(
              children: [
                Flexible(
                  child: Text(
                    description,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                // Leaves room for the description on narrow screens.
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: constraints.maxWidth * 0.65,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (final tag in tags)
                        Flexible(
                          child: Padding(
                            padding: const EdgeInsets.only(left: 6.0),
                            child: tag,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        if (amount case final amount?) ...[
          const SizedBox(width: 8),
          Amount(amount),
        ],
        if (payer case final payer?)
          if (payer.isNotEmpty) ...[
            const SizedBox(width: 6),
            MemberIcon(
              payer,
              tagColor(repository.colors[memberKey(payer)]),
            ),
          ] else if (repository.members.isNotEmpty)
            // Keeps the amounts of all items aligned.
            const SizedBox(width: 6 + MemberIcon.size),
      ],
    );
  }

  List<Widget> _buildTags() {
    return [
      if (subcategory.isNotEmpty)
        Tag(subcategory, tagColor(repository.colors[categoryKey(category)])),
      if (paymentMethod.isNotEmpty)
        Tag(
          paymentMethod,
          tagColor(repository.colors[paymentMethodKey(paymentMethod)]),
        ),
    ];
  }
}
