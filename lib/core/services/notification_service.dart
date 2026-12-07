import 'dart:io' show Platform;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import '../constants/notif_channels.dart';

class NotificationService {
  final FlutterLocalNotificationsPlugin _plugin = FlutterLocalNotificationsPlugin();
  bool enabled = true;
  bool _ready = false;

  AndroidFlutterLocalNotificationsPlugin? get _android => _plugin
      .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();

  static bool get _supported => !kIsWeb && (Platform.isAndroid || Platform.isIOS);

  Future<void> init() async {
    if (!_supported) return;
    const settings = InitializationSettings(
      android: AndroidInitializationSettings('ic_stat_info'),
      iOS: DarwinInitializationSettings(
          requestAlertPermission: false,
          requestBadgePermission: false,
          requestSoundPermission: false),
    );
    await _plugin.initialize(settings);
    for (final c in NotifChannel.values) {
      await _android?.createNotificationChannel(AndroidNotificationChannel(
        c.id, c.title,
        description: c.description,
        importance: c.importance,
        playSound: c.sound,
        enableVibration: c.sound,
      ));
    }
    _ready = true;
  }

  /// À appeler au bon moment (après validation du token) : Android 13+ et iOS.
  Future<bool> requestPermission() async {
    if (!_supported) return false;
    final a = await _android?.requestNotificationsPermission();
    final i = await _plugin
        .resolvePlatformSpecificImplementation<IOSFlutterLocalNotificationsPlugin>()
        ?.requestPermissions(alert: true, badge: true, sound: true);
    return a ?? i ?? true;
  }

  Future<void> show(NotifChannel c, int id, String title, String body,
      {bool ongoing = false}) async {
    if (!enabled || !_ready) return;
    try {
      await _plugin.show(
        id, title, body,
        NotificationDetails(
          android: AndroidNotificationDetails(
            c.id, c.title,
            channelDescription: c.description,
            importance: c.importance,
            priority: c.priority,
            icon: c.icon,
            largeIcon: const DrawableResourceAndroidBitmap('ic_large'),
            playSound: c.sound,
            ongoing: ongoing,
            showProgress: ongoing,
            indeterminate: ongoing,
            onlyAlertOnce: ongoing,
          ),
          iOS: DarwinNotificationDetails(presentSound: c.sound),
        ),
      );
    } catch (_) {
      // Une notification ratée ne doit jamais casser le flux principal.
    }
  }

  Future<void> cancel(int id) => _plugin.cancel(id);
}
