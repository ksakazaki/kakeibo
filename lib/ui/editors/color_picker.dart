import 'package:flutter/material.dart';

import '../../data/tag_colors.dart';
import '../core/tag.dart';

/// The colors to choose from, as 0xRRGGBB.
///
/// They range from red to violet. Neighbors also differ in brightness, so that
/// each one is easy to tell apart.
const _palette = [
  0xB7162D, // Cherry.
  0xE95145, // Coral.
  0xAC4A1E, // Rust.
  0xE36B02, // Orange.
  0x9B682B, // Caramel.
  0xF4AB00, // Amber.
  0xA18712, // Mustard.
  0xB5CB33, // Lime.
  0x616D22, // Olive.
  0x489923, // Leaf.
  0x126635, // Forest.
  0x0A9675, // Jade.
  0x017272, // Teal.
  0x0394C7, // Sky.
  0x166DAF, // Ocean.
  0x4170E9, // Cobalt.
  0x2A408D, // Navy.
  0x8A73D2, // Lavender.
  0x7840D1, // Violet.
  0x6F3486, // Plum.
];

/// Asks for a color, given as 0xRRGGBB. The [current] one is marked.
///
/// The result is null if the user cancels, and its `rgb` is null if they go
/// back to the default color.
Future<({int? rgb})?> pickColor(
  BuildContext context, {
  required String title,
  int? current,
}) => showDialog<({int? rgb})>(
  context: context,
  builder: (context) => AlertDialog(
    title: Text(title),
    content: SingleChildScrollView(
      child: Wrap(
        spacing: 8.0,
        runSpacing: 8.0,
        children: [
          for (final rgb in _palette)
            _Swatch(
              rgb: rgb,
              isSelected: rgb == current,
              onTap: () => Navigator.pop(context, (rgb: rgb)),
            ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context, (rgb: null)),
        child: const Text('既定の色に戻す'),
      ),
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('キャンセル'),
      ),
    ],
  ),
);

/// A color to choose.
class _Swatch extends StatelessWidget {
  final int rgb;
  final bool isSelected;
  final VoidCallback onTap;

  const _Swatch({
    required this.rgb,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final color = tagColor(rgb);
    return Semantics(
      button: true,
      selected: isSelected,
      label: formatHexColor(rgb),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: CircleAvatar(
          radius: 22.0,
          backgroundColor: color,
          child: isSelected
              ? Icon(Icons.check, color: foregroundOn(color))
              : null,
        ),
      ),
    );
  }
}
