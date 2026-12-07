import 'dart:async';
import 'package:flutter/material.dart' hide Text;
import 'package:flutterforge/shared/widgets/tr_text.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../core/constants/l10n.dart';
import '../../core/providers.dart';
import '../../core/services/billing_service.dart';
import '../promo/promo_host.dart';
import '../update/update_dialog.dart';
import 'app_drawer.dart';

/// Icône sélectionnée avec petit effet « rebond » à chaque changement d'onglet.
class _BounceIcon extends StatelessWidget {
  const _BounceIcon(this.icon);
  final IconData icon;
  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween(begin: 0.6, end: 1),
        duration: const Duration(milliseconds: 400),
        curve: Curves.elasticOut,
        builder: (_, v, child) => Transform.scale(scale: v, child: child),
        child: Icon(icon),
      );
}

class ShellPage extends ConsumerStatefulWidget {
  const ShellPage({super.key, required this.location, required this.child});
  final String location;
  final Widget child;
  static const _tabs = ['/home', '/projects', '/settings'];
  @override
  ConsumerState<ShellPage> createState() => _ShellPageState();
}

class _ShellPageState extends ConsumerState<ShellPage> with WidgetsBindingObserver {
  bool _shown = false;
  Timer? _live;
  int _tick = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(inboxProvider.notifier).start();
      ref.read(pushProvider).init();
      _checkUpdate();
      _startLive();
    });
  }

  /// Effet immédiat : l'abonnement, les messages et les mises à jour sont revérifiés en direct.
  void _startLive() {
    if (!BillingService.enabled) return;
    _live?.cancel();
    _live = Timer.periodic(const Duration(seconds: 5), (_) {
      _tick++;
      ref.invalidate(subscriptionProvider); // l'ancienne valeur reste affichée pendant le rechargement : pas de clignotement
      if (_tick % 3 == 0) ref.read(inboxProvider.notifier).poll();
      if (_tick % 2 == 0) _checkUpdate();
    });
  }

  @override
  void dispose() {
    _live?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) {
      ref.invalidate(subscriptionProvider);
      ref.read(inboxProvider.notifier).poll();
      _checkUpdate();
      _startLive();
    } else if (s == AppLifecycleState.paused) {
      _live?.cancel();
    }
  }

  Future<void> _checkUpdate() async {
    if (!BillingService.enabled || _shown) return;
    try {
      final j = await ref.read(billingProvider).appUpdate();
      if (j == null || !mounted) return;
      final u = AppUpdate.fromJson(j);
      if (!u.isNewer) return;
      _shown = true;
      await showUpdateDialog(context, u);
      _shown = false;
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final t = ref.watch(stringsProvider);
    final i = ShellPage._tabs.indexWhere(widget.location.startsWith).clamp(0, 2);
    final titles = [t.get('home'), t.get('projects'), t.get('settings')];
    final unread = ref.watch(inboxProvider).where((e) => !e.read).length;
    return Scaffold(
      appBar: AppBar(title: Text(titles[i]), actions: [
        if (BillingService.enabled)
          IconButton(
              tooltip: 'Messages',
              icon: Badge(isLabelVisible: unread > 0, label: Text('$unread'), child: const Icon(Icons.notifications_none)),
              onPressed: () => context.push('/inbox')),
      ]),
      drawer: const AppDrawer(),
      body: PromoHost(child: widget.child),
      bottomNavigationBar: NavigationBar(
        selectedIndex: i,
        onDestinationSelected: (n) => context.go(ShellPage._tabs[n]),
        destinations: [
          NavigationDestination(
              icon: const Icon(Icons.home_outlined),
              selectedIcon: const _BounceIcon(Icons.home),
              label: titles[0]),
          NavigationDestination(
              icon: const Icon(Icons.folder_outlined),
              selectedIcon: const _BounceIcon(Icons.folder),
              label: titles[1]),
          NavigationDestination(
              icon: const Icon(Icons.settings_outlined),
              selectedIcon: const _BounceIcon(Icons.settings),
              label: titles[2]),
        ],
      ),
    );
  }
}
