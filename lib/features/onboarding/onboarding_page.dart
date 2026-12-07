import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart' hide Text;
import 'package:flutterforge/shared/widgets/tr_text.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../core/constants/app_constants.dart';
import '../../core/providers.dart';
import '../../core/services/github_service.dart';
import '../../core/utils/launcher.dart';
import '../../shared/widgets/app_logo.dart';
import '../../shared/widgets/forge_button.dart';
import '../../shared/widgets/lottie_view.dart';
import '../auth/device_login_sheet.dart';
import '../settings/settings_controller.dart';

class OnboardingPage extends ConsumerStatefulWidget {
  const OnboardingPage({super.key});
  @override
  ConsumerState<OnboardingPage> createState() => _OnboardingPageState();
}

class _OnboardingPageState extends ConsumerState<OnboardingPage> {
  final _pages = PageController();
  final _token = TextEditingController();
  int _index = 0;
  bool _busy = false, _hide = true;
  String? _error, _login;

  @override
  void dispose() {
    _pages.dispose();
    _token.dispose();
    super.dispose();
  }

  void _next() => _pages.nextPage(duration: const Duration(milliseconds: 350), curve: Curves.easeOutCubic);

  Future<void> _validateToken() async {
    final t = _token.text.trim();
    if (t.isEmpty) {
      setState(() => _error = 'Saisissez votre token.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final login = await ref.read(githubProvider).verifyToken(t);
      await ref.read(authProvider).signedIn(t, login);
      // Permission notifications demandée ici, au bon moment (Android 13+ / iOS).
      await ref.read(notificationProvider).requestPermission();
      if (!mounted) return;
      setState(() => _login = login);
      _next();
    } on GithubException catch (e) {
      setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _deviceLogin() async {
    final login = await showDeviceLogin(context);
    if (login == null || !mounted) return;
    await ref.read(notificationProvider).requestPermission();
    if (!mounted) return;
    setState(() => _login = login);
    _next();
  }

  Future<void> _finish() async {
    await ref.read(settingsProvider.notifier).setOnboarded();
    if (mounted) context.go('/home');
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final settings = ref.watch(settingsProvider);
    final pages = <Widget>[
      _slide(
        top: const Stack(alignment: Alignment.center, children: [
          LottieView(AppAssets.splash, size: 240),
          AppLogo(size: 90, hero: true),
        ]),
        children: [
          Text(AppTexts.name, style: t.headlineMedium),
          const SizedBox(height: 8),
          Text(AppTexts.slogan, style: t.bodyLarge, textAlign: TextAlign.center),
          const SizedBox(height: 8),
          Text('Créez un dépôt, importez un ZIP, compilez et récupérez votre APK.',
              style: t.bodyMedium, textAlign: TextAlign.center),
        ],
      ),
      _slide(
        top: const LottieView(AppAssets.loading, size: 150),
        children: [
          Text('Connectez GitHub', style: t.headlineSmall),
          const SizedBox(height: 8),
          Text('Token (scopes : repo + workflow). Stocké chiffré sur votre appareil.',
              style: t.bodyMedium, textAlign: TextAlign.center),
          const SizedBox(height: 16),
          if (AppTexts.githubClientId.isNotEmpty && !kIsWeb) ...[
            SizedBox(
                width: double.infinity,
                child: ForgeButton(label: 'Se connecter avec GitHub', icon: Icons.login, onPressed: _deviceLogin)),
            const Padding(padding: EdgeInsets.symmetric(vertical: 10), child: Text('ou collez un token')),
          ],
          TextField(
            controller: _token,
            obscureText: _hide,
            autocorrect: false,
            enableSuggestions: false,
            decoration: InputDecoration(
              labelText: 'Personal Access Token',
              errorText: _error,
              suffixIcon: IconButton(
                  icon: Icon(_hide ? Icons.visibility : Icons.visibility_off),
                  onPressed: () => setState(() => _hide = !_hide)),
            ),
          ),
          TextButton.icon(
              onPressed: () => openUrl(context, AppTexts.tokenUrl),
              icon: const Icon(Icons.open_in_new, size: 18),
              label: const Text('Créer un token sur GitHub')),
        ],
      ),
      _slide(
        top: const LottieView(AppAssets.success, size: 150, repeat: false),
        children: [
          Text(_login == null ? 'Choisissez votre thème' : 'Bienvenue @$_login', style: t.headlineSmall),
          const SizedBox(height: 16),
          SegmentedButton<ThemeMode>(
            showSelectedIcon: false,
            style: const ButtonStyle(
                visualDensity: VisualDensity.compact,
                padding: WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 6))),
            segments: const [
              ButtonSegment(value: ThemeMode.light, label: FittedBox(fit: BoxFit.scaleDown, child: Text('Clair'))),
              ButtonSegment(value: ThemeMode.dark, label: FittedBox(fit: BoxFit.scaleDown, child: Text('Sombre'))),
              ButtonSegment(value: ThemeMode.system, label: FittedBox(fit: BoxFit.scaleDown, child: Text('Auto'))),
            ],
            selected: {settings.themeMode},
            onSelectionChanged: (s) => ref.read(settingsProvider.notifier).setTheme(s.first),
          ),
        ],
      ),
    ];

    return Scaffold(
      body: SafeArea(
        child: Column(children: [
          Expanded(
            child: PageView(
              controller: _pages,
              physics: const NeverScrollableScrollPhysics(),
              onPageChanged: (i) => setState(() => _index = i),
              children: pages,
            ),
          ),
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            for (var i = 0; i < 3; i++)
              AnimatedContainer(
                duration: const Duration(milliseconds: 250),
                margin: const EdgeInsets.all(4),
                width: i == _index ? 24 : 8,
                height: 8,
                decoration: BoxDecoration(
                    color: i == _index ? AppColors.accent : Colors.grey.shade400,
                    borderRadius: BorderRadius.circular(8)),
              ),
          ]),
          Padding(
            padding: const EdgeInsets.all(24),
            child: SizedBox(
              width: double.infinity,
              child: ForgeButton(
                label: switch (_index) { 0 => 'Commencer', 1 => 'Valider le token', _ => 'Terminer' },
                loading: _busy,
                onPressed: switch (_index) { 0 => _next, 1 => _validateToken, _ => _finish },
              ),
            ),
          ),
        ]),
      ),
    );
  }

  Widget _slide({required Widget top, required List<Widget> children}) => SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 28),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: MediaQuery.sizeOf(context).height * 0.6),
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            const SizedBox(height: 16),
            top,
            const SizedBox(height: 16),
            ...children,
          ]),
        ),
      );
}
