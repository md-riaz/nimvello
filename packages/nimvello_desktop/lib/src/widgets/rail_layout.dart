import 'dart:math' as math;

import 'package:flutter/widgets.dart';

/// A fixed navigation rail beside a body that fills the rest of the window.
///
/// The rail fills the available height, keeps [railFooter] at its bottom edge,
/// and scrolls when the window is too short for its content. It does this
/// without `IntrinsicHeight`, so resizing the window does not measure the rail
/// twice, and a rail whose width did not change is not laid out again.
///
/// The layout knows nothing about destinations or routes. Pass any widgets as
/// [rail] and keep navigation in your app.
///
/// ```dart
/// DesktopRailLayout(
///   rail: AppDestinations(selected: selected, onSelected: open),
///   railFooter: const AccountButton(),
///   body: pages[selected],
/// )
/// ```
class DesktopRailLayout extends StatelessWidget {
  const DesktopRailLayout({
    required this.rail,
    required this.body,
    this.railFooter,
    this.divider,
    this.railWidth = 80,
    this.maxRailTextScale = 1.5,
    super.key,
  }) : assert(railWidth > 0),
       assert(maxRailTextScale >= 1);

  /// Content at the top of the rail. It gets the full rail width and as much
  /// height as it asks for, so it must not contain `Expanded` or `Spacer`. Put
  /// what belongs at the bottom in [railFooter].
  final Widget rail;

  /// Content kept at the bottom of the rail while there is room for it, and
  /// placed after [rail] when the rail has to scroll.
  final Widget? railFooter;

  /// The main content. It gets the exact size left over, so a scrolling widget
  /// such as `ListView` can be passed directly.
  final Widget body;

  /// Placed between the rail and the body, such as a `VerticalDivider`.
  final Widget? divider;

  /// Rail width at the default text size.
  final double railWidth;

  /// How far the rail may widen to keep its labels readable when the user
  /// enlarges text. `1` keeps the rail at [railWidth].
  final double maxRailTextScale;

  @override
  Widget build(BuildContext context) {
    const textSize = 14.0;
    final textScale =
        MediaQuery.textScalerOf(context).scale(textSize) / textSize;
    final footer = railFooter;
    final divider = this.divider;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          width: railWidth * math.min(math.max(textScale, 1), maxRailTextScale),
          child: FocusTraversalGroup(
            child: LayoutBuilder(
              builder: (context, constraints) => SingleChildScrollView(
                primary: false,
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: constraints.maxHeight),
                  // The minimum height leaves the column free space to put
                  // between its children, which no intrinsic pass is needed
                  // for.
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [rail, ?footer],
                  ),
                ),
              ),
            ),
          ),
        ),
        ?divider,
        Expanded(child: FocusTraversalGroup(child: body)),
      ],
    );
  }
}
