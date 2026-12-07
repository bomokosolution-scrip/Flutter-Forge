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
  bool _visible = false, _onceDone = false;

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
        _onceDone = false;
        _nextAt = (p?['delay'] as num?)?.toInt() ?? 10;
      }
      setState(() => _p = p);
    } catch (_) {}
  }

  void _step() {
    if (!mounted) return;
    _tick++;
    _sinceStart++;
    if (_tick % 20 == 0) _fetch();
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
    final every = (p['every'] as num?)?.toInt() ?? 0;
    final show = (p['show'] as num?)?.toInt() ?? 6;
    if (_visible && _sinceStart >= _hideAt) {
      setState(() => _visible = false);
      if (every > 0) {
        _nextAt = _sinceStart + every;
      } else {
        _onceDone = true;
      }
    } else if (!_visible && !_onceDone && _sinceStart >= _nextAt) {
      _hideAt = _sinceStart + show;
      setState(() => _visible = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = _p;
    Color col(String k, Color d) {
      final h = (p?[k] as String?) ?? '';
      final v = int.tryParse(h.replaceFirst('#', ''), radix: 16);
      return v == null ? d : Color(0xFF000000 | v);
    }

    final pos = (p?['pos'] as String?) ?? 'bottom';
    final align = pos == 'top' ? Alignment.topCenter : pos == 'center' ? Alignment.center : Alignment.bottomCenter;
    final slide = pos == 'top' ? const Offset(0, -.4) : pos == 'center' ? const Offset(0, .0) : const Offset(0, .4);
    final c1 = col('c1', const Color(0xFF007FFF)), c2 = col('c2', const Color(0xFFF7D618));
    final cta = ((p?['cta'] as String?) ?? '').trim();
    return Stack(children: [
      widget.child,
      if (p != null)
        Positioned.fill(
          child: IgnorePointer(
            ignoring: !_visible,
            child: SafeArea(
              child: Align(
                alignment: align,
                child: Padding(
                  padding: EdgeInsets.fromLTRB(16, pos == 'bottom' ? 0 : 8, 16, pos == 'bottom' ? 12 : 8),
                  child: AnimatedSlide(
                    offset: _visible ? Offset.zero : slide,
                    duration: const Duration(milliseconds: 450),
                    curve: Curves.easeOutBack,
                    child: AnimatedOpacity(
                      opacity: _visible ? 1 : 0,
                      duration: const Duration(milliseconds: 350),
                      child: Material(
                        color: Colors.transparent,
                        child: InkWell(
                          borderRadius: BorderRadius.circular(22),
                          onTap: () {
                            setState(() => _visible = false);
                            context.push('/premium');
                          },
                          child: Ink(
                            padding: const EdgeInsets.fromLTRB(16, 14, 8, 14),
                            decoration: BoxDecoration(
                              gradient: LinearGradient(colors: [c1, c2], begin: Alignment.topLeft, end: Alignment.bottomRight),
                              borderRadius: BorderRadius.circular(22),
                              border: Border.all(color: Colors.white.withOpacity(.35)),
                              boxShadow: [BoxShadow(color: c1.withOpacity(.5), blurRadius: 24, offset: const Offset(0, 8))],
                            ),
                            child: Row(children: [
                              const Icon(Icons.workspace_premium, color: Colors.white, size: 28),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                                  m(p['text'] as String? ?? ''),
                                  if (cta.isNotEmpty)
                                    Padding(
                                      padding: const EdgeInsets.only(top: 6),
                                      child: Text('$cta  ›', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, decoration: TextDecoration.underline, decorationColor: Colors.white)),
                                    ),
                                ]),
                              ),
                              IconButton(
                                visualDensity: VisualDensity.compact,
                                icon: const Icon(Icons.close, color: Colors.white),
                                onPressed: () => setState(() => _visible = false),
                              ),
                            ]),
                          ),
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

  // Le texte de la promo vient du panel : affiché tel quel (pas de traduction automatique).
  Widget m(String s) => DefaultTextStyle.merge(
      style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w700, height: 1.25),
      child: _Plain(s));
}

class _Plain extends StatelessWidget {
  const _Plain(this.s);
  final String s;
  @override
  Widget build(BuildContext context) => RichText(
      text: TextSpan(text: s, style: DefaultTextStyle.of(context).style), maxLines: 4, overflow: TextOverflow.ellipsis);
}
