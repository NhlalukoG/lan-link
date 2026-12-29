import 'dart:io';

import 'package:tray_manager/tray_manager.dart';
import 'package:window_manager/window_manager.dart';

import 'host_runtime.dart';

/// Top-bar tray icon. On GNOME the panel owns clicks, so the menu is the switch.
class LanTray {
  LanTray({
    required this.runtime,
    required this.onQuit,
  });

  final HostRuntime runtime;
  final Future<void> Function() onQuit;
  TrayIcon? _icon;
  Window? _window;
  bool _ready = false;

  Future<void> install() async {
    if (!Platform.isLinux) return;
    _window = await _waitForWindow();
    _window?.addListener((event) {
      if (event is WindowCloseRequestedEvent) {
        event.request.cancel();
        _window?.hide();
      }
    });
    _icon = TrayIcon.create();
    if (_icon == null) {
      throw StateError('Tray icon is not available');
    }
    runtime.addListener(_sync);
    await _sync();
    _ready = true;
  }

  Future<void> dispose() async {
    if (!_ready) return;
    runtime.removeListener(_sync);
    _icon?.setVisible(false);
    _icon?.dispose();
    _icon = null;
  }

  Future<void> showWindow() async {
    final window = _window ?? WindowManager.instance.getCurrent();
    window?.show();
    window?.focus();
  }

  Future<Window?> _waitForWindow() async {
    for (var i = 0; i < 40; i++) {
      final window = WindowManager.instance.getCurrent();
      if (window != null) return window;
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    return WindowManager.instance.getCurrent();
  }

  Future<void> _sync() async {
    final icon = _icon;
    if (icon == null) return;
    final asset = runtime.running
        ? 'assets/icons/tray-on.png'
        : 'assets/icons/tray-off.png';
    icon.icon = ImageAsset.fromAsset(asset);
    icon.setTooltip(runtime.tooltip);
    icon.setContextMenu(_menu());
    icon.setContextMenuTrigger(ContextMenuTrigger.clicked);
    icon.setVisible(true);
  }

  Menu _menu() {
    final menu = Menu.create()!;
    final status = MenuItem.createWithLabelAndType(
      runtime.running ? 'LanLink is on' : 'LanLink is off',
      MenuItemType.normal,
    )!;
    status.isEnabled = false;
    menu.addItem(status);

    final toggle = MenuItem.createWithLabelAndType(
      runtime.running ? 'Turn off' : 'Turn on',
      MenuItemType.normal,
    )!;
    toggle.isEnabled = !runtime.busy;
    toggle.addListener((event) {
      if (event is MenuItemClickedEvent) {
        runtime.toggle().then((_) {}, onError: (_) {});
      }
    });
    menu.addItem(toggle);
    menu.addSeparator();

    final open = MenuItem.createWithLabelAndType('Open LanLink', MenuItemType.normal)!;
    open.addListener((event) {
      if (event is MenuItemClickedEvent) showWindow();
    });
    menu.addItem(open);

    final quit = MenuItem.createWithLabelAndType('Quit', MenuItemType.normal)!;
    quit.addListener((event) {
      if (event is MenuItemClickedEvent) onQuit();
    });
    menu.addItem(quit);
    return menu;
  }
}
