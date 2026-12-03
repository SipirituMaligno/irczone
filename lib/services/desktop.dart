import 'dart:io';
import 'dart:ui' show Size;

import 'package:flutter/foundation.dart';
import 'package:tray_manager/tray_manager.dart';
import 'package:window_manager/window_manager.dart';

import '../platform.dart';

/// Linux desktop integration: tray icon, close-to-tray, window title.
class Desktop with TrayListener, WindowListener {
  static final Desktop instance = Desktop._();
  Desktop._();

  /// When true, closing the window hides it to the tray instead of quitting.
  bool closeToTray = true;

  /// Set by AppState: called before quitting (sends QUIT to the servers).
  Future<void> Function()? onQuit;

  bool _ready = false;
  bool _trayOk = false;
  int _unread = -1;

  Future<void> init() async {
    if (!Plat.trayAndDcc) return;
    try {
      await windowManager.ensureInitialized();
      await windowManager.waitUntilReadyToShow(
          const WindowOptions(
            title: 'IRCzone',
            minimumSize: Size(720, 480),
            center: true,
          ), () async {
        await windowManager.show();
        await windowManager.focus();
      });
      await windowManager.setPreventClose(true);
      windowManager.addListener(this);
      _ready = true;
    } catch (e) {
      debugPrint('window manager unavailable: $e');
    }
    try {
      await trayManager.setIcon('assets/tray_icon.png');
      await trayManager.setToolTip('IRCzone');
      await _menu();
      trayManager.addListener(this);
      _trayOk = true;
    } catch (e) {
      // Some desktops have no tray (e.g. plain GNOME without the extension).
      debugPrint('tray unavailable: $e');
      _trayOk = false;
    }
  }

  Future<void> _menu() async {
    await trayManager.setContextMenu(Menu(items: [
      MenuItem(key: 'show', label: 'Open IRCzone'),
      MenuItem.separator(),
      MenuItem(key: 'quit', label: 'Quit'),
    ]));
  }

  /// Shows unread count in the window title and tray tooltip.
  Future<void> setUnread(int n) async {
    if (!_ready || n == _unread) return;
    _unread = n;
    try {
      await windowManager.setTitle(n > 0 ? 'IRCzone ($n)' : 'IRCzone');
      if (_trayOk) {
        await trayManager.setToolTip(n > 0 ? 'IRCzone – $n unread' : 'IRCzone');
      }
    } catch (_) {}
  }

  Future<void> showWindow() async {
    if (!_ready) return;
    await windowManager.show();
    await windowManager.focus();
  }

  Future<void> quit() async {
    try {
      await onQuit?.call();
    } catch (_) {}
    if (_trayOk) {
      try {
        await trayManager.destroy();
      } catch (_) {}
    }
    try {
      await windowManager.setPreventClose(false);
      await windowManager.destroy();
    } catch (_) {}
    exit(0);
  }

  // ---- window events
  @override
  void onWindowClose() async {
    if (closeToTray && _trayOk) {
      await windowManager.hide();
    } else {
      await quit();
    }
  }

  // ---- tray events
  @override
  void onTrayIconMouseDown() {
    showWindow();
  }

  @override
  void onTrayIconRightMouseDown() {
    trayManager.popUpContextMenu();
  }

  @override
  void onTrayMenuItemClick(MenuItem menuItem) {
    switch (menuItem.key) {
      case 'show':
        showWindow();
        break;
      case 'quit':
        quit();
        break;
    }
  }
}
