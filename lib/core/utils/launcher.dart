import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../constants/app_constants.dart';

Future<void> openUrl(BuildContext context, String url, {bool inApp = false}) async {
  var ok = false;
  try {
    ok = await launchUrl(Uri.parse(url),
        mode: inApp ? LaunchMode.inAppBrowserView : LaunchMode.externalApplication);
  } catch (_) {}
  if (!ok && context.mounted) {
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text("Impossible d'ouvrir le lien.")));
  }
}

/// Ouvre WhatsApp avec un message pré-rempli vers Bomoko Solution.
Future<void> openWhatsApp(BuildContext context) =>
    openUrl(context, '${AppTexts.waUrl}?text=${Uri.encodeComponent(AppTexts.waMessage)}');
