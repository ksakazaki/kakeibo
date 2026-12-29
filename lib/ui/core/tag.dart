import 'package:flutter/material.dart';

/// The color of everything that hasn't been given one.
const defaultTagColor = Colors.blueGrey;

/// The color to draw for [rgb], given as 0xRRGGBB, or the default if null.
Color tagColor(int? rgb) =>
    rgb == null ? defaultTagColor : Color(0xFF000000 | rgb);

/// The text color that is easier to read on [background]: black or white.
Color foregroundOn(Color background) =>
    ThemeData.estimateBrightnessForColor(background) == Brightness.dark
    ? Colors.white
    : Colors.black87;

/// A small colored label.
class Tag extends StatelessWidget {
  final String label;
  final Color color;

  const Tag(this.label, this.color, {super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8.0),
      decoration: BoxDecoration(
        color: color,
        // Sets the tag apart from a card of the same color.
        border: Border.all(color: Colors.white),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 10.0,
          fontWeight: FontWeight.w700,
          color: foregroundOn(color),
        ),
      ),
    );
  }
}
