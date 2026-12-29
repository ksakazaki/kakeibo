import 'package:flutter/material.dart';

/// The heading of a group of fields.
class Header extends StatelessWidget {
  final String label;

  const Header(this.label, {super.key});

  @override
  Widget build(BuildContext context) {
    return Text(
      label,
      style: const TextStyle(
        fontWeight: FontWeight.w700,
        color: Colors.blueGrey,
      ),
    );
  }
}
