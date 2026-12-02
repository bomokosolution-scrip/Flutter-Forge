import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'app.dart';
import 'core/providers.dart';
import 'core/services/notification_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final notifications = NotificationService();
  await Future.wait([notifications.init(), initializeDateFormatting()]);
  runApp(ProviderScope(
    overrides: [notificationProvider.overrideWithValue(notifications)],
    child: const ForgeApp(),
  ));
}
