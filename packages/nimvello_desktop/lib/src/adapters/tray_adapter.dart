import 'package:flutter/foundation.dart';
import 'package:nativeapi/nativeapi.dart' as nativeapi;
import 'package:nativeapi_flutter/nativeapi_flutter.dart' show ImageAsset;

import '../ports.dart';
import '../service.dart';

/// Testable tray-icon backend abstraction used by [TrayManagerAdapter].
@visibleForTesting
abstract interface class TrayIconBackend {
  bool create();
  void setIcon(String assetPath, {bool? isTemplate});
  void setTooltip(String? tooltip);
  bool setMenu({
    required String showLabel,
    required String quitLabel,
    required List<TrayMenuItem> items,
    required void Function() onShow,
    required void Function() onQuit,
  });
  void addActivateListener(void Function() onActivate);
  void dispose();
}

class _NativeTrayIconBackend implements TrayIconBackend {
  _NativeTrayIconBackend({
    nativeapi.TrayIcon? Function()? createTrayIcon,
    nativeapi.Menu? Function()? createMenu,
    nativeapi.MenuItem? Function(String label, nativeapi.MenuItemType type)?
    createMenuItem,
    nativeapi.Image? Function(String assetPath)? loadImage,
  }) : _createTrayIcon = createTrayIcon ?? nativeapi.TrayIcon.create,
       _createMenu = createMenu ?? nativeapi.Menu.create,
       _createMenuItem =
           createMenuItem ?? nativeapi.MenuItem.createWithLabelAndType,
       _loadImage = loadImage ?? ImageAsset.fromAsset;

  final nativeapi.TrayIcon? Function() _createTrayIcon;
  final nativeapi.Menu? Function() _createMenu;
  final nativeapi.MenuItem? Function(String label, nativeapi.MenuItemType type)
  _createMenuItem;
  final nativeapi.Image? Function(String assetPath) _loadImage;

  nativeapi.TrayIcon? _icon;
  nativeapi.ListenerId? _listenerId;
  nativeapi.Menu? _menu;
  final List<nativeapi.MenuItem> _menuItems = [];
  final List<(nativeapi.MenuItem, nativeapi.ListenerId)> _menuItemListeners =
      [];

  @override
  bool create() {
    _icon = _createTrayIcon();
    return _icon != null;
  }

  @override
  void setIcon(String assetPath, {bool? isTemplate}) {
    final icon = _icon;
    if (icon == null) return;
    if (isTemplate != null) {
      icon.isIconTemplate = isTemplate;
    }
    icon.icon = _loadImage(assetPath);
  }

  @override
  void setTooltip(String? tooltip) {
    _icon?.setTooltip(tooltip);
  }

  @override
  bool setMenu({
    required String showLabel,
    required String quitLabel,
    required List<TrayMenuItem> items,
    required void Function() onShow,
    required void Function() onQuit,
  }) {
    final icon = _icon;
    if (icon == null) return false;

    final built = _buildMenu(
      showLabel: showLabel,
      quitLabel: quitLabel,
      items: items,
      onShow: onShow,
      onQuit: onQuit,
    );
    if (built == null) return false;

    _disposeMenuResources(clearContextMenu: true);
    _menu = built.menu;
    _menuItems.addAll(built.items);
    _menuItemListeners.addAll(built.listeners);
    icon.setContextMenu(built.menu);
    icon.setContextMenuTrigger(nativeapi.ContextMenuTrigger.rightClicked);
    return true;
  }

  @override
  void addActivateListener(void Function() onActivate) {
    final icon = _icon;
    if (icon == null) return;
    final previousId = _listenerId;
    if (previousId != null) {
      try {
        icon.removeListener(previousId);
      } on Object {
        // Best-effort cleanup before re-subscribing.
      }
    }
    _listenerId = icon.addListener((event) {
      if (event is nativeapi.TrayIconClickedEvent ||
          event is nativeapi.TrayIconDoubleClickedEvent) {
        onActivate();
      }
    });
  }

  bool setVisible(bool visible) => _icon?.setVisible(visible) ?? false;

  @override
  void dispose() {
    final icon = _icon;
    final id = _listenerId;
    if (icon != null && id != null) {
      try {
        icon.removeListener(id);
      } on Object {
        // Best-effort cleanup during teardown.
      }
    }
    _listenerId = null;
    if (icon != null) {
      try {
        _disposeMenuResources(clearContextMenu: true);
      } on Object {
        _disposeMenuResources(clearContextMenu: false);
      }
      try {
        icon.dispose();
      } on Object {
        // Best-effort cleanup during teardown.
      }
    } else {
      _disposeMenuResources(clearContextMenu: false);
    }
    _icon = null;
  }

  ({
    nativeapi.Menu menu,
    List<nativeapi.MenuItem> items,
    List<(nativeapi.MenuItem, nativeapi.ListenerId)> listeners,
  })?
  _buildMenu({
    required String showLabel,
    required String quitLabel,
    required List<TrayMenuItem> items,
    required void Function() onShow,
    required void Function() onQuit,
  }) {
    nativeapi.Menu? menu;
    final createdItems = <nativeapi.MenuItem>[];
    final createdListeners = <(nativeapi.MenuItem, nativeapi.ListenerId)>[];

    void disposeBuilt() {
      _releaseMenu(
        menu: menu,
        items: createdItems,
        listeners: createdListeners,
      );
    }

    nativeapi.MenuItem? createItem(String label, nativeapi.MenuItemType type) {
      final item = _createMenuItem(label, type);
      if (item != null) createdItems.add(item);
      return item;
    }

    void listenClick(nativeapi.MenuItem item, void Function() callback) {
      final id = item.addListener((event) {
        if (event is nativeapi.MenuItemClickedEvent) callback();
      });
      createdListeners.add((item, id));
    }

    try {
      menu = _createMenu();
      if (menu == null) {
        disposeBuilt();
        return null;
      }

      final showItem = createItem(showLabel, nativeapi.MenuItemType.normal);
      if (showItem == null) {
        disposeBuilt();
        return null;
      }
      listenClick(showItem, onShow);
      menu.addItem(showItem);

      if (items.isNotEmpty) {
        final sep = createItem('', nativeapi.MenuItemType.separator);
        if (sep != null) menu.addItem(sep);

        for (final item in items) {
          final type = item.checked != null
              ? nativeapi.MenuItemType.checkbox
              : nativeapi.MenuItemType.normal;
          final native = createItem(item.label, type);
          if (native == null) continue;
          native.isEnabled = item.enabled;
          if (item.checked != null) {
            native.state = item.checked!
                ? nativeapi.MenuItemState.checked
                : nativeapi.MenuItemState.unchecked;
          }
          final onTap = item.onTap;
          if (onTap != null) {
            listenClick(native, onTap);
          }
          menu.addItem(native);
        }
      }

      final quitSep = createItem('', nativeapi.MenuItemType.separator);
      if (quitSep != null) menu.addItem(quitSep);

      final quitItem = createItem(quitLabel, nativeapi.MenuItemType.normal);
      if (quitItem == null) {
        disposeBuilt();
        return null;
      }
      listenClick(quitItem, onQuit);
      menu.addItem(quitItem);

      return (menu: menu, items: createdItems, listeners: createdListeners);
    } on Object {
      disposeBuilt();
      rethrow;
    }
  }

  void _releaseMenu({
    required nativeapi.Menu? menu,
    required List<nativeapi.MenuItem> items,
    required List<(nativeapi.MenuItem, nativeapi.ListenerId)> listeners,
  }) {
    for (final (item, id) in listeners) {
      try {
        item.removeListener(id);
      } on Object {
        // Best-effort cleanup.
      }
    }
    for (final item in items) {
      try {
        item.dispose();
      } on Object {
        // Best-effort cleanup.
      }
    }
    try {
      menu?.dispose();
    } on Object {
      // Best-effort cleanup.
    }
  }

  void _disposeMenuResources({required bool clearContextMenu}) {
    if (clearContextMenu) {
      _icon?.setContextMenu(null);
    }
    _releaseMenu(menu: _menu, items: _menuItems, listeners: _menuItemListeners);
    _menuItemListeners.clear();
    _menuItems.clear();
    _menu = null;
  }
}

/// [TrayPort] over nativeapi [nativeapi.TrayIcon].
///
/// tray_manager 0.8 re-exports nativeapi types — we go through nativeapi
/// directly for the same reason as the window adapter.
class TrayManagerAdapter implements TrayPort {
  TrayManagerAdapter({
    @visibleForTesting TrayIconBackend? backend,
    @visibleForTesting nativeapi.TrayIcon? Function()? createTrayIcon,
    @visibleForTesting nativeapi.Menu? Function()? createMenu,
    @visibleForTesting
    nativeapi.MenuItem? Function(String label, nativeapi.MenuItemType type)?
    createMenuItem,
    @visibleForTesting nativeapi.Image? Function(String assetPath)? loadImage,
  }) : _backend =
           backend ??
           _NativeTrayIconBackend(
             createTrayIcon: createTrayIcon,
             createMenu: createMenu,
             createMenuItem: createMenuItem,
             loadImage: loadImage,
           );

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
    required List<TrayMenuItem> items,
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
    required TrayConfig config,
    required void Function() onActivate,
    required void Function() onShow,
    required void Function() onQuit,
  }) async {
    await dispose();
    if (!_backend.create()) return false;

    try {
      _backend.setIcon(
        config.iconAsset,
        isTemplate: config.isTemplate ? true : null,
      );
      if (config.tooltip != null) _backend.setTooltip(config.tooltip);

      final ok = _backend.setMenu(
        showLabel: config.showLabel,
        quitLabel: config.quitLabel,
        items: const [],
        onShow: onShow,
        onQuit: onQuit,
      );
      if (!ok) {
        await dispose();
        return false;
      }

      _backend.addActivateListener(onActivate);

      final backend = _backend;
      if (backend is _NativeTrayIconBackend && !backend.setVisible(true)) {
        await dispose();
        return false;
      }

      return true;
    } on Object {
      await dispose();
      return false;
    }
  }

  @override
  Future<void> dispose() async {
    _backend.dispose();
  }
}
