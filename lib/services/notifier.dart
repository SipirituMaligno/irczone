import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import '../irc/format.dart';

class Notifier {
  static final _plugin = FlutterLocalNotificationsPlugin();
  static int _id = 1000;

  /// Called when the user clicks a notification. The payload is
  /// "networkId\nchatName".
  static void Function(String payload)? onOpen;

  /// Desktop: notifications can be switched off in Settings.
  static bool enabled = true;

  static Future<void> init() async {
    final settings = InitializationSettings(
      android: const AndroidInitializationSettings('@mipmap/ic_launcher'),
      iOS: const DarwinInitializationSettings(),
      macOS: const DarwinInitializationSettings(),
      linux: LinuxInitializationSettings(
        defaultActionName: 'Open',
        defaultIcon: AssetsLinuxIcon('assets/tray_icon.png'),
      ),
    );
    try {
      await _plugin.initialize(settings,
          onDidReceiveNotificationResponse: (r) {
        final p = r.payload;
        if (p != null && p.isNotEmpty) onOpen?.call(p);
      });
      await _plugin
          .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin>()
          ?.requestNotificationsPermission();
      await _plugin
          .resolvePlatformSpecificImplementation<
              IOSFlutterLocalNotificationsPlugin>()
          ?.requestPermissions(alert: true, badge: true, sound: true);
      await _plugin
          .resolvePlatformSpecificImplementation<
              MacOSFlutterLocalNotificationsPlugin>()
          ?.requestPermissions(alert: true, badge: true, sound: true);
    } catch (_) {
      // No notification service (e.g. a minimal Linux desktop): chat still works.
      enabled = false;
    }
  }

  static Future<void> mention(String network, String where, String from,
      String text,
      {required bool isPrivate, String payload = ''}) async {
    if (!enabled) return;
    const details = NotificationDetails(
      android: AndroidNotificationDetails(
        'irczone_mentions',
        'Mentions & private messages',
        channelDescription: 'When someone says your nick or messages you.',
        importance: Importance.high,
        priority: Priority.high,
      ),
      iOS: DarwinNotificationDetails(presentSound: true, presentAlert: true),
      macOS: DarwinNotificationDetails(presentSound: true, presentAlert: true),
      linux: LinuxNotificationDetails(
        category: LinuxNotificationCategory.imReceived,
        urgency: LinuxNotificationUrgency.normal,
      ),
    );
    final title = isPrivate ? 'PM from $from' : '$from in $where';
    try {
      await _plugin.show(_id++, title, stripFormatting(text), details,
          payload: payload);
    } catch (_) {}
  }
}
