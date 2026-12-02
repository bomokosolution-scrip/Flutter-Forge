import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:permission_handler/permission_handler.dart';
import '../../core/constants/app_constants.dart';
import '../../core/constants/l10n.dart';
import '../../core/providers.dart';
import '../../core/services/github_service.dart';
import '../../shared/widgets/animated_card.dart';
import '../../shared/widgets/contact_button.dart';
import 'settings_controller.dart';

class SettingsPage extends ConsumerWidget {
  const SettingsPage({super.key});

  Future<void> _editToken(BuildContext context, WidgetRef ref) async {
    final c = TextEditingController();
    var busy = false;
    String? err;
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          title: const Text('Modifier le token'),
          content: TextField(
            controller: c,
            obscureText: true,
            autocorrect: false,
            decoration: InputDecoration(labelText: 'Nouveau token GitHub', errorText: err),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Annuler')),
            FilledButton(
              onPressed: busy
                  ? null
                  : () async {
                      set(() {
                        busy = true;
                        err = null;
                      });
                      try {
                        final token = c.text.trim();
                        await ref.read(githubProvider).verifyToken(token);
                        await ref.read(storageProvider).saveToken(token);
                        ref.invalidate(tokenProvider);
                        ref.invalidate(reposProvider);
                        if (ctx.mounted) Navigator.pop(ctx);
                      } on GithubException catch (e) {
                        set(() {
                          busy = false;
                          err = e.message;
                        });
                      }
                    },
              child: const Text('Enregistrer'),
            ),
          ],
        ),
      ),
    );
    c.dispose();
  }

  Future<void> _toggleNotif(WidgetRef ref, bool v) async {
    final ctrl = ref.read(settingsProvider.notifier);
    if (!v) return ctrl.setNotifications(false);
    final ok = await ref.read(notificationProvider).requestPermission();
    if (!ok) {
      await openAppSettings(); // permission refusée : l'utilisateur l'active dans les réglages
      return;
    }
    await ctrl.setNotifications(true);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(settingsProvider);
    final t = ref.watch(stringsProvider);
    final tt = Theme.of(context).textTheme;
    final token = ref.watch(tokenProvider).valueOrNull;
    // Token masqué : seuls les 4 premiers caractères (préfixe) sont affichés.
    final masked = (token == null || token.isEmpty)
        ? 'Non défini'
        : '${token.substring(0, token.length < 4 ? token.length : 4)}••••••••••••';
    return ListView(padding: const EdgeInsets.all(16), children: [
      AnimatedCard(
        child: Row(children: [
          const Icon(Icons.vpn_key_outlined, color: AppColors.accent),
          const SizedBox(width: 12),
          Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(t.get('token'), style: tt.titleSmall),
            Text(masked, style: tt.bodyMedium),
          ])),
          IconButton(icon: const Icon(Icons.edit_outlined), onPressed: () => _editToken(context, ref)),
        ]),
      ),
      AnimatedCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(t.get('theme'), style: tt.titleSmall),
          const SizedBox(height: 8),
          SegmentedButton<ThemeMode>(
            segments: const [
              ButtonSegment(value: ThemeMode.light, icon: Icon(Icons.light_mode), label: Text('Clair')),
              ButtonSegment(value: ThemeMode.dark, icon: Icon(Icons.dark_mode), label: Text('Sombre')),
              ButtonSegment(value: ThemeMode.system, icon: Icon(Icons.phone_android), label: Text('Auto')),
            ],
            selected: {s.themeMode},
            onSelectionChanged: (v) => ref.read(settingsProvider.notifier).setTheme(v.first),
          ),
          const SizedBox(height: 16),
          Text(t.get('language'), style: tt.titleSmall),
          const SizedBox(height: 8),
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'fr', label: Text('Français')),
              ButtonSegment(value: 'en', label: Text('English')),
            ],
            selected: {s.lang},
            onSelectionChanged: (v) => ref.read(settingsProvider.notifier).setLang(v.first),
          ),
        ]),
      ),
      AnimatedCard(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: SwitchListTile(
          title: Text(t.get('notifications')),
          subtitle: const Text('Build Status · GitHub Sync · Info'),
          value: s.notifications,
          onChanged: (v) => _toggleNotif(ref, v),
        ),
      ),
      AnimatedCard(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        onTap: () => context.push('/about'),
        child: ListTile(
          leading: const Icon(Icons.info_outline),
          title: Text(t.get('about')),
          subtitle: Text('${t.get('version')} ${AppTexts.version} · ${AppTexts.developer}'),
          trailing: const Icon(Icons.chevron_right),
        ),
      ),
      const SizedBox(height: 8),
      const Center(child: ContactButton()),
    ]);
  }
}
