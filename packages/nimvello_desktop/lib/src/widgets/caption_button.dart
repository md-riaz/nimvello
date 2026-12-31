import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// The icon a [CaptionButton] draws.
enum CaptionButtonKind { minimize, maximize, restore, close, pin, pinned }

/// The button of a Flutter-drawn title bar. It needs no [Overlay].
class CaptionButton extends StatefulWidget {
  const CaptionButton({
    super.key,
    required this.label,
    required this.kind,
    required this.foreground,
    required this.height,
    required this.onPressed,
    this.isClose = false,
    this.toggled,
  });

  final String label;
  final CaptionButtonKind kind;
  final Color foreground;
  final double height;
  final VoidCallback onPressed;
  final bool isClose;

  /// The state of a toggle button, or `null` for any other button.
  final bool? toggled;

  @override
  State<CaptionButton> createState() => _CaptionButtonState();
}

class _CaptionButtonState extends State<CaptionButton> {
  bool _hovered = false;
  bool _focused = false;
  bool _pressed = false;

  static final Map<ShortcutActivator, Intent> _shortcuts = {
    const SingleActivator(LogicalKeyboardKey.enter): const ActivateIntent(),
    const SingleActivator(LogicalKeyboardKey.space): const ActivateIntent(),
  };

  @override
  Widget build(BuildContext context) {
    final active = _hovered || _focused;
    final Color bg;
    final Color iconColor;
    if (widget.isClose) {
      if (_pressed) {
        bg = const Color(0xFFB3261E);
        iconColor = const Color(0xFFFFFFFF);
      } else if (active) {
        bg = const Color(0xFFC42B1C);
        iconColor = const Color(0xFFFFFFFF);
      } else {
        bg = const Color(0x00000000);
        iconColor = widget.foreground;
      }
    } else {
      if (_pressed) {
        bg = widget.foreground.withValues(alpha: 0.14);
      } else if (active || widget.toggled == true) {
        bg = widget.foreground.withValues(alpha: 0.08);
      } else {
        bg = const Color(0x00000000);
      }
      iconColor = widget.foreground;
    }

    return Semantics(
      button: true,
      enabled: true,
      toggled: widget.toggled,
      label: widget.label,
      child: FocusableActionDetector(
        shortcuts: _shortcuts,
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) {
              widget.onPressed();
              return null;
            },
          ),
        },
        onShowHoverHighlight: (value) {
          if (_hovered != value) setState(() => _hovered = value);
        },
        onShowFocusHighlight: (value) {
          if (_focused != value) setState(() => _focused = value);
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (_) => setState(() => _pressed = true),
          onTapCancel: () => setState(() => _pressed = false),
          onTapUp: (_) => setState(() => _pressed = false),
          onTap: widget.onPressed,
          child: Container(
            width: 46,
            height: widget.height,
            decoration: BoxDecoration(
              color: bg,
              border: _focused
                  ? Border.all(
                      color: widget.foreground.withValues(alpha: 0.65),
                      width: 1.5,
                    )
                  : null,
            ),
            child: Center(
              child: CustomPaint(
                size: const Size(10, 10),
                painter: _CaptionIconPainter(widget.kind, iconColor),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CaptionIconPainter extends CustomPainter {
  const _CaptionIconPainter(this.kind, this.color);

  final CaptionButtonKind kind;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1.0
      ..style = PaintingStyle.stroke;

    switch (kind) {
      case CaptionButtonKind.minimize:
        final y = size.height / 2;
        canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
      case CaptionButtonKind.maximize:
        canvas.drawRect(
          Rect.fromLTWH(0.5, 0.5, size.width - 1, size.height - 1),
          paint,
        );
      case CaptionButtonKind.restore:
        // Back square (top-right)
        canvas.drawPath(
          Path()
            ..moveTo(2.5, 2.5)
            ..lineTo(2.5, 0.5)
            ..lineTo(size.width - 0.5, 0.5)
            ..lineTo(size.width - 0.5, size.height - 2.5)
            ..lineTo(size.width - 2.5, size.height - 2.5),
          paint,
        );
        // Front square (bottom-left)
        canvas.drawRect(
          Rect.fromLTWH(0.5, 2.5, size.width - 3, size.height - 3),
          paint,
        );
      case CaptionButtonKind.close:
        canvas.drawLine(
          const Offset(0.5, 0.5),
          Offset(size.width - 0.5, size.height - 0.5),
          paint,
        );
        canvas.drawLine(
          Offset(size.width - 0.5, 0.5),
          Offset(0.5, size.height - 0.5),
          paint,
        );
      case CaptionButtonKind.pin:
      case CaptionButtonKind.pinned:
        // A push pin, filled while the window is pinned.
        final head = Path()
          ..moveTo(3, 0.5)
          ..lineTo(7, 0.5)
          ..lineTo(7, 4)
          ..lineTo(8.5, 6)
          ..lineTo(1.5, 6)
          ..lineTo(3, 4)
          ..close();
        if (kind == CaptionButtonKind.pinned) {
          canvas.drawPath(head, Paint()..color = color);
        }
        canvas.drawPath(head, paint);
        canvas.drawLine(const Offset(5, 6), Offset(5, size.height), paint);
    }
  }

  @override
  bool shouldRepaint(covariant _CaptionIconPainter oldDelegate) =>
      oldDelegate.kind != kind || oldDelegate.color != color;
}
