import 'dart:async';
import 'package:flutter/material.dart' hide Text;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutterforge/shared/widgets/tr_text.dart';
import 'package:go_router/go_router.dart';
import '../../core/providers.dart';
import '../../core/services/billing_service.dart';

/// Toast publicitaire en dégradé, piloté depuis le panel admin (texte, position, délai, durée, cible).
class PromoHost extends ConsumerStatefulWidget {
  const PromoHost({super.key, required this.child});
  final Widget child;
  @override
  ConsumerState<PromoHost> createState() => _PromoHostState();
}

class _PromoHostState extends ConsumerState<PromoHost> {
  Map<String, dynamic>? _p;
  Timer? _t;
  int _tick = 0, _sinceStart = 0, _nextAt = 0, _hideAt = -1, _lastId = 0;
  bool _visible = false, _onceDone = false, _loaded = false;

  @override
  void initState() {
    super.initState();
    if (!BillingService.enabled) return;
    _fetch();
    _t = Timer.periodic(const Duration(seconds: 1), (_) => _step());
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  Future<void> _fetch() async {
    try {
      final p = await ref.read(billingProvider).promo();
      if (!mounted) return;
      final id = (p?['id'] as num?)?.toInt() ?? 0;
      if (id != _lastId) { // nouvelle campagne : on repart de zéro
        _lastId = id;
        _sinceStart = 0;
        _visible = false;
        // Au démarrage de l'app : on respecte le délai. Publiée app ouverte : affichage immédiat.
        _nextAt = _loaded ? 0 : ((p?['delay'] as num?)?.toInt() ?? 10);
        final seen = await ref.read(storageProvider).read('promo_seen');
        _onceDone = seen == '$id' && ((p?['every'] as num?)?.toInt() ?? 0) == 0;
      }
      _loaded = true;
      setState(() => _p = p);
    } catch (_) {}
  }

  void _step() {
    if (!mounted) return;
    _tick++;
    _sinceStart++;
    if (_tick % 30 == 0) _fetch();
    final p = _p;
    if (p == null || p['on'] != true) {
      if (_visible) setState(() => _visible = false);
      return;
    }
    final plan = ref.read(subscriptionProvider).valueOrNull?.plan ?? Plan.free;
    final eligible = p['target'] == 'all' || plan == Plan.free;
    if (!eligible) {
      if (_visible) setState(() => _visible = false);
      return;
    }
    // Durée totale de la campagne écoulée : plus aucun affichage.
    final total = (p['total'] as num?)?.toInt() ?? 0;
    if (total > 0 && DateTime.now().millisecondsSinceEpoch > _lastId + total * 60000) {
      if (_visible) setState(() => _visible = false);
      return;
    }
    final every = (p['every'] as num?)?.toInt() ?? 0;
    final show = (p['show'] as num?)?.toInt() ?? 6;
    if (_visible && _sinceStart >= _hideAt) {
      setState(() => _visible = false);
      if (every > 0) {
        _nextAt = _sinceStart + every;
      } else {
        _onceDone = true;
        ref.read(storageProvider).write('promo_seen', '$_lastId');
      }
    } else if (!_visible && !_onceDone && _sinceStart >= _nextAt) {
      _hideAt = _sinceStart + show;
      setState(() => _visible = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<int>(syncProvider, (_, __) => _fetch());
    final p = _p;
    Color col(String k, Color d) {
      final h = (p?[k] as String?) ?? '';
      final v = int.tryParse(h.replaceFirst('#', ''), radix: 16);
      return v == null ? d : Color(0xFF000000 | v);
    }

    final pos = (p?['pos'] as String?) ?? 'bottom';
    final align = pos == 'top' ? Alignment.topCenter : pos == 'center' ? Alignment.center : Alignment.bottomCenter;
    final slide = pos == 'top' ? const Offset(0, -.5) : pos == 'center' ? Offset.zero : const Offset(0, .5);
    final c1 = col('c1', const Color(0xFFFF0000)), c2 = col('c2', const Color(0xFF3800FF)), tc = col('tc', Colors.white);
    final dir = (p?['dir'] as String?) ?? 'tb';
    final begin = dir == 'bt' ? Alignment.bottomCenter : dir == 'lr' ? Alignment.centerLeft : dir == 'rl' ? Alignment.centerRight : Alignment.topCenter;
    final end = dir == 'bt' ? Alignment.topCenter : dir == 'lr' ? Alignment.centerRight : dir == 'rl' ? Alignment.centerLeft : Alignment.bottomCenter;
    return Stack(children: [
      widget.child,
      if (p != null)
        Positioned.fill(
          child: IgnorePointer(
            ignoring: !_visible,
            child: Align(
              alignment: align,
              child: Padding(
                padding: EdgeInsets.fromLTRB(24, pos == 'top' ? 12 : 0, 24, pos == 'bottom' ? 16 : 12),
                child: AnimatedSlide(
                  offset: _visible ? Offset.zero : slide,
                  duration: const Duration(milliseconds: 350),
                  curve: Curves.easeOutCubic,
                  child: AnimatedOpacity(
                    opacity: _visible ? 1 : 0,
                    duration: const Duration(milliseconds: 300),
                    child: GestureDetector(
                      onTap: () {
                        setState(() => _visible = false);
                        context.push('/premium');
                      },
                      // Toast en pilule : texte centré, dégradé, sans boîte de dialogue.
                      child: Container(
                        constraints: const BoxConstraints(maxWidth: 360),
                        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                        decoration: BoxDecoration(
                          gradient: LinearGradient(colors: [c1, c2], begin: begin, end: end),
                          borderRadius: BorderRadius.circular(30),
                          boxShadow: [BoxShadow(color: Colors.black.withOpacity(.35), blurRadius: 14, offset: const Offset(0, 4))],
                        ),
                        child: RichText(
                          textAlign: TextAlign.center,
                          maxLines: 4,
                          overflow: TextOverflow.ellipsis,
                          text: TextSpan(text: (p['text'] as String?) ?? '', style: TextStyle(color: tc, fontSize: 17, fontWeight: FontWeight.w700, height: 1.25, decoration: TextDecoration.none)),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
    ]);
  }
}
