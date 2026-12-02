import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/providers.dart';
import '../../core/services/notification_service.dart';
import '../../core/services/storage_service.dart';

class AppSettings {
  const AppSettings({
    this.themeMode = ThemeMode.system,
    this.lang = 'fr',
    this.onboarded = false,
    this.notifications = true,
    this.loaded = false,
  });
  final ThemeMode themeMode;
  final String lang;
  final bool onboarded, notifications, loaded;

  AppSettings copyWith({ThemeMode? themeMode, String? lang, bool? onboarded, bool? notifications}) =>
      AppSettings(
        themeMode: themeMode ?? this.themeMode,
        lang: lang ?? this.lang,
        onboarded: onboarded ?? this.onboarded,
        notifications: notifications ?? this.notifications,
        loaded: true,
      );
}

class SettingsController extends StateNotifier<AppSettings> {
  SettingsController(this._s, this._n) : super(const AppSettings()) {
    _load();
  }
  final StorageService _s;
  final NotificationService _n;

  Future<void> _load() async {
    try {
      await _loadValues();
    } catch (_) {
      state = const AppSettings(loaded: true); // valeurs par défaut
    }
  }

  Future<void> _loadValues() async {
    final theme = await _s.read('theme');
    final lang = await _s.read('lang');
    final ob = await _s.read('onboarded');
    final notif = await _s.read('notif');
    _n.enabled = notif != '0';
    state = AppSettings(
      themeMode: ThemeMode.values.firstWhere((m) => m.name == theme, orElse: () => ThemeMode.system),
      lang: lang ?? 'fr',
      onboarded: ob == '1',
      notifications: notif != '0',
      loaded: true,
    );
  }

  Future<void> setTheme(ThemeMode m) async {
    state = state.copyWith(themeMode: m);
    await _s.write('theme', m.name);
  }

  Future<void> setLang(String l) async {
    state = state.copyWith(lang: l);
    await _s.write('lang', l);
  }

  Future<void> setOnboarded() async {
    state = state.copyWith(onboarded: true);
    await _s.write('onboarded', '1');
  }

  Future<void> setNotifications(bool v) async {
    _n.enabled = v;
    state = state.copyWith(notifications: v);
    await _s.write('notif', v ? '1' : '0');
  }
}

final settingsProvider = StateNotifierProvider<SettingsController, AppSettings>(
    (ref) => SettingsController(ref.read(storageProvider), ref.read(notificationProvider)));
