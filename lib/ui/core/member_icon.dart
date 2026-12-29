import 'package:flutter/material.dart';

import 'tag.dart';

/// A circle with the first character of a person's name.
class MemberIcon extends StatelessWidget {
  static const size = 20.0;

  final String name;
  final Color color;

  const MemberIcon(this.name, this.color, {super.key});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: name,
      excludeSemantics: true,
      child: Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: color,
          shape: BoxShape.circle,
          // Sets the icon apart from a card of the same color.
          border: Border.all(color: Colors.white),
        ),
        child: Text(
          name.characters.first,
          style: TextStyle(
            fontSize: 11.0,
            height: 1.0,
            fontWeight: FontWeight.w700,
            color: foregroundOn(color),
          ),
        ),
      ),
    );
  }
}
