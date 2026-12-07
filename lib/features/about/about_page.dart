import 'package:flutter/material.dart' hide Text;
import 'package:flutterforge/shared/widgets/tr_text.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/constants/app_constants.dart';
import '../../core/constants/l10n.dart';
import '../../shared/widgets/app_logo.dart';
import '../../shared/widgets/contact_button.dart';

class AboutPage extends ConsumerWidget {
  const AboutPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = Theme.of(context).textTheme;
    final l = ref.watch(stringsProvider);
    return Scaffold(
      appBar: AppBar(title: Text(l.get('about'))),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(children: [
            const AppLogo(size: 110, hero: true),
            const SizedBox(height: 16),
            Text(AppTexts.name, style: t.headlineMedium),
            const SizedBox(height: 6),
            Text(AppTexts.slogan, style: t.bodyMedium, textAlign: TextAlign.center),
            const SizedBox(height: 24),
            // Monogramme Bomoko Solution
            Container(
              width: 64,
              height: 64,
              alignment: Alignment.center,
              decoration: const BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: LinearGradient(colors: [AppColors.primary, AppColors.accent])),
              child: Text('BS', style: t.titleLarge?.copyWith(color: Colors.white)),
            ),
            const SizedBox(height: 10),
            Text('Développé par ${AppTexts.developer}', style: t.titleMedium),
            Text('${l.get('version')} ${AppTexts.version}', style: t.bodySmall),
            const SizedBox(height: 24),
            const ContactButton(),
          ]),
        ),
      ),
    );
  }
}
