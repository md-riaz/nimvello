import 'package:material_ui/material_ui.dart';

/// An expansion section with room for floating form field labels.
class ExpansionSection extends StatelessWidget {
  /// Creates an expansion section.
  const ExpansionSection({
    super.key,
    required this.title,
    required this.children,
    this.initiallyExpanded = false,
    this.childrenPadding = const EdgeInsets.fromLTRB(16, 24, 16, 16),
    this.leading,
    this.trailing,
    this.onExpansionChanged,
  });

  /// Section heading.
  final Widget title;

  /// Section content.
  final List<Widget> children;

  /// Whether the section starts open.
  final bool initiallyExpanded;

  /// Padding around section content. A 24 pixel top inset protects floating labels.
  final EdgeInsetsGeometry childrenPadding;

  /// Optional leading widget.
  final Widget? leading;

  /// Optional trailing widget.
  final Widget? trailing;

  /// Called when the section opens or closes.
  final ValueChanged<bool>? onExpansionChanged;

  @override
  Widget build(BuildContext context) => ExpansionTile(
    title: title,
    leading: leading,
    trailing: trailing,
    initiallyExpanded: initiallyExpanded,
    onExpansionChanged: onExpansionChanged,
    childrenPadding: childrenPadding,
    clipBehavior: Clip.none,
    children: children,
  );
}
