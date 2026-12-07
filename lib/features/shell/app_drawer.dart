import 'package:flutter/material.dart' hide Text;
import 'package:flutterforge/shared/widgets/tr_text.dart';
import 'package:flutterforge/shared/widgets/plan_card.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:go_router/go_router.dart';
import '../../core/constants/app_constants.dart';
import '../../core/constants/l10n.dart';
import '../../core/utils/launcher.dart';
import '../../shared/widgets/app_logo.dart';

class AppDrawer extends ConsumerWidget {
  const AppDrawer({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(stringsProvider);
    final tt = Theme.of(context).textTheme;
    void go(String path) {
      Navigator.of(context).pop();
      context.go(path);
    }

    return Drawer(
      child: SafeArea(
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.all(24),
            child: Row(children: [
              const AppLogo(size: 56),
              const SizedBox(width: 14),
              Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(AppTexts.name, style: tt.titleLarge),
                Text('par ${AppTexts.developer}', style: tt.bodySmall),
              ])),
            ]),
          ),
          if (AppTexts.billingUrl.isNotEmpty)
            PlanMini(onTap: () {
              Navigator.of(context).pop();
              context.push('/premium');
            }),
          const SizedBox(height: 8),
          const Divider(height: 1),
          ListTile(leading: const Icon(Icons.home_outlined), title: Text(t.get('home')), onTap: () => go('/home')),
          ListTile(leading: const Icon(Icons.folder_outlined), title: Text(t.get('projects')), onTap: () => go('/projects')),
          ListTile(leading: const Icon(Icons.settings_outlined), title: Text(t.get('settings')), onTap: () => go('/settings')),
          if (AppTexts.billingUrl.isNotEmpty)
            ListTile(
                leading: const Icon(Icons.auto_awesome, color: AppColors.accent),
                title: const Text('Créer avec l\'IA'),
                onTap: () {
                  Navigator.of(context).pop();
                  context.push('/ai');
                }),
          if (AppTexts.billingUrl.isNotEmpty)
            ListTile(
                leading: const Icon(Icons.workspace_premium, color: Color(0xFFFFB300)),
                title: const Text('Premium'),
                onTap: () {
                  Navigator.of(context).pop();
                  context.push('/premium');
                }),
          ListTile(
              leading: const Icon(Icons.info_outline),
              title: Text(t.get('about')),
              onTap: () {
                Navigator.of(context).pop();
                context.push('/about');
              }),
          ListTile(
              leading: const Icon(Icons.vpn_key_outlined),
              title: const Text('Créer un token GitHub'),
              onTap: () => openUrl(context, AppTexts.tokenUrl)),
          ListTile(
              leading: SvgPicture.asset(AppAssets.whatsapp, width: 26, height: 26),
              title: Text(t.get('contact')),
              onTap: () => openWhatsApp(context)),
          const Spacer(),
          Padding(
              padding: const EdgeInsets.all(16),
              child: Text('${t.get('version')} ${AppTexts.version} · ${AppTexts.developer}', style: tt.bodySmall)),
        ]),
      ),
    );
  }
}
