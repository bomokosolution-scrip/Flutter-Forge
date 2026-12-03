import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/providers.dart';
import '../../core/services/billing_service.dart';
import '../../core/utils/launcher.dart';
import '../../shared/widgets/animated_card.dart';
import '../../shared/widgets/forge_button.dart';

class _Info {
  const _Info(this.plan, this.name, this.usd, this.cdf, this.color, this.perks);
  final Plan plan;
  final String name, usd, cdf;
  String price(String c) => c == 'CDF' ? cdf : usd;
  final Color color;
  final List<String> perks;
}

const _plans = [
  _Info(Plan.free, 'Gratuit', '0 \$', '0 FC', Colors.blueGrey, ['2 projets publics', 'Builds APK illimités']),
  _Info(Plan.pro, 'Pro', '10 \$ / mois', '200 FC / mois', Color(0xFF0D47A1),
      ['20 projets publics', '1 projet privé', 'Toutes les fonctionnalités']),
  _Info(Plan.promax, 'Pro Max', '25 \$ / mois', '500 FC / mois', Color(0xFF6A1B9A),
      ['100 projets publics', '5 projets privés', 'Toutes les fonctionnalités']),
];

class PremiumPage extends ConsumerStatefulWidget {
  const PremiumPage({super.key});
  @override
  ConsumerState<PremiumPage> createState() => _PremiumPageState();
}

class _PremiumPageState extends ConsumerState<PremiumPage> with WidgetsBindingObserver {
  Plan? _busy;
  Timer? _poll;
  int _polls = 0;
  Plan? _waiting;
  String _cur = 'USD';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _poll?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed && _waiting != null) _startPolling();
  }

  /// Après paiement, le webhook active l'abonnement côté serveur : on interroge quelques fois.
  void _startPolling() {
    _poll?.cancel();
    _polls = 0;
    _poll = Timer.periodic(const Duration(seconds: 4), (t) async {
      _polls++;
      ref.invalidate(subscriptionProvider);
      final sub = await ref.read(subscriptionProvider.future).catchError((_) => const Subscription());
      if (sub.plan == _waiting || _polls > 30) {
        t.cancel();
        if (mounted) {
          if (sub.plan == _waiting) _snack('Abonnement ${sub.plan.name.toUpperCase()} activé 🎉');
          setState(() => _waiting = null);
        }
      }
    });
  }

  void _snack(String m) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  Future<void> _buy(Plan plan) async {
    setState(() => _busy = plan);
    try {
      final url = await ref.read(billingProvider).checkout(plan, currency: _cur);
      _waiting = plan;
      if (mounted) await openUrl(context, url, inApp: true);
      _startPolling();
    } on QuotaException catch (e) {
      if (mounted) _snack(e.message);
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final sub = ref.watch(subscriptionProvider);
    final t = Theme.of(context).textTheme;
    final cur = sub.valueOrNull ?? const Subscription();
    return Scaffold(
      appBar: AppBar(title: const Text('Premium')),
      body: RefreshIndicator(
        onRefresh: () => ref.refresh(subscriptionProvider.future),
        child: ListView(physics: const AlwaysScrollableScrollPhysics(), padding: const EdgeInsets.all(16), children: [
          if (sub.hasError)
            const AnimatedCard(child: Text('Impossible de charger votre abonnement. Tirez pour réessayer.')),
          AnimatedCard(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Votre plan : ${_plans.firstWhere((p) => p.plan == cur.plan).name}', style: t.titleLarge),
            if (cur.isPaid) Text('Expire dans ${cur.daysLeft} jour(s)', style: t.bodySmall),
            const SizedBox(height: 12),
            if (!cur.isPaid)
              Container(
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                    color: Colors.orange.withOpacity(0.15), borderRadius: BorderRadius.circular(10)),
                child: const Row(children: [
                  Icon(Icons.info_outline, color: Colors.orange),
                  SizedBox(width: 8),
                  Expanded(
                      child: Text(
                          'Plan gratuit : limité à 2 projets. Passez à Pro pour créer plus de projets.')),
                ]),
              ),
            _bar('Projets publics', cur.usedPub, cur.quota.pub),
            const SizedBox(height: 8),
            _bar('Projets privés', cur.usedPriv, cur.quota.priv),
            if (_waiting != null) ...[
              const SizedBox(height: 12),
              const Row(children: [
                SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
                SizedBox(width: 10),
                Expanded(child: Text('Confirmation du paiement en cours…')),
              ]),
            ],
          ])),
          Center(
              child: SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'USD', label: Text('USD (\$)')),
              ButtonSegment(value: 'CDF', label: Text('CDF (FC)')),
            ],
            selected: {_cur},
            onSelectionChanged: (s) => setState(() => _cur = s.first),
          )),
          const SizedBox(height: 8),
          for (final p in _plans.skip(1))
            AnimatedCard(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Icon(Icons.workspace_premium, color: p.color),
                const SizedBox(width: 8),
                Text(p.name, style: t.titleLarge?.copyWith(color: p.color)),
                const Spacer(),
                Text(p.price(_cur), style: t.titleMedium),
              ]),
              const SizedBox(height: 10),
              for (final k in p.perks)
                Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Row(children: [
                      const Icon(Icons.check_circle, size: 18, color: Color(0xFF2E7D32)),
                      const SizedBox(width: 8),
                      Expanded(child: Text(k)),
                    ])),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: ForgeButton(
                  label: cur.plan == p.plan ? 'Renouveler (+30 jours)' : 'Choisir ${p.name}',
                  icon: Icons.lock_open,
                  loading: _busy == p.plan,
                  onPressed: _busy == null ? () => _buy(p.plan) : null,
                ),
              ),
            ])),
          const SizedBox(height: 4),
          Text('Paiement sécurisé par Mobile Money via AffriSend. Abonnement 30 jours, sans renouvellement automatique.',
              style: t.bodySmall, textAlign: TextAlign.center),
        ]),
      ),
    );
  }

  Widget _bar(String label, int used, int max) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('$label : $used / $max'),
        const SizedBox(height: 4),
        LinearProgressIndicator(
            value: max == 0 ? 0 : (used / max).clamp(0, 1).toDouble(),
            minHeight: 8,
            borderRadius: BorderRadius.circular(8)),
      ]);
}
