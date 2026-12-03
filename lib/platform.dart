import 'dart:io' show Platform;

/// Where the app is running, in one place.
class Plat {
  static bool get linux => Platform.isLinux;
  static bool get mobile => Platform.isAndroid || Platform.isIOS;
  static bool get desktop =>
      Platform.isLinux || Platform.isMacOS || Platform.isWindows;

  /// The Linux version is free for every network: no store, no paywall.
  static bool get freeForAll => Platform.isLinux;

  /// Linux-only extras: tray icon, close-to-tray, DCC file transfers.
  static bool get trayAndDcc => Platform.isLinux;

  static String get clientName => Platform.isLinux
      ? 'IRCzone for Linux'
      : Platform.isMacOS
          ? 'IRCzone for Mac'
          : 'IRCzone mobile';
}
