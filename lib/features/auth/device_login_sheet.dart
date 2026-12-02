import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/constants/app_constants.dart';
import '../../core/providers.dart';
import '../../core/services/device_flow_service.dart';
import '../../core/services/github_service.dart';
import '../../core/utils/launcher.dart';
import '../../shared/widgets/forge_button.dart';
import '../../shared/widgets/lottie_view.dart';

/// Affiche la connexion GitHub sans copier-coller de token. Renvoie le login, ou null si annulé.
Future<String?> showDeviceLogin(BuildContext context) => showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => const _DeviceSheet(),
    );

class _DeviceSheet extends ConsumerStatefulWidget {
  const _DeviceSheet();
  @override
  ConsumerState<_DeviceSheet> createState() => _DeviceSheetState();
}

class _DeviceSheetState extends ConsumerState<_DeviceSheet> {
  DeviceCode? _code;
  String? _error;
  bool _cancelled = false;

  @override
  void initState() {
    super.initState();
    _run();
  }

  @override
  void dispose() {
    _cancelled = true;
    super.dispose();
  }

  Future<void> _run() async {
    setState(() {
      _code = null;
      _error = null;
    });
    try {
      final svc = DeviceFlowService(AppTexts.githubClientId);
      final c = await svc.start();
      if (!mounted) return;
      setState(() => _code = c);
      await Clipboard.setData(ClipboardData(text: c.userCode));
      final token = await svc.waitForToken(c, cancelled: () => _cancelled);
      final login = await ref.read(githubProvider).verifyToken(token);
      await ref.read(storageProvider).saveToken(token);
      ref.invalidate(tokenProvider);
      ref.invalidate(reposProvider);
      if (mounted) Navigator.pop(context, login);
    } on GithubException catch (e) {
      if (mounted && !_cancelled) setState(() => _error = e.message);
    } catch (_) {
      if (mounted && !_cancelled) setState(() => _error = 'Connexion impossible.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = _code;
    return Padding(
      padding: EdgeInsets.fromLTRB(24, 0, 24, 24 + MediaQuery.viewInsetsOf(context).bottom),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Text('Connexion à GitHub', style: t.titleLarge),
        const SizedBox(height: 16),
        if (_error != null) ...[
          const LottieView(AppAssets.error, size: 90, repeat: false),
          Text(_error!, textAlign: TextAlign.center),
          const SizedBox(height: 12),
          ForgeButton(label: 'Réessayer', onPressed: _run),
        ] else if (c == null)
          const Padding(padding: EdgeInsets.all(24), child: CircularProgressIndicator())
        else ...[
          const Text('1. Ouvrez GitHub', textAlign: TextAlign.center),
          const SizedBox(height: 8),
          ForgeButton(label: 'Ouvrir GitHub', icon: Icons.open_in_new, onPressed: () => openUrl(context, '${c.uri}?user_code=${Uri.encodeComponent(c.userCode)}')),
          const SizedBox(height: 16),
          const Text('2. Entrez ce code sur GitHub'),
          const Text('(si le collage ne remplit qu\'une case, tapez-le : 8 caractères)',
              style: TextStyle(fontSize: 12), textAlign: TextAlign.center),
          const SizedBox(height: 8),
          SelectableText(c.userCode,
              style: t.headlineMedium?.copyWith(letterSpacing: 4, color: AppColors.accent)),
          TextButton.icon(
              onPressed: () => Clipboard.setData(ClipboardData(text: c.userCode)),
              icon: const Icon(Icons.copy, size: 18),
              label: const Text('Copier')),
          const SizedBox(height: 8),
          const Text("3. Autorisez FlutterForge, puis revenez ici.", textAlign: TextAlign.center),
          const SizedBox(height: 16),
          const Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
            SizedBox(width: 10),
            Text("En attente d'autorisation…"),
          ]),
        ],
        const SizedBox(height: 8),
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Annuler')),
      ]),
    );
  }
}
