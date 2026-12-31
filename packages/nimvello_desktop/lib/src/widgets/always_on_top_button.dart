import 'package:flutter/widgets.dart';
import 'package:get/get.dart';

import '../facade.dart';
import '../service.dart';
import 'caption_button.dart';

/// Title bar button that pins the window above other windows, and unpins it.
///
/// Renders nothing where [DesktopCapabilities.alwaysOnTop] is `false`. A change
/// that the platform ignores leaves the button as it was. It has no tooltip, so
/// it can sit above the app's [Overlay].
class AlwaysOnTopButton extends StatelessWidget {
  const AlwaysOnTopButton({
    super.key,
    this.service,
    this.color,
    this.height = 32,
  });

  /// Defaults to [NimvelloDesktop.service] when registered.
  final DesktopService? service;

  /// Icon color. Defaults to the ambient [IconTheme].
  final Color? color;

  /// Logical height of the button.
  final double height;

  Future<void> _toggle(DesktopService service) async {
    try {
      await service.setAlwaysOnTop(!service.alwaysOnTop.value);
    } on UnsupportedError {
      // The button keeps showing the state the window is in.
    }
  }

  @override
  Widget build(BuildContext context) {
    final service =
        this.service ??
        (Get.isRegistered<DesktopService>() ? NimvelloDesktop.service : null);
    if (service == null) return const SizedBox.shrink();

    return ListenableBuilder(
      // The title bar listenable also reports that initialization finished.
      listenable: Listenable.merge([
        service.alwaysOnTop,
        service.titleBarListenable,
      ]),
      builder: (context, _) {
        if (!service.capabilities.alwaysOnTop) return const SizedBox.shrink();
        final pinned = service.alwaysOnTop.value;
        return CaptionButton(
          label: 'Always on top',
          kind: pinned ? CaptionButtonKind.pinned : CaptionButtonKind.pin,
          toggled: pinned,
          foreground:
              color ?? IconTheme.of(context).color ?? const Color(0xFF202020),
          height: height,
          onPressed: () => _toggle(service),
        );
      },
    );
  }
}
