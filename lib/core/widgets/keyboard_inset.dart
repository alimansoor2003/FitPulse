import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Lifts [child] above the soft keyboard, or above the phone's navigation bar
/// while the keyboard is closed.
///
/// The keyboard height changes on every frame of its slide, and reading it
/// rebuilds the reader each time. Doing that read here, rather than in the
/// sheet's own build method, means only this padding rebuilds: [child] is the
/// same widget instance from frame to frame, so Flutter skips it.
class KeyboardInset extends StatelessWidget {
  const KeyboardInset({
    super.key,
    required this.child,
    this.horizontal = 16,
    this.bottom = 16,
  });

  final Widget child;
  final double horizontal;

  /// Gap kept below [child], above the keyboard or the navigation bar.
  final double bottom;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(
        left: horizontal,
        right: horizontal,
        // The larger of the two, not the sum: an open keyboard's height
        // already includes the navigation bar.
        bottom: math.max(
              MediaQuery.viewInsetsOf(context).bottom,
              MediaQuery.viewPaddingOf(context).bottom,
            ) +
            bottom,
      ),
      child: child,
    );
  }
}
