"""Web / Windows : retire Firebase (push Android uniquement) et remplace PushService par une version vide."""
import re
from pathlib import Path

p = Path('pubspec.yaml')
t = p.read_text()
t = re.sub(r'^\s*firebase_(core|messaging):.*\n', '', t, flags=re.M)
p.write_text(t)
Path('lib/core/services/push_service.dart').write_text("""import 'billing_service.dart';
import 'notification_service.dart';

/// Version sans push (web / Windows).
class PushService {
  PushService(BillingService b, NotificationService n, Future<void> Function() f);
  static bool get enabled => false;
  Future<void> init() async {}
}
""")
print('Firebase retiré.')
