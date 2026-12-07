import 'dart:convert';
import 'package:dio/dio.dart';
import '../constants/app_constants.dart';
import 'storage_service.dart';

enum Plan { free, pro, promax, superpro }

class Quota {
  const Quota(this.pub, this.priv);
  final int pub, priv;
}

const planQuota = {
  Plan.free: Quota(2, 0),
  Plan.pro: Quota(20, 1),
  Plan.promax: Quota(100, 5),
  Plan.superpro: Quota(999999, 999999),
};
const planNames = {Plan.free: 'Gratuit', Plan.pro: 'Pro', Plan.promax: 'Pro Max', Plan.superpro: 'Super Pro'};

/// Affiche ∞ pour les quotas illimités.
String limitText(int n) => n >= 100000 ? '∞' : '$n';

class Subscription {
  const Subscription({this.plan = Plan.free, this.exp, this.usedPub = 0, this.usedPriv = 0, this.prices = const {}});
  final Plan plan;
  /// {'USD': {'pro': 10, ...}, 'CDF': {...}} — fourni par le serveur.
  final Map<String, Map<String, num>> prices;
  String get label => planNames[plan]!;
  final DateTime? exp;
  final int usedPub, usedPriv;
  Quota get quota => planQuota[plan]!;
  bool get isPaid => plan != Plan.free;
  int get daysLeft => exp == null ? 0 : exp!.difference(DateTime.now()).inDays + 1;

  factory Subscription.fromJson(Map<String, dynamic> j) => Subscription(
        plan: Plan.values.firstWhere((p) => p.name == j['plan'], orElse: () => Plan.free),
        exp: j['exp'] == null ? null : DateTime.fromMillisecondsSinceEpoch((j['exp'] as num).toInt() * 1000),
        usedPub: (j['usage']?['pub'] as int?) ?? 0,
        usedPriv: (j['usage']?['priv'] as int?) ?? 0,
        prices: ((j['prices'] as Map?) ?? {}).map((k, v) => MapEntry(
            k as String, ((v as Map).map((a, b) => MapEntry(a as String, b as num))))),
      );
}

class QuotaException implements Exception {
  QuotaException(this.message);
  final String message;
}

class BillingService {
  BillingService(this._storage);
  final StorageService _storage;
  static bool get enabled => AppTexts.billingUrl.isNotEmpty;
  late final _dio = Dio(BaseOptions(
      baseUrl: AppTexts.billingUrl,
      connectTimeout: const Duration(seconds: 15),
      receiveTimeout: const Duration(seconds: 20),
      validateStatus: (s) => s != null && s < 500));

  Future<Options> _auth() async =>
      Options(headers: {'Authorization': 'Bearer ${await _storage.readToken() ?? ''}'});

  Future<Subscription> me() async {
    final r = await _dio.get<dynamic>('/v1/me', options: await _auth());
    if (r.statusCode != 200) throw QuotaException('Service d\'abonnement indisponible.');
    final sub = Subscription.fromJson(r.data as Map<String, dynamic>);
    try {
      await _storage.write('sub_cache', jsonEncode(r.data));
    } catch (_) {}
    return sub;
  }

  Future<Subscription?> cachedMe() async {
    try {
      final raw = await _storage.read('sub_cache');
      if (raw == null) return null;
      return Subscription.fromJson(Map<String, dynamic>.from(jsonDecode(raw) as Map));
    } catch (_) {
      return null;
    }
  }

  /// Messages envoyés par l'administrateur (généraux + personnels).
  Future<void> registerPushToken(String token) async {
    if (!enabled) return;
    await _dio.post<dynamic>('/v1/push-token', data: {'token': token}, options: await _auth());
  }

  Future<List<Map<String, dynamic>>> inbox() async {
    final r = await _dio.get<dynamic>('/v1/inbox', options: await _auth());
    if (r.statusCode != 200) return [];
    final d = r.data as Map<String, dynamic>;
    return [...(d['broadcast'] as List? ?? []), ...(d['personal'] as List? ?? [])].cast<Map<String, dynamic>>();
  }

  /// Dernière mise à jour publiée (ou null).
  Future<Map<String, dynamic>?> promo() async {
    final r = await _dio.get<dynamic>('/v1/promo');
    final p = (r.data as Map?)?['promo'];
    return p is Map ? Map<String, dynamic>.from(p) : null;
  }

  Future<Map<String, dynamic>?> appUpdate() async {
    final r = await _dio.get<dynamic>('/v1/app-update');
    if (r.statusCode != 200) return null;
    return (r.data as Map<String, dynamic>)['update'] as Map<String, dynamic>?;
  }

  /// Renvoie l'URL de paiement Affrisend.
  Future<String> checkout(Plan plan, String currency) async {
    final r = await _dio.post<dynamic>('/v1/checkout',
        data: {'plan': plan.name, 'currency': currency}, options: await _auth());
    if (r.statusCode != 200) throw QuotaException('Impossible de lancer le paiement. Réessayez.');
    return (r.data as Map<String, dynamic>)['payment_url'] as String;
  }

  /// Lève [QuotaException] si le quota du plan est atteint. No-op si la facturation est désactivée.
  Future<void> registerProject(String fullName, {required bool isPrivate}) async {
    if (!enabled) return;
    final r = await _dio.post<dynamic>('/v1/projects',
        data: {'repo': fullName, 'private': isPrivate}, options: await _auth());
    if (r.statusCode == 200) return;
    if (r.statusCode == 402) {
      final d = r.data as Map<String, dynamic>;
      throw QuotaException(d['private'] == true
          ? 'Limite de projets privés atteinte (${d['limit']}). Passez à un plan supérieur.'
          : 'Limite de projets publics atteinte (${d['limit']}). Passez à un plan supérieur.');
    }
    throw QuotaException('Vérification de l\'abonnement impossible. Vérifiez votre connexion.');
  }
}
