import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import '../constants/app_constants.dart';
import '../constants/notif_channels.dart';
import 'billing_service.dart';
import 'notification_service.dart';

/// Notifications push (Firebase). Initialisé avec les valeurs du build, sans fichier google-services.json.
class PushService {
  PushService(this._billing, this._notif, this._onMessage);
  final BillingService _billing;
  final NotificationService _notif;
  final Future<void> Function() _onMessage;
  bool _done = false;

  static bool get enabled => AppTexts.fbProjectId.isNotEmpty && AppTexts.fbAppId.isNotEmpty && AppTexts.fbApiKey.isNotEmpty;

  Future<void> init() async {
    if (!enabled || _done || !BillingService.enabled) return;
    _done = true;
    try {
      await Firebase.initializeApp(
          options: const FirebaseOptions(
              apiKey: AppTexts.fbApiKey,
              appId: AppTexts.fbAppId,
              messagingSenderId: AppTexts.fbSenderId,
              projectId: AppTexts.fbProjectId));
      final m = FirebaseMessaging.instance;
      await m.requestPermission();
      await m.subscribeToTopic('all');
      final t = await m.getToken();
      if (t != null) await _billing.registerPushToken(t);
      m.onTokenRefresh.listen((t) => _billing.registerPushToken(t));
      // App ouverte : Android n'affiche pas le push tout seul, on l'affiche nous-mêmes.
      FirebaseMessaging.onMessage.listen((msg) async {
        final n = msg.notification;
        if (n != null) await _notif.show(NotifChannel.info, msg.hashCode & 0x7fffffff, n.title ?? '', n.body ?? '');
        await _onMessage();
      });
      FirebaseMessaging.onMessageOpenedApp.listen((_) => _onMessage());
    } catch (_) {
      _done = false;
    }
  }
}
