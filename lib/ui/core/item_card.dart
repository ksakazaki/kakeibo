import 'package:flutter/material.dart';

import '../../data/tag_colors.dart';
import 'item_summary.dart';
import 'tag.dart';

/// An item on a card in the color of its category.
///
/// The card has the normal color if the category has none.
class ItemCard extends StatelessWidget {
  final ItemSummary summary;
  final VoidCallback? onTap;

  const ItemCard(this.summary, {super.key, this.onTap});

  @override
  Widget build(BuildContext context) {
    final rgb = summary.repository.colors[categoryKey(summary.category)];
    final color = rgb == null ? null : tagColor(rgb);
    return Card(
      color: color,
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        title: summary,
        textColor: color == null ? null : foregroundOn(color),
        minTileHeight: 3.0,
        minVerticalPadding: 3.0,
        onTap: onTap,
      ),
    );
  }
}
