import 'package:flutter_local_notifications/flutter_local_notifications.dart';

/// Les 3 canaux de notification, chacun avec sa propre icône monochrome
/// (android/app/src/main/res/drawable/ic_stat_*.xml).
enum NotifChannel {
  build('build_status', 'Build Status', 'Progression et fin de compilation',
      Importance.high, Priority.high, true, 'ic_stat_build'),
  sync('github_sync', 'GitHub Sync', 'Résultat des téléversements',
      Importance.defaultImportance, Priority.defaultPriority, true, 'ic_stat_sync'),
  info('info', 'Info', 'Messages généraux de FlutterForge', Importance.low,
      Priority.low, false, 'ic_stat_info');

  const NotifChannel(this.id, this.title, this.description, this.importance,
      this.priority, this.sound, this.icon);
  final String id, title, description, icon;
  final Importance importance;
  final Priority priority;
  final bool sound;
}
