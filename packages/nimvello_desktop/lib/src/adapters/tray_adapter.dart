import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:nativeapi/nativeapi.dart' as nativeapi;
import 'package:nativeapi_flutter/nativeapi_flutter.dart' show ImageAsset;

import '../desktop_ports.dart';
import '../desktop_service.dart';

/// [NimvelloDesktopTrayPort] over nativeapi [nativeapi.TrayIcon].
///
/// tray_manager 0.8 re-exports nativeapi types — we go through nativeapi
/// directly for the same reason as the window adapter.
class TrayManagerAdapter implements NimvelloDesktopTrayPort {
  TrayManagerAdapter({
    @visibleForTesting nativeapi.TrayIcon? Function()? createTrayIcon,
    @visibleForTesting nativeapi.Menu? Function()? createMenu,
    @visibleForTesting
    nativeapi.MenuItem? Function(String label, nativeapi.MenuItemType type)?
    createMenuItem,
    @visibleForTesting nativeapi.Image? Function(String assetPath)? loadImage,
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
  Future<void> setIcon(String assetPath) async {
    _icon?.icon = _loadImage(assetPath);
  }

  @override
  Future<void> setTooltip(String? tooltip) async {
    _icon?.setTooltip(tooltip);
  }

  @override
  Future<void> setMenuItems({
    required String showLabel,
    required String quitLabel,
    required List<NimvelloTrayMenuItem> items,
    required void Function() onShow,
    required void Function() onQuit,
  }) async {
    final icon = _icon;
    if (icon == null) return;

    final built = _buildMenu(
      showLabel: showLabel,
      quitLabel: quitLabel,
      items: items,
      onShow: onShow,
      onQuit: onQuit,
    );
    if (built == null) return;

    _disposeMenuResources(clearContextMenu: true);
    _menu = built.menu;
    _menuItems.addAll(built.items);
    _menuItemListeners.addAll(built.listeners);
    icon.setContextMenu(built.menu);
  }

  @override
  Future<bool> setup({
    required NimvelloTrayConfig config,
    required void Function() onActivate,
    required void Function() onShow,
    required void Function() onQuit,
  }) async {
    await dispose();

    nativeapi.TrayIcon? icon;
    nativeapi.ListenerId? listenerId;
    ({
      nativeapi.Menu menu,
      List<nativeapi.MenuItem> items,
      List<(nativeapi.MenuItem, nativeapi.ListenerId)> listeners,
    })?
    built;

    void cleanupPartial() {
      if (icon != null) {
        if (listenerId != null) {
          try {
            icon.removeListener(listenerId);
          } on Object {
            // Best-effort cleanup during failed setup.
          }
        }
        try {
          icon.setContextMenu(null);
        } on Object {
          // Best-effort cleanup during failed setup.
        }
      }
      if (built != null) {
        _releaseMenu(
          menu: built.menu,
          items: built.items,
          listeners: built.listeners,
        );
      }
      try {
        icon?.dispose();
      } on Object {
        // Best-effort cleanup during failed setup.
      }
      _icon = null;
      _listenerId = null;
      _menu = null;
      _menuItems.clear();
      _menuItemListeners.clear();
    }

    try {
      icon = _createTrayIcon();
      if (icon == null) return false;

      icon.icon = _loadImage(config.iconAsset);
      if (config.tooltip != null) icon.setTooltip(config.tooltip);

      built = _buildMenu(
        showLabel: config.showLabel,
        quitLabel: config.quitLabel,
        items: const [],
        onShow: onShow,
        onQuit: onQuit,
      );
      if (built == null) {
        cleanupPartial();
        return false;
      }

      icon.setContextMenu(built.menu);
      icon.setContextMenuTrigger(nativeapi.ContextMenuTrigger.rightClicked);

      listenerId = icon.addListener((event) {
        if (event is nativeapi.TrayIconClickedEvent ||
            event is nativeapi.TrayIconDoubleClickedEvent) {
          onActivate();
        }
      });

      if (!icon.setVisible(true)) {
        cleanupPartial();
        return false;
      }

      _icon = icon;
      _listenerId = listenerId;
      _menu = built.menu;
      _menuItems.addAll(built.items);
      _menuItemListeners.addAll(built.listeners);
      return true;
    } on Object {
      cleanupPartial();
      return false;
    }
  }

  @override
  Future<void> dispose() async {
    final icon = _icon;
    final id = _listenerId;
    if (icon != null && id != null) {
      icon.removeListener(id);
    }
    _listenerId = null;
    _disposeMenuResources(clearContextMenu: icon != null);
    icon?.dispose();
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
    required List<NimvelloTrayMenuItem> items,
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
