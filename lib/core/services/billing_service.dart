import 'package:dio/dio.dart';
import '../constants/app_constants.dart';
import 'storage_service.dart';

enum Plan { free, pro, promax }

class Quota {
  const Quota(this.pub, this.priv);
  final int pub, priv;
}

const planQuota = {Plan.free: Quota(2, 0), Plan.pro: Quota(20, 1), Plan.promax: Quota(100, 5)};

class Subscription {
  const Subscription({this.plan = Plan.free, this.exp, this.usedPub = 0, this.usedPriv = 0});
  final Plan plan;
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
    return Subscription.fromJson(r.data as Map<String, dynamic>);
  }

  /// Renvoie l'URL de paiement Affrisend.
  Future<String> checkout(Plan plan, {String currency = 'USD'}) async {
    final r = await _dio.post<dynamic>('/v1/checkout', data: {'plan': plan.name, 'currency': currency}, options: await _auth());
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
      final free = d['plan'] == 'free';
      throw QuotaException(d['private'] == true
          ? 'Les projets privés ne sont pas inclus dans votre plan. Passez à Pro pour en créer.'
          : free
              ? 'Limite du plan gratuit atteinte : vous ne pouvez créer que ${d['limit']} projets. Passez à Pro pour en ajouter.'
              : 'Limite de projets publics atteinte (${d['limit']}). Passez à un plan supérieur.');
    }
    throw QuotaException('Vérification de l\'abonnement impossible. Vérifiez votre connexion.');
  }
}
