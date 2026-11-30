import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// A unified right-click (`onSecondaryTapDown`) and touch long-press
/// (`onLongPressStart`) context menu wrapper.
///
/// Uses [showMenu] positioned against `Overlay.of(context)` so the menu anchors
/// accurately to the pointer or touch coordinates at any window width.
class ContextMenuRegion<T> extends StatefulWidget {
  /// The widget that triggers the context menu on secondary tap or long press.
  final Widget child;

  /// Static menu entries to display. Provide either [items] or [itemBuilder].
  final List<PopupMenuEntry<T>>? items;

  /// Lazy menu entry builder, called when the menu opens. Takes precedence
  /// over [items] if both are provided.
  final List<PopupMenuEntry<T>> Function(BuildContext context)? itemBuilder;

  /// Called when the user selects a menu item.
  final ValueChanged<T>? onSelected;

  /// Called when the menu is dismissed without selecting an item.
  final VoidCallback? onCanceled;

  /// Whether context menu gestures are active. Defaults to `true`.
  final bool enabled;

  /// Label for the semantic action that opens the menu, when enabled.
  final String? semanticLabel;

  /// Creates a context menu region.
  const ContextMenuRegion({
    super.key,
    required this.child,
    this.items,
    this.itemBuilder,
    this.onSelected,
    this.onCanceled,
    this.enabled = true,
    this.semanticLabel,
  }) : assert(
         items != null || itemBuilder != null,
         'ContextMenuRegion requires either items or itemBuilder.',
       );

  @override
  State<ContextMenuRegion<T>> createState() => _ContextMenuRegionState<T>();
}

class _ContextMenuRegionState<T> extends State<ContextMenuRegion<T>> {
  Future<void> _showAt(Offset globalPosition) async {
    if (!widget.enabled) return;
    final menuItems =
        widget.itemBuilder?.call(context) ?? widget.items ?? const [];
    if (menuItems.isEmpty) return;

    final overlay =
        Overlay.of(context).context.findRenderObject() as RenderBox?;
    if (overlay == null) return;
    final localPosition = overlay.globalToLocal(globalPosition);
    final position = RelativeRect.fromRect(
      Rect.fromPoints(localPosition, localPosition),
      Offset.zero & overlay.size,
    );
    final focus = FocusManager.instance.primaryFocus;
    final selected = await showMenu<T>(
      context: context,
      position: position,
      items: menuItems,
    );
    if (mounted && focus?.canRequestFocus == true) focus!.requestFocus();
    if (selected != null) {
      widget.onSelected?.call(selected);
    } else {
      widget.onCanceled?.call();
    }
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (!widget.enabled || event is! KeyDownEvent) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    if (key != LogicalKeyboardKey.contextMenu &&
        !(key == LogicalKeyboardKey.f10 &&
            HardwareKeyboard.instance.isShiftPressed)) {
      return KeyEventResult.ignored;
    }
    final focusedBox = FocusManager.instance.primaryFocus?.context
        ?.findRenderObject();
    final box =
        focusedBox is RenderBox && focusedBox.attached && focusedBox.hasSize
        ? focusedBox
        : context.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return KeyEventResult.ignored;
    _showAt(box.localToGlobal(box.size.center(Offset.zero)));
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final child = GestureDetector(
      behavior: HitTestBehavior.opaque,
      onSecondaryTapDown: widget.enabled
          ? (details) => _showAt(details.globalPosition)
          : null,
      onLongPressStart: widget.enabled
          ? (details) => _showAt(details.globalPosition)
          : null,
      child: widget.child,
    );
    final labeled = widget.semanticLabel == null || !widget.enabled
        ? child
        : Semantics(
            customSemanticsActions: {
              CustomSemanticsAction(label: widget.semanticLabel!): () =>
                  _showAt(_center),
            },
            child: child,
          );
    return Focus(skipTraversal: true, onKeyEvent: _onKey, child: labeled);
  }

  Offset get _center {
    final box = context.findRenderObject() as RenderBox;
    return box.localToGlobal(box.size.center(Offset.zero));
  }
}
