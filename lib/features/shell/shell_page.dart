import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../core/constants/l10n.dart';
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

class ShellPage extends ConsumerWidget {
  const ShellPage({super.key, required this.location, required this.child});
  final String location;
  final Widget child;
  static const _tabs = ['/home', '/projects', '/settings'];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(stringsProvider);
    final i = _tabs.indexWhere(location.startsWith).clamp(0, 2);
    final titles = [t.get('home'), t.get('projects'), t.get('settings')];
    return Scaffold(
      appBar: AppBar(title: Text(titles[i])),
      drawer: const AppDrawer(),
      body: child,
      bottomNavigationBar: NavigationBar(
        selectedIndex: i,
        onDestinationSelected: (n) => context.go(_tabs[n]),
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
