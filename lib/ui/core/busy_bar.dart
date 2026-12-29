import 'package:flutter/material.dart';

/// A thin progress bar for the bottom of an [AppBar].
///
/// Takes up the same space when it isn't shown, so that nothing jumps.
class BusyBar extends StatelessWidget implements PreferredSizeWidget {
  static const _height = 2.0;

  final bool isBusy;

  const BusyBar({super.key, required this.isBusy});

  @override
  Size get preferredSize => const Size.fromHeight(_height);

  @override
  Widget build(BuildContext context) {
    return isBusy
        ? const LinearProgressIndicator(minHeight: _height)
        : const SizedBox(height: _height);
  }
}
