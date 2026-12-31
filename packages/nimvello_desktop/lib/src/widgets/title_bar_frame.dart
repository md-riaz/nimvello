import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:get/get.dart';
import 'package:nativeapi/nativeapi.dart' as nativeapi;
import 'package:nativeapi_flutter/nativeapi_flutter.dart'
    show DragToMoveArea, DragToResizeArea;

import '../service.dart';
import '../facade.dart';
import 'always_on_top_button.dart';
import 'caption_button.dart';

/// Window operations used by [TitleBarFrame] when rendering the
/// Flutter-based caption fallback.
abstract interface class TitleBarWindowActions {
  bool get isMaximized;
  bool get isFullScreen;
  void minimize();
  void maximize();
  void unmaximize();
  void close();
  void startDragging();
  void performTitleBarDoubleClick();
  void showSystemMenu(Offset globalPosition);
  VoidCallback addStateListener(VoidCallback listener);
}

class _NativeApiWindowActions implements TitleBarWindowActions {
  nativeapi.Window? get _window {
    try {
      return nativeapi.WindowManager.instance.getCurrent();
    } on Object {
      return null;
    }
  }

  @override
  bool get isMaximized {
    try {
      return _window?.isMaximized ?? false;
    } on Object {
      return false;
    }
  }

  @override
  bool get isFullScreen {
    try {
      return _window?.isFullScreen ?? false;
    } on Object {
      return false;
    }
  }

  @override
  void minimize() {
    try {
      final window = _window;
      if (window == null) return;
      if (window.isMinimized) {
        window.restore();
      } else {
        window.minimize();
      }
    } on Object {
      // Ignore if native window is unavailable.
    }
  }

  @override
  void maximize() {
    try {
      _window?.maximize();
    } on Object {
      // Ignore if native window is unavailable.
    }
  }

  @override
  void unmaximize() {
    try {
      _window?.unmaximize();
    } on Object {
      // Ignore if native window is unavailable.
    }
  }

  @override
  void close() {
    try {
      _window?.close();
    } on Object {
      // Ignore if native window is unavailable.
    }
  }

  @override
  void startDragging() {
    try {
      _window?.startDragging();
    } on Object {
      // Ignore if native window is unavailable.
    }
  }

  @override
  void performTitleBarDoubleClick() {
    try {
      _window?.performTitleBarDoubleClick();
    } on Object {
      // Ignore if native window is unavailable.
    }
  }

  @override
  void showSystemMenu(Offset globalPosition) {
    try {
      _window?.showSystemMenu(
        nativeapi.Point(x: globalPosition.dx, y: globalPosition.dy),
      );
    } on Object {
      // Ignore if native window is unavailable.
    }
  }

  @override
  VoidCallback addStateListener(VoidCallback listener) {
    try {
      final id = nativeapi.WindowManager.instance.addListener((event) {
        switch (event) {
          case nativeapi.WindowMaximizedEvent():
          case nativeapi.WindowRestoredEvent():
          case nativeapi.WindowEnteredFullScreenEvent():
          case nativeapi.WindowExitedFullScreenEvent():
            listener();
          default:
            break;
        }
      });
      return () {
        try {
          nativeapi.WindowManager.instance.removeListener(id);
        } on Object {
          // Ignore teardown errors.
        }
      };
    } on Object {
      return () {};
    }
  }
}

/// Wraps [child] with a Flutter-rendered title bar when
/// [DesktopCapabilities.titleBarCaptionMode] is
/// [TitleBarCaptionMode.flutterFallback] (e.g. on Windows 10 when
/// [DesktopConfig.titleBarFallback] is enabled).
///
/// When native caption coloring or the OS default caption is active, this widget
/// renders [child] directly with no extra chrome.
class TitleBarFrame extends StatefulWidget {
  const TitleBarFrame({
    super.key,
    required this.child,
    this.title,
    this.height = 32,
    this.service,
    this.windowActions,
    this.showAlwaysOnTopButton = false,
  });

  /// The application content rendered below the fallback caption bar.
  final Widget child;

  /// Optional title widget shown on the left side of the fallback caption bar.
  final Widget? title;

  /// Logical height of the fallback caption bar. Defaults to 32.
  final double height;

  /// Desktop service to observe. Defaults to [NimvelloDesktop.service] when
  /// registered.
  final DesktopService? service;

  /// Optional window action delegate for testing.
  final TitleBarWindowActions? windowActions;

  /// Whether the fallback caption bar has an [AlwaysOnTopButton] left of
  /// Minimize. The bar, and so the button, exists only in
  /// [TitleBarCaptionMode.flutterFallback].
  final bool showAlwaysOnTopButton;

  @override
  State<TitleBarFrame> createState() => _TitleBarFrameState();
}

class _TitleBarFrameState extends State<TitleBarFrame> {
  late TitleBarWindowActions _actions;
  VoidCallback? _removeWindowListener;
  DesktopService? _subscribedService;
  bool _isMaximized = false;
  bool _isFullScreen = false;

  DesktopService? get _resolvedService {
    if (widget.service != null) return widget.service;
    if (Get.isRegistered<DesktopService>()) {
      return NimvelloDesktop.service;
    }
    return null;
  }

  @override
  void initState() {
    super.initState();
    _actions = widget.windowActions ?? _NativeApiWindowActions();
    _syncWindowState(notify: false);
    _removeWindowListener = _actions.addStateListener(_onWindowStateChanged);
    _subscribeService();
  }

  @override
  void didUpdateWidget(covariant TitleBarFrame oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.windowActions != widget.windowActions) {
      _removeWindowListener?.call();
      _actions = widget.windowActions ?? _NativeApiWindowActions();
      _syncWindowState(notify: false);
      _removeWindowListener = _actions.addStateListener(_onWindowStateChanged);
    }
    if (oldWidget.service != widget.service) {
      _unsubscribeService();
      _subscribeService();
    }
  }

  @override
  void dispose() {
    _unsubscribeService();
    _removeWindowListener?.call();
    super.dispose();
  }

  void _subscribeService() {
    final service = _resolvedService;
    _subscribedService = service;
    service?.titleBarListenable.addListener(_onServiceChanged);
  }

  void _unsubscribeService() {
    _subscribedService?.titleBarListenable.removeListener(_onServiceChanged);
    _subscribedService = null;
  }

  void _onServiceChanged() {
    if (mounted) setState(() {});
  }

  void _onWindowStateChanged() {
    _syncWindowState(notify: true);
  }

  void _syncWindowState({required bool notify}) {
    final maximized = _actions.isMaximized;
    final fullScreen = _actions.isFullScreen;
    if (maximized == _isMaximized && fullScreen == _isFullScreen) return;
    if (!notify) {
      _isMaximized = maximized;
      _isFullScreen = fullScreen;
      return;
    }
    if (mounted) {
      setState(() {
        _isMaximized = maximized;
        _isFullScreen = fullScreen;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final service = _resolvedService;
    if (service == null ||
        service.capabilities.titleBarCaptionMode !=
            TitleBarCaptionMode.flutterFallback) {
      return widget.child;
    }

    final theme = service.titleBarTheme;
    final background = theme?.background ?? const Color(0xFFF3F3F3);
    final isDark = background.computeLuminance() < 0.5;
    final foreground =
        theme?.foreground ??
        (isDark ? const Color(0xFFF3F3F3) : const Color(0xFF202020));
    final border = theme?.border;
    final isFilling = _isMaximized || _isFullScreen;

    final dragChild = SizedBox(
      height: widget.height,
      child: Align(
        alignment: Alignment.centerLeft,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: DefaultTextStyle(
            style: TextStyle(
              color: foreground,
              fontSize: 12,
              fontWeight: FontWeight.w500,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            child: widget.title ?? const SizedBox.shrink(),
          ),
        ),
      ),
    );

    final Widget dragArea = widget.windowActions == null
        ? DragToMoveArea(child: dragChild)
        : GestureDetector(
            behavior: HitTestBehavior.translucent,
            onPanStart: (_) => _actions.startDragging(),
            onDoubleTap: _actions.performTitleBarDoubleClick,
            onSecondaryTapUp: (details) =>
                _actions.showSystemMenu(details.globalPosition),
            child: dragChild,
          );

    final captionBar = DecoratedBox(
      decoration: BoxDecoration(
        color: background,
        border: border == null
            ? null
            : Border(bottom: BorderSide(color: border, width: 1)),
      ),
      child: SizedBox(
        height: widget.height,
        child: Row(
          children: [
            Expanded(child: dragArea),
            if (widget.showAlwaysOnTopButton)
              AlwaysOnTopButton(
                service: service,
                color: foreground,
                height: widget.height,
              ),
            CaptionButton(
              label: 'Minimize',
              kind: CaptionButtonKind.minimize,
              foreground: foreground,
              height: widget.height,
              onPressed: _actions.minimize,
            ),
            CaptionButton(
              label: _isMaximized ? 'Restore' : 'Maximize',
              kind: _isMaximized
                  ? CaptionButtonKind.restore
                  : CaptionButtonKind.maximize,
              foreground: foreground,
              height: widget.height,
              onPressed: () {
                if (_isMaximized) {
                  _actions.unmaximize();
                } else {
                  _actions.maximize();
                }
                scheduleMicrotask(() => _syncWindowState(notify: true));
              },
            ),
            CaptionButton(
              label: 'Close',
              kind: CaptionButtonKind.close,
              foreground: foreground,
              height: widget.height,
              isClose: true,
              onPressed: _actions.close,
            ),
          ],
        ),
      ),
    );

    Widget content = Column(
      children: [
        captionBar,
        Expanded(child: widget.child),
      ],
    );

    if (!isFilling && border != null) {
      content = DecoratedBox(
        decoration: BoxDecoration(border: Border.all(color: border, width: 1)),
        child: content,
      );
    }

    if (widget.windowActions == null) {
      content = DragToResizeArea(
        enableResizeEdges: isFilling ? const [] : null,
        child: content,
      );
    }

    if (Directionality.maybeOf(context) == null) {
      content = Directionality(
        textDirection: TextDirection.ltr,
        child: content,
      );
    }

    return content;
  }
}
