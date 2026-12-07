import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart' hide Text;
import 'package:flutterforge/shared/widgets/tr_text.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../ai/assistant_page.dart';
import '../../core/constants/app_constants.dart';
import '../../core/providers.dart';
import '../../core/utils/format.dart';
import '../../core/utils/launcher.dart';
import '../../shared/models/repo.dart';
import '../../shared/widgets/animated_card.dart';
import '../../shared/widgets/billable_text.dart';
import '../../core/services/github_service.dart';
import '../../shared/widgets/build_options_card.dart';
import '../../shared/widgets/build_panel.dart';
import '../../shared/widgets/empty_state.dart';
import '../../shared/widgets/forge_button.dart';
import '../../shared/widgets/skeleton.dart';
import '../../shared/widgets/status_badge.dart';
import '../settings/settings_controller.dart';
import 'build_tracker.dart';

class ProjectDetailPage extends ConsumerWidget {
  const ProjectDetailPage({super.key, required this.repo});
  final Repo repo;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = Theme.of(context).textTheme;
    final tracker = ref.watch(buildTrackerProvider);
    final lang = ref.watch(settingsProvider.select((s) => s.lang));
    final runs = ref.watch(runsProvider(repo.fullName));
    return Scaffold(
      appBar: AppBar(title: Text(repo.name)),
      body: RefreshIndicator(
        onRefresh: () => ref.refresh(runsProvider(repo.fullName).future),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(16),
          children: [
            AnimatedCard(
              child: Row(children: [
                Hero(tag: 'repo_${repo.id}', child: const Icon(Icons.folder, color: AppColors.accent, size: 40)),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(repo.fullName, style: t.titleMedium),
                    Text(repo.description ?? 'Branche : ${repo.defaultBranch}', style: t.bodySmall),
                  ]),
                ),
              ]),
            ),
            if (!tracker.busy) const BuildOptionsCard(),
            Row(children: [
              Expanded(
                child: ForgeButton(
                  label: 'Rebuild',
                  icon: Icons.replay,
                  loading: tracker.busy,
                  onPressed: () {
                    ref.read(activeRepoProvider.notifier).set(repo.fullName);
                    ref.read(buildTrackerProvider.notifier).start(repo);
                  },
                ),
              ),
              const SizedBox(width: 8),
              ForgeButton(label: 'GitHub', icon: Icons.open_in_new, tonal: true, onPressed: () => openUrl(context, repo.htmlUrl)),
            ]),
            TextButton.icon(
              icon: const Icon(Icons.image_outlined, size: 18),
              label: const Text('Remplacer l\'icône de l\'app'),
              onPressed: () async {
                final m = ScaffoldMessenger.of(context);
                final pick = await FilePicker.platform.pickFiles(type: FileType.image, withData: true);
                final bytes = pick?.files.single.bytes;
                if (bytes == null) return;
                m.showSnackBar(const SnackBar(content: Text('Génération et envoi de l\'icône…')));
                try {
                  final files = await ref.read(iconProvider).build(bytes);
                  final gh = ref.read(githubProvider);
                  await gh.uploadFiles(repo: repo, files: files, message: 'Icône via FlutterForge', onProgress: (_, __) {});
                  await gh.updateWorkflow(repo); // le workflow applique l'icône au build
                  m.showSnackBar(const SnackBar(content: Text('Icône envoyée ✅ Lancez un Rebuild.')));
                } on GithubException catch (e) {
                  m.showSnackBar(SnackBar(content: Text(e.message)));
                } catch (_) {
                  m.showSnackBar(const SnackBar(content: Text('Image illisible. Choisissez un PNG ou JPG.')));
                }
              },
            ),
            TextButton.icon(
              icon: const Icon(Icons.update, size: 18),
              label: const Text('Mettre à jour le workflow de build'),
              onPressed: () async {
                final ok = await showDialog<bool>(
                  context: context,
                  builder: (ctx) => AlertDialog(
                    title: const Text('Mettre à jour le workflow ?'),
                    content: const Text('Le fichier .github/workflows/build.yml sera remplacé par le modèle FlutterForge (Debug/Release + signature).'),
                    actions: [
                      TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annuler')),
                      FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Mettre à jour')),
                    ],
                  ),
                );
                if (ok != true || !context.mounted) return;
                final m = ScaffoldMessenger.of(context);
                try {
                  await ref.read(githubProvider).updateWorkflow(repo);
                  m.showSnackBar(const SnackBar(content: Text('Workflow mis à jour ✅')));
                } on GithubException catch (e) {
                  m.showSnackBar(SnackBar(content: Text(e.message)));
                }
              },
            ),
            const SizedBox(height: 8),
            Builder(builder: (_) {
              final latest = runs.valueOrNull?.firstOrNull;
              final failed = latest != null && latest.isDone && latest.conclusion == 'failure';
              return AnimatedCard(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  if (failed) ...[
                    Text('Le dernier build a échoué', style: t.titleSmall?.copyWith(color: AppColors.danger)),
                    const SizedBox(height: 8),
                    SizedBox(
                        width: double.infinity,
                        child: ForgeButton(
                            label: 'Corriger avec l\'IA',
                            icon: Icons.auto_fix_high,
                            onPressed: () => context.push('/assistant', extra: AssistantArgs(repo, fixRunId: latest!.id)))),
                    const SizedBox(height: 8),
                  ],
                  SizedBox(
                      width: double.infinity,
                      child: ForgeButton(
                          label: 'Assistant IA',
                          icon: Icons.chat_bubble_outline,
                          tonal: true,
                          onPressed: () => context.push('/assistant', extra: AssistantArgs(repo)))),
                ]),
              );
            }),
            const SizedBox(height: 8),
            const BuildPanel(),
            Text('Derniers builds', style: t.titleMedium),
            const SizedBox(height: 12),
            runs.when(
              loading: () => const SkeletonList(),
              error: (e, _) => EmptyState(lottie: AppAssets.error, title: 'Chargement impossible', message: e.toString()),
              data: (list) => list.isEmpty
                  ? const EmptyState(lottie: AppAssets.loading, title: 'Aucun build', message: 'Appuyez sur Rebuild pour lancer le premier.')
                  : Column(children: [
                      for (final r in list)
                        AnimatedCard(
                          onTap: () => openUrl(context, r.htmlUrl),
                          child: Row(children: [
                            Expanded(
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Text('#${r.number} · ${r.title}', maxLines: 1, overflow: TextOverflow.ellipsis, style: t.titleSmall),
                                Text('${formatDate(r.createdAt, lang)}${r.isDone ? ' · ⏱ ${formatDuration(r.elapsed)}' : ''}', style: t.bodySmall),
                                BillableText(fullName: repo.fullName, run: r, isPrivate: repo.isPrivate),
                              ]),
                            ),
                            StatusBadge(status: r.status, conclusion: r.conclusion),
                          ]),
                        ),
                    ]),
            ),
          ],
        ),
      ),
    );
  }
}
