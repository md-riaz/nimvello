import 'package:material_ui/material_ui.dart';

import 'surface_card.dart';

/// Content that is edge-to-edge on compact screens and carded on wider ones.
class AdaptiveCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry? padding;
  final double elevation;
  final Color? color;
  final BorderSide? borderSide;

  const AdaptiveCard({
    super.key,
    required this.child,
    this.padding,
    this.elevation = 0,
    this.color,
    this.borderSide,
  });

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      if (constraints.maxWidth < 600) {
        return padding == null
            ? child
            : Padding(padding: padding!, child: child);
      }
      return SurfaceCard(
        padding: padding,
        elevation: elevation,
        color: color,
        borderSide: borderSide,
        child: child,
      );
    },
  );
}
