import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../core/constants/app_constants.dart';
import '../../core/constants/notif_channels.dart';
import '../../core/providers.dart';
import '../../core/services/github_service.dart';
import '../../core/utils/format.dart';
import '../../core/utils/launcher.dart';
import '../settings/settings_controller.dart';
import '../../shared/widgets/animated_card.dart';
import '../../shared/widgets/empty_state.dart';
import '../../shared/widgets/forge_button.dart';
import '../../shared/widgets/skeleton.dart';
import '../../shared/widgets/status_badge.dart';

class HomePage extends ConsumerStatefulWidget {
  const HomePage({super.key});
  @override
  ConsumerState<HomePage> createState() => _HomePageState();
}

class _HomePageState extends ConsumerState<HomePage> {
  final _name = TextEditingController();
  bool _creating = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _snack(String m) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  Future<void> _create() async {
    final name = _name.text.trim();
    if (!RegExp(r'^[A-Za-z0-9._-]{1,100}$').hasMatch(name)) {
      _snack('Nom invalide (lettres, chiffres, . _ - uniquement).');
      return;
    }
    setState(() => _creating = true);
    try {
      final repo = await ref.read(githubProvider).createRepo(name);
      await ref.read(activeRepoProvider.notifier).set(repo.fullName);
      ref.invalidate(reposProvider);
      _name.clear();
      await ref.read(notificationProvider).show(NotifChannel.sync, 2001, 'Dépôt créé', repo.fullName);
      if (mounted) _snack('Dépôt ${repo.fullName} créé ✅');
    } on GithubException catch (e) {
      if (mounted) _snack(e.message);
    } finally {
      if (mounted) setState(() => _creating = false);
    }
  }

  Future<void> _pickZip() async {
    final r = await FilePicker.platform.pickFiles(type: FileType.custom, allowedExtensions: ['zip']);
    final path = r?.files.single.path;
    if (path != null && mounted) context.push('/import', extra: path);
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return ListView(padding: const EdgeInsets.all(16), children: [
      Text(AppTexts.slogan, style: t.bodyLarge),
      const SizedBox(height: 16),
      AnimatedCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const Icon(Icons.create_new_folder_outlined, color: AppColors.accent),
            const SizedBox(width: 8),
            Text('Créer un dépôt', style: t.titleMedium),
          ]),
          const SizedBox(height: 12),
          TextField(
              controller: _name,
              autocorrect: false,
              decoration: const InputDecoration(labelText: 'Nom du dépôt', hintText: 'mon-app-flutter')),
          const SizedBox(height: 12),
          SizedBox(
              width: double.infinity,
              child: ForgeButton(label: 'Créer', icon: Icons.add, loading: _creating, onPressed: _create)),
        ]),
      ),
      AnimatedCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const Icon(Icons.folder_zip_outlined, color: AppColors.accent),
            const SizedBox(width: 8),
            Text('Importer un projet', style: t.titleMedium),
          ]),
          const SizedBox(height: 6),
          Text('Choisissez le ZIP de votre projet Flutter.', style: t.bodyMedium),
          const SizedBox(height: 12),
          SizedBox(
              width: double.infinity,
              child: ForgeButton(label: 'Sélectionner un ZIP', icon: Icons.upload_file, onPressed: _pickZip)),
        ]),
      ),
      const SizedBox(height: 8),
      Text('Historique récent des builds', style: t.titleMedium),
      const SizedBox(height: 12),
      const _History(),
    ]);
  }
}

class _History extends ConsumerWidget {
  const _History();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final active = ref.watch(activeRepoProvider);
    if (active == null) {
      return const EmptyState(
          lottie: AppAssets.loading,
          title: 'Aucun build pour le moment',
          message: 'Créez un dépôt ou importez un projet pour commencer.');
    }
    final lang = ref.watch(settingsProvider.select((s) => s.lang));
    return ref.watch(runsProvider(active)).when(
          loading: () => const SkeletonList(),
          error: (e, _) => EmptyState(
              lottie: AppAssets.error,
              title: 'Chargement impossible',
              message: e.toString(),
              action: ForgeButton(
                  label: 'Réessayer', tonal: true, onPressed: () => ref.invalidate(runsProvider(active)))),
          data: (runs) => runs.isEmpty
              ? EmptyState(lottie: AppAssets.loading, title: 'Aucun build sur $active')
              : Column(
                  children: [
                    for (final r in runs)
                      AnimatedCard(
                        onTap: () => openUrl(context, r.htmlUrl),
                        child: Row(children: [
                          Expanded(
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text('#${r.number} · $active',
                                maxLines: 1, overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.titleSmall),
                            Text(formatDate(r.createdAt, lang), style: Theme.of(context).textTheme.bodySmall),
                          ])),
                          StatusBadge(status: r.status, conclusion: r.conclusion),
                        ]),
                      ),
                  ],
                ),
        );
  }
}
