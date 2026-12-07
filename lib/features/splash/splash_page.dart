import 'package:flutter/material.dart' hide Text;
import 'package:flutterforge/shared/widgets/tr_text.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../core/constants/app_constants.dart';
import '../../shared/widgets/app_logo.dart';
import '../../shared/widgets/lottie_view.dart';
import '../settings/settings_controller.dart';

class SplashPage extends ConsumerStatefulWidget {
  const SplashPage({super.key});
  @override
  ConsumerState<SplashPage> createState() => _SplashPageState();
}

class _SplashPageState extends ConsumerState<SplashPage> {
  @override
  void initState() {
    super.initState();
    _go();
  }

  Future<void> _go() async {
    await Future<void>.delayed(const Duration(milliseconds: 1500));
    while (!ref.read(settingsProvider).loaded) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    if (!mounted) return;
    context.go(ref.read(settingsProvider).onboarded ? '/home' : '/onboarding');
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Scaffold(
      body: Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Stack(alignment: Alignment.center, children: [
            const LottieView(AppAssets.splash, size: 220),
            const AppLogo(size: 84, hero: true),
          ]),
          const SizedBox(height: 16),
          Text(AppTexts.name, style: t.headlineMedium),
          const SizedBox(height: 6),
          Text('par ${AppTexts.developer}', style: t.bodyMedium),
        ]),
      ),
    );
  }
}
