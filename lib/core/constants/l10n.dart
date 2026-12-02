import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../features/settings/settings_controller.dart';

/// Textes de navigation et des paramètres (FR / EN).
class L10n {
  const L10n(this.lang);
  final String lang;
  String get(String key) => (_m[lang] ?? _m['fr']!)[key] ?? key;

  static const _m = {
    'fr': {
      'home': 'Accueil', 'projects': 'Projets', 'settings': 'Paramètres',
      'about': 'À propos', 'contact': 'Contacter le développeur',
      'theme': 'Thème', 'language': 'Langue', 'notifications': 'Notifications',
      'token': 'Token GitHub', 'version': 'Version',
    },
    'en': {
      'home': 'Home', 'projects': 'Projects', 'settings': 'Settings',
      'about': 'About', 'contact': 'Contact the developer',
      'theme': 'Theme', 'language': 'Language', 'notifications': 'Notifications',
      'token': 'GitHub token', 'version': 'Version',
    },
  };
}

final stringsProvider = Provider<L10n>(
    (ref) => L10n(ref.watch(settingsProvider.select((s) => s.lang))));
