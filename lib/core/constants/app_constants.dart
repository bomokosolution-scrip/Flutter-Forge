import 'package:flutter/material.dart';

class AppColors {
  static const primary = Color(0xFF0D47A1);
  static const accent = Color(0xFF00BCD4);
  static const lightBg = Color(0xFFF8FAFC);
  static const darkBg = Color(0xFF0B1220);
  static const success = Color(0xFF2E7D32);
  static const danger = Color(0xFFC62828);
  static const warning = Color(0xFFEF6C00);
}

class AppTexts {
  static const name = 'FlutterForge';
  static const slogan = 'Build ton app Flutter depuis ton téléphone.';
  static const developer = 'Bomoko Solution';
  static const version = '1.0.0';
  /// Numéro de build = numéro d'exécution GitHub (injecté par le workflow). Comparé au build publié dans le panel admin.
  static const fbApiKey = String.fromEnvironment('FB_API_KEY');
  static const fbAppId = String.fromEnvironment('FB_APP_ID');
  static const fbSenderId = String.fromEnvironment('FB_SENDER_ID');
  static const fbProjectId = String.fromEnvironment('FB_PROJECT_ID');
  static const appBuild = int.fromEnvironment('APP_BUILD', defaultValue: 1);
  static const waUrl = 'https://wa.me/243891989036';
  static const waMessage =
      "Bonjour Bomoko Solution, j'utilise FlutterForge et j'aimerais échanger avec vous.";
  /// Client ID de l'OAuth App GitHub (Device Flow). Fourni au build : --dart-define=GH_CLIENT_ID=...
  static const githubClientId = String.fromEnvironment('GH_CLIENT_ID');
  /// URL du Worker de facturation. Vide = abonnements désactivés. --dart-define=BILLING_URL=...
  static const billingUrl = String.fromEnvironment('BILLING_URL');
  static const tokenUrl =
      'https://github.com/settings/tokens/new?scopes=repo,workflow&description=FlutterForge';
}

class AppAssets {
  static const logo = 'assets/images/logo.svg';
  static const whatsapp = 'assets/images/whatsapp.svg';
  static const splash = 'assets/lottie/splash.json';
  static const loading = 'assets/lottie/loading.json';
  static const success = 'assets/lottie/success.json';
  static const error = 'assets/lottie/error.json';
}
