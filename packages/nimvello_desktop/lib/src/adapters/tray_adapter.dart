import 'package:flutter/foundation.dart';
import 'package:nativeapi/nativeapi.dart' as nativeapi;
import 'package:nativeapi_flutter/nativeapi_flutter.dart' show ImageAsset;

import '../desktop_ports.dart';
import '../desktop_service.dart';

/// Testable tray-icon backend abstraction used by [TrayManagerAdapter].
@visibleForTesting
abstract interface class TrayIconBackend {
  bool create();
  void setIcon(String assetPath, {bool? isTemplate});
  void setTooltip(String? tooltip);
  bool setMenu({
    required String showLabel,
    required String quitLabel,
    required List<NimvelloTrayMenuItem> items,
    required void Function() onShow,
    required void Function() onQuit,
  });
  void addActivateListener(void Function() onActivate);
  void dispose();
}

class _NativeTrayIconBackend implements TrayIconBackend {
  nativeapi.TrayIcon? _icon;
  nativeapi.ListenerId? _listenerId;

  @override
  bool create() {
    _icon = nativeapi.TrayIcon.create();
    return _icon != null;
  }

  @override
  void setIcon(String assetPath, {bool? isTemplate}) {
    final icon = _icon;
    if (icon == null) return;
    if (isTemplate != null) {
      icon.isIconTemplate = isTemplate;
    }
    icon.icon = ImageAsset.fromAsset(assetPath);
  }

  @override
  void setTooltip(String? tooltip) {
    _icon?.setTooltip(tooltip);
  }

  @override
  bool setMenu({
    required String showLabel,
    required String quitLabel,
    required List<NimvelloTrayMenuItem> items,
    required void Function() onShow,
    required void Function() onQuit,
  }) {
    final icon = _icon;
    if (icon == null) return false;

    final menu = nativeapi.Menu.create();
    final showItem = nativeapi.MenuItem.createWithLabelAndType(
      showLabel,
      nativeapi.MenuItemType.normal,
    );
    final quitItem = nativeapi.MenuItem.createWithLabelAndType(
      quitLabel,
      nativeapi.MenuItemType.normal,
    );
    if (menu == null || showItem == null || quitItem == null) return false;

    showItem.addListener((event) {
      if (event is nativeapi.MenuItemClickedEvent) onShow();
    });
    menu.addItem(showItem);

    if (items.isNotEmpty) {
      final sep = nativeapi.MenuItem.createWithLabelAndType(
        '',
        nativeapi.MenuItemType.separator,
      );
      if (sep != null) menu.addItem(sep);

      for (final item in items) {
        final type = item.checked != null
            ? nativeapi.MenuItemType.checkbox
            : nativeapi.MenuItemType.normal;
        final native = nativeapi.MenuItem.createWithLabelAndType(
          item.label,
          type,
        );
        if (native == null) continue;
        native.isEnabled = item.enabled;
        if (item.checked != null) {
          native.state = item.checked!
              ? nativeapi.MenuItemState.checked
              : nativeapi.MenuItemState.unchecked;
        }
        final onTap = item.onTap;
        if (onTap != null) {
          native.addListener((event) {
            if (event is nativeapi.MenuItemClickedEvent) onTap();
          });
        }
        menu.addItem(native);
      }
    }

    final quitSep = nativeapi.MenuItem.createWithLabelAndType(
      '',
      nativeapi.MenuItemType.separator,
    );
    if (quitSep != null) menu.addItem(quitSep);

    quitItem.addListener((event) {
      if (event is nativeapi.MenuItemClickedEvent) onQuit();
    });
    menu.addItem(quitItem);

    icon.setContextMenu(menu);
    icon.setContextMenuTrigger(nativeapi.ContextMenuTrigger.rightClicked);
    return true;
  }

  @override
  void addActivateListener(void Function() onActivate) {
    final icon = _icon;
    if (icon == null) return;
    _listenerId = icon.addListener((event) {
      if (event is nativeapi.TrayIconClickedEvent ||
          event is nativeapi.TrayIconDoubleClickedEvent) {
        onActivate();
      }
    });
  }

  @override
  void dispose() {
    final icon = _icon;
    if (icon == null) return;
    final id = _listenerId;
    if (id != null) icon.removeListener(id);
    _listenerId = null;
    icon.dispose();
    _icon = null;
  }
}

/// [NimvelloDesktopTrayPort] over nativeapi [nativeapi.TrayIcon].
///
/// tray_manager 0.8 re-exports nativeapi types — we go through nativeapi
/// directly for the same reason as the window adapter.
class TrayManagerAdapter implements NimvelloDesktopTrayPort {
  TrayManagerAdapter({@visibleForTesting TrayIconBackend? backend})
    : _backend = backend ?? _NativeTrayIconBackend();

  final TrayIconBackend _backend;

  @override
  Future<void> setIcon(String assetPath, {bool? isTemplate}) async {
    _backend.setIcon(assetPath, isTemplate: isTemplate);
  }

  @override
  Future<void> setTooltip(String? tooltip) async {
    _backend.setTooltip(tooltip);
  }

  @override
  Future<void> setMenuItems({
    required String showLabel,
    required String quitLabel,
    required List<NimvelloTrayMenuItem> items,
    required void Function() onShow,
    required void Function() onQuit,
  }) async {
    _backend.setMenu(
      showLabel: showLabel,
      quitLabel: quitLabel,
      items: items,
      onShow: onShow,
      onQuit: onQuit,
    );
  }

  @override
  Future<bool> setup({
    required NimvelloTrayConfig config,
    required void Function() onActivate,
    required void Function() onShow,
    required void Function() onQuit,
  }) async {
    if (!_backend.create()) return false;

    _backend.setIcon(config.iconAsset, isTemplate: config.isTemplate);
    if (config.tooltip != null) _backend.setTooltip(config.tooltip);

    final ok = _backend.setMenu(
      showLabel: config.showLabel,
      quitLabel: config.quitLabel,
      items: const [],
      onShow: onShow,
      onQuit: onQuit,
    );
    if (!ok) {
      _backend.dispose();
      return false;
    }

    _backend.addActivateListener(onActivate);
    return true;
  }

  @override
  Future<void> dispose() async {
    _backend.dispose();
  }
}
