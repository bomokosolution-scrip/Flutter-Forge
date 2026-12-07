import 'dart:async';
import 'package:flutter/material.dart' hide Text;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutterforge/shared/widgets/tr_text.dart';
import '../../core/providers.dart';
import '../../core/services/billing_service.dart';

class PlanStyle {
  const PlanStyle(this.a, this.b, this.icon);
  final Color a, b;
  final IconData icon;
  static const _m = {
    Plan.free: PlanStyle(Color(0xFF37474F), Color(0xFF78909C), Icons.rocket_launch_outlined),
    Plan.pro: PlanStyle(Color(0xFF0D47A1), Color(0xFF42A5F5), Icons.bolt),
    Plan.promax: PlanStyle(Color(0xFF4A148C), Color(0xFFBA68C8), Icons.workspace_premium),
    Plan.superpro: PlanStyle(Color(0xFFBF360C), Color(0xFFFFB300), Icons.diamond),
  };
  static PlanStyle of(Plan p) => _m[p]!;
  LinearGradient get gradient => LinearGradient(colors: [a, b], begin: Alignment.topLeft, end: Alignment.bottomRight);
}

/// Reconstruit chaque seconde avec le temps restant avant [exp].
class CountdownBuilder extends ConsumerStatefulWidget {
  const CountdownBuilder({super.key, required this.exp, required this.builder});
  final DateTime exp;
  final Widget Function(BuildContext, Duration) builder;
  @override
  ConsumerState<CountdownBuilder> createState() => _CountdownState();
}

class _CountdownState extends ConsumerState<CountdownBuilder> {
  Timer? _t;
  bool _expiredSent = false;

  @override
  void initState() {
    super.initState();
    _t = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      if (widget.exp.isBefore(DateTime.now()) && !_expiredSent) {
        _expiredSent = true;
        ref.invalidate(subscriptionProvider);
      }
      setState(() {});
    });
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    var d = widget.exp.difference(DateTime.now());
    if (d.isNegative) d = Duration.zero;
    return widget.builder(context, d);
  }
}

String _two(int n) => n.toString().padLeft(2, '0');

/// Carte principale d'abonnement : dégradé, usage, compte à rebours en direct.
class PlanCard extends ConsumerWidget {
  const PlanCard({super.key, this.onTap});
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sub = ref.watch(subscriptionProvider).valueOrNull;
    final tt = Theme.of(context).textTheme;
    // Pas encore d'abonnement connu : carte neutre, jamais « Gratuit » par défaut.
    if (sub == null) {
      return Container(
        height: 150,
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surfaceContainerHighest.withOpacity(.5),
          borderRadius: BorderRadius.circular(28),
        ),
        alignment: Alignment.center,
        child: const SizedBox(width: 26, height: 26, child: CircularProgressIndicator(strokeWidth: 2.5)),
      );
    }
    final plan = sub.plan;
    final st = PlanStyle.of(plan);
    final pub = sub == null ? 0 : (sub.usedPub > sub.quota.pub ? sub.quota.pub : sub.usedPub);
    final priv = sub == null ? 0 : (sub.usedPriv > sub.quota.priv ? sub.quota.priv : sub.usedPriv);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(28),
        onTap: onTap,
        child: Ink(
          decoration: BoxDecoration(
            gradient: st.gradient,
            borderRadius: BorderRadius.circular(28),
            border: Border.all(color: Colors.white.withOpacity(.25)),
            boxShadow: [BoxShadow(color: st.b.withOpacity(.45), blurRadius: 24, offset: const Offset(0, 10))],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(28),
            child: Stack(children: [
              Positioned(right: -30, top: -30, child: _blob(130, .10)),
              Positioned(left: -40, bottom: -50, child: _blob(150, .08)),
              Padding(
                padding: const EdgeInsets.all(18),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Container(
                      width: 48,
                      height: 48,
                      decoration: BoxDecoration(color: Colors.white.withOpacity(.2), shape: BoxShape.circle),
                      child: Icon(st.icon, color: Colors.white, size: 28),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('Plan ${sub?.label ?? '…'}',
                            maxLines: 1, overflow: TextOverflow.ellipsis, style: tt.titleLarge?.copyWith(color: Colors.white, fontWeight: FontWeight.w700)),
                        Text(sub?.isPaid == true ? 'Plan actif' : 'Gratuit',
                            style: tt.labelMedium?.copyWith(color: Colors.white70, letterSpacing: 1.2)),
                      ]),
                    ),
                    if (plan != Plan.superpro)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20)),
                        child: Text(sub?.isPaid == true ? 'Améliorer' : 'Passer Pro',
                            style: TextStyle(color: st.a, fontWeight: FontWeight.w700, fontSize: 13)),
                      ),
                  ]),
                  const SizedBox(height: 16),
                  _usage('Projets publics', pub, sub?.quota.pub ?? 2),
                  const SizedBox(height: 10),
                  _usage('Projets privés', priv, sub?.quota.priv ?? 0),
                  if (sub != null && sub.isPaid && sub.exp != null) ...[
                    const SizedBox(height: 16),
                    CountdownBuilder(exp: sub.exp!, builder: (c, d) => CountdownTiles(d: d)),
                  ],
                ]),
              ),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _blob(double s, double o) =>
      Container(width: s, height: s, decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.white.withOpacity(o)));

  Widget _usage(String label, int used, int max) {
    final unlimited = max >= 999999;
    final v = unlimited || max == 0 ? (max == 0 ? 0.0 : 0.15) : (used / max).clamp(0.0, 1.0);
    return Column(children: [
      Row(children: [
        Expanded(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 13))),
        Text('$used / ${limitText(max)}', style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w700)),
      ]),
      const SizedBox(height: 5),
      ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: LinearProgressIndicator(value: v, minHeight: 7, backgroundColor: Colors.white.withOpacity(.22), valueColor: const AlwaysStoppedAnimation(Colors.white)),
      ),
    ]);
  }
}

/// Quatre tuiles : jours · heures · minutes · secondes.
class CountdownTiles extends StatelessWidget {
  const CountdownTiles({super.key, required this.d});
  final Duration d;

  @override
  Widget build(BuildContext context) {
    final parts = [
      ('${d.inDays}', 'jours'),
      (_two(d.inHours % 24), 'heures'),
      (_two(d.inMinutes % 60), 'min'),
      (_two(d.inSeconds % 60), 'sec'),
    ];
    return Row(children: [
      for (var i = 0; i < parts.length; i++) ...[
        if (i > 0) const SizedBox(width: 8),
        Expanded(
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 8),
            decoration: BoxDecoration(color: Colors.black.withOpacity(.22), borderRadius: BorderRadius.circular(14)),
            child: Column(children: [
              FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(parts[i].$1, style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w800, fontFeatures: [FontFeature.tabularFigures()]))),
              Text(parts[i].$2, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white70, fontSize: 11)),
            ]),
          ),
        ),
      ],
    ]);
  }
}

/// Petite pastille pour le menu latéral : plan + temps restant en direct.
class PlanMini extends ConsumerWidget {
  const PlanMini({super.key, this.onTap});
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sub = ref.watch(subscriptionProvider).valueOrNull;
    if (sub == null) return const SizedBox.shrink();
    final st = PlanStyle.of(sub.plan);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Ink(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(gradient: st.gradient, borderRadius: BorderRadius.circular(18)),
          child: Row(children: [
            Icon(st.icon, color: Colors.white),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Plan ${sub.label}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
                if (sub.isPaid && sub.exp != null)
                  CountdownBuilder(
                      exp: sub.exp!,
                      builder: (c, d) => Text('${d.inDays}j ${_two(d.inHours % 24)}:${_two(d.inMinutes % 60)}:${_two(d.inSeconds % 60)}',
                          style: const TextStyle(color: Colors.white70, fontSize: 12, fontFeatures: [FontFeature.tabularFigures()])))
                else
                  const Text('Passer Pro', style: TextStyle(color: Colors.white70, fontSize: 12)),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}
