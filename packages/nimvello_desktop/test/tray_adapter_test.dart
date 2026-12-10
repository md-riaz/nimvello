import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:nativeapi/nativeapi.dart' as nativeapi;
import 'package:nimvello_desktop/src/adapters/tray_adapter.dart';
import 'package:nimvello_desktop/src/service.dart';

class _FakeNativeImage implements nativeapi.Image {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeNativeMenuItem implements nativeapi.MenuItem {
  _FakeNativeMenuItem(this.itemLabel, this.itemType);

  final String itemLabel;
  final nativeapi.MenuItemType itemType;

  @override
  bool isEnabled = true;

  @override
  nativeapi.MenuItemState state = nativeapi.MenuItemState.unchecked;

  bool disposed = false;
  int _nextListenerId = 1;
  final Map<nativeapi.ListenerId, FutureOr<void> Function(nativeapi.MenuEvent)>
  listeners = {};
  final List<nativeapi.ListenerId> removedListenerIds = [];

  @override
  nativeapi.ListenerId addListener(
    FutureOr<void> Function(nativeapi.MenuEvent) callback,
  ) {
    final id = _nextListenerId++;
    listeners[id] = callback;
    return id;
  }

  @override
  bool removeListener(nativeapi.ListenerId listenerId) {
    removedListenerIds.add(listenerId);
    return listeners.remove(listenerId) != null;
  }

  void emitClick() {
    for (final cb in List.of(listeners.values)) {
      cb(const nativeapi.MenuItemClickedEvent(itemId: 1));
    }
  }

  @override
  void dispose() {
    disposed = true;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeNativeMenu implements nativeapi.Menu {
  final List<nativeapi.MenuItem> addedItems = [];
  bool disposed = false;

  @override
  void addItem(nativeapi.MenuItem? item) {
    if (item != null) addedItems.add(item);
  }

  @override
  void dispose() {
    disposed = true;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeNativeTrayIcon implements nativeapi.TrayIcon {
  @override
  nativeapi.Image? icon;

  String? tooltip;
  final List<nativeapi.Menu?> contextMenuHistory = [];
  nativeapi.Menu? contextMenu;
  nativeapi.ContextMenuTrigger? trigger;
  bool visibleResult = true;
  bool throwOnSetVisible = false;
  bool isVisibleValue = false;
  bool disposed = false;

  int _nextListenerId = 1;
  final Map<
    nativeapi.ListenerId,
    FutureOr<void> Function(nativeapi.TrayIconEvent)
  >
  listeners = {};
  final List<nativeapi.ListenerId> removedListenerIds = [];

  @override
  void setTooltip(String? tooltip) {
    this.tooltip = tooltip;
  }

  @override
  void setContextMenu(nativeapi.Menu? menu) {
    contextMenu = menu;
    contextMenuHistory.add(menu);
  }

  @override
  void setContextMenuTrigger(nativeapi.ContextMenuTrigger trigger) {
    this.trigger = trigger;
  }

  @override
  bool setVisible(bool visible) {
    if (throwOnSetVisible) throw StateError('setVisible failed');
    if (!visibleResult) return false;
    isVisibleValue = visible;
    return true;
  }

  @override
  nativeapi.ListenerId addListener(
    FutureOr<void> Function(nativeapi.TrayIconEvent) callback,
  ) {
    final id = _nextListenerId++;
    listeners[id] = callback;
    return id;
  }

  @override
  bool removeListener(nativeapi.ListenerId listenerId) {
    removedListenerIds.add(listenerId);
    return listeners.remove(listenerId) != null;
  }

  void emitClick() {
    for (final cb in List.of(listeners.values)) {
      cb(const nativeapi.TrayIconClickedEvent(trayIconId: 1));
    }
  }

  @override
  void dispose() {
    disposed = true;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late List<_FakeNativeTrayIcon> createdIcons;
  late List<_FakeNativeMenu> createdMenus;
  late List<_FakeNativeMenuItem> createdItems;

  setUp(() {
    createdIcons = [];
    createdMenus = [];
    createdItems = [];
  });

  TrayManagerAdapter buildAdapter({
    nativeapi.TrayIcon? Function()? createTrayIcon,
    nativeapi.Menu? Function()? createMenu,
    nativeapi.MenuItem? Function(String label, nativeapi.MenuItemType type)?
    createMenuItem,
  }) {
    return TrayManagerAdapter(
      createTrayIcon:
          createTrayIcon ??
          () {
            final icon = _FakeNativeTrayIcon();
            createdIcons.add(icon);
            return icon;
          },
      createMenu:
          createMenu ??
          () {
            final menu = _FakeNativeMenu();
            createdMenus.add(menu);
            return menu;
          },
      createMenuItem:
          createMenuItem ??
          (label, type) {
            final item = _FakeNativeMenuItem(label, type);
            createdItems.add(item);
            return item;
          },
      loadImage: (_) => _FakeNativeImage(),
    );
  }

  group('TrayManagerAdapter.setup', () {
    test(
      'sets visible(true), wires menu and listeners, and returns true',
      () async {
        final adapter = buildAdapter();
        var activateCalls = 0;
        var showCalls = 0;
        var quitCalls = 0;

        final ok = await adapter.setup(
          config: const TrayConfig(
            iconAsset: 'assets/tray.ico',
            tooltip: 'My App',
          ),
          onActivate: () => activateCalls++,
          onShow: () => showCalls++,
          onQuit: () => quitCalls++,
        );

        expect(ok, isTrue);
        expect(createdIcons, hasLength(1));
        final icon = createdIcons.single;
        expect(icon.isVisibleValue, isTrue);
        expect(icon.tooltip, 'My App');
        expect(icon.trigger, nativeapi.ContextMenuTrigger.rightClicked);
        expect(icon.listeners, hasLength(1));
        expect(createdMenus, hasLength(1));
        expect(icon.contextMenu, same(createdMenus.single));
        expect(createdItems.map((i) => i.itemLabel), ['Show', '', 'Quit']);

        icon.emitClick();
        createdItems[0].emitClick();
        createdItems[2].emitClick();
        expect(activateCalls, 1);
        expect(showCalls, 1);
        expect(quitCalls, 1);
      },
    );

    test('cleans up icon, menu, items, and listeners when setVisible returns false', () async {
      final adapter = buildAdapter(
        createTrayIcon: () {
          final icon = _FakeNativeTrayIcon()..visibleResult = false;
          createdIcons.add(icon);
          return icon;
        },
      );

      final ok = await adapter.setup(
        config: const TrayConfig(iconAsset: 'assets/tray.ico'),
        onActivate: () {},
        onShow: () {},
        onQuit: () {},
      );

      expect(ok, isFalse);
      final icon = createdIcons.single;
      expect(icon.disposed, isTrue);
      expect(icon.listeners, isEmpty);
      expect(icon.removedListenerIds, hasLength(1));
      expect(icon.contextMenu, isNull);
      expect(createdMenus.single.disposed, isTrue);
      expect(createdItems.every((i) => i.disposed), isTrue);
      expect(createdItems.every((i) => i.listeners.isEmpty), isTrue);
    });

    test('cleans up icon when Menu.create returns null', () async {
      final adapter = buildAdapter(createMenu: () => null);

      final ok = await adapter.setup(
        config: const TrayConfig(iconAsset: 'assets/tray.ico'),
        onActivate: () {},
        onShow: () {},
        onQuit: () {},
      );

      expect(ok, isFalse);
      expect(createdIcons.single.disposed, isTrue);
      expect(createdItems, isEmpty);
    });

    test(
      'cleans up partial items, menu, and icon when quit MenuItem returns null',
      () async {
        final adapter = buildAdapter(
          createMenuItem: (label, type) {
            if (label == 'Quit') return null;
            final item = _FakeNativeMenuItem(label, type);
            createdItems.add(item);
            return item;
          },
        );

        final ok = await adapter.setup(
          config: const TrayConfig(iconAsset: 'assets/tray.ico'),
          onActivate: () {},
          onShow: () {},
          onQuit: () {},
        );

        expect(ok, isFalse);
        expect(createdIcons.single.disposed, isTrue);
        expect(createdMenus.single.disposed, isTrue);
        expect(createdItems, hasLength(2));
        expect(createdItems.every((i) => i.disposed), isTrue);
        expect(createdItems.every((i) => i.listeners.isEmpty), isTrue);
      },
    );

    test('cleans up partial resources and returns false when MenuItem creation throws', () async {
      final adapter = buildAdapter(
        createMenuItem: (label, type) {
          if (label == 'Quit') throw StateError('native menu failure');
          final item = _FakeNativeMenuItem(label, type);
          createdItems.add(item);
          return item;
        },
      );

      final ok = await adapter.setup(
        config: const TrayConfig(iconAsset: 'assets/tray.ico'),
        onActivate: () {},
        onShow: () {},
        onQuit: () {},
      );

      expect(ok, isFalse);
      expect(createdIcons.single.disposed, isTrue);
      expect(createdMenus.single.disposed, isTrue);
      expect(createdItems, hasLength(2));
      expect(createdItems.every((i) => i.disposed), isTrue);
      expect(createdItems.every((i) => i.listeners.isEmpty), isTrue);
    });
  });

  group('TrayManagerAdapter.setMenuItems and dispose', () {
    test('setMenuItems clears context menu and disposes previous menu, items, and listeners', () async {
      final adapter = buildAdapter();
      await adapter.setup(
        config: const TrayConfig(iconAsset: 'assets/tray.ico'),
        onActivate: () {},
        onShow: () {},
        onQuit: () {},
      );

      final initialMenu = createdMenus.single;
      final initialItems = List.of(createdItems);
      final icon = createdIcons.single;
      var statusTapped = 0;

      await adapter.setMenuItems(
        showLabel: 'Open',
        quitLabel: 'Exit',
        items: [
          TrayMenuItem(
            id: 'sync',
            label: 'Sync Now',
            checked: true,
            onTap: () => statusTapped++,
          ),
        ],
        onShow: () {},
        onQuit: () {},
      );

      // Previous menu/items/listeners were cleared and disposed.
      expect(
        icon.contextMenuHistory,
        containsAllInOrder([initialMenu, null, createdMenus[1]]),
      );
      expect(initialMenu.disposed, isTrue);
      expect(initialItems.every((i) => i.disposed), isTrue);
      expect(initialItems.every((i) => i.listeners.isEmpty), isTrue);

      // New menu is active and custom item listener works.
      expect(createdMenus, hasLength(2));
      expect(createdMenus[1].disposed, isFalse);
      final customItem = createdItems.firstWhere(
        (i) => i.itemLabel == 'Sync Now',
      );
      expect(customItem.itemType, nativeapi.MenuItemType.checkbox);
      expect(customItem.state, nativeapi.MenuItemState.checked);
      customItem.emitClick();
      expect(statusTapped, 1);
    });

    test('dispose clears context menu, removes listeners, and disposes icon, menu, and items', () async {
      final adapter = buildAdapter();
      await adapter.setup(
        config: const TrayConfig(iconAsset: 'assets/tray.ico'),
        onActivate: () {},
        onShow: () {},
        onQuit: () {},
      );

      final icon = createdIcons.single;
      final menu = createdMenus.single;
      final items = List.of(createdItems);

      await adapter.dispose();
      // Idempotent second dispose does not throw.
      await adapter.dispose();

      expect(icon.contextMenu, isNull);
      expect(icon.listeners, isEmpty);
      expect(icon.removedListenerIds, hasLength(1));
      expect(icon.disposed, isTrue);
      expect(menu.disposed, isTrue);
      expect(items.every((i) => i.disposed), isTrue);
      expect(items.every((i) => i.listeners.isEmpty), isTrue);
    });
  });
}
