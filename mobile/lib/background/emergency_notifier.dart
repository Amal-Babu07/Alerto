import 'package:flutter_local_notifications/flutter_local_notifications.dart';

class EmergencyNotifier {
  EmergencyNotifier._();

  static final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  static bool _initialized = false;

  static const AndroidNotificationChannel _channel = AndroidNotificationChannel(
    'alerto_emergency',
    'Alerto Emergency',
    description: 'Emergency and victim verification alerts',
    importance: Importance.max,
    playSound: true,
    enableVibration: true,
  );

  static Future<void> ensureInitialized() async {
    if (_initialized) return;
    try {
      const android = AndroidInitializationSettings('@mipmap/ic_launcher');
      const settings = InitializationSettings(android: android);
      await _plugin.initialize(settings);

      await _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >()
          ?.createNotificationChannel(_channel);
      _initialized = true;
    } catch (_) {
      // Do not crash app on notification plugin failures.
      _initialized = false;
    }
  }

  static Future<void> showVictimCheckAlert({
    required String alertId,
    required String body,
  }) async {
    try {
      await ensureInitialized();
      if (!_initialized) return;
      await _plugin.show(
        alertId.hashCode & 0x7fffffff,
        'Alerto Check-in',
        body,
        NotificationDetails(
          android: AndroidNotificationDetails(
            _channel.id,
            _channel.name,
            channelDescription: _channel.description,
            importance: Importance.max,
            priority: Priority.max,
            category: AndroidNotificationCategory.alarm,
            ticker: 'alerto_sos_check',
            fullScreenIntent: true,
            ongoing: true,
            autoCancel: false,
            visibility: NotificationVisibility.public,
            playSound: true,
            enableVibration: true,
          ),
        ),
        payload: 'victim_check:$alertId',
      );
    } catch (_) {
      // Keep app stable.
    }
  }

  static Future<void> showSosSent({required String body}) async {
    try {
      await ensureInitialized();
      if (!_initialized) return;
      await _plugin.show(
        4042,
        'Alerto Update',
        body,
        NotificationDetails(
          android: AndroidNotificationDetails(
            _channel.id,
            _channel.name,
            channelDescription: _channel.description,
            importance: Importance.high,
            priority: Priority.high,
            category: AndroidNotificationCategory.status,
            ticker: 'alerto_sos_sent',
            playSound: true,
            enableVibration: true,
          ),
        ),
      );
    } catch (_) {
      // Keep app stable.
    }
  }

  static Future<void> cancelVictimCheck(String alertId) async {
    try {
      await ensureInitialized();
      if (!_initialized) return;
      await _plugin.cancel(alertId.hashCode & 0x7fffffff);
    } catch (_) {
      // Keep app stable.
    }
  }

  static Future<void> cancelAllEmergency() async {
    try {
      if (!_initialized) return;
      await _plugin.cancelAll();
    } catch (_) {
      // Keep app stable.
    }
  }
}
