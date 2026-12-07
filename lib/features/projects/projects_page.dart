import 'package:flutter/material.dart' hide Text;
import 'package:flutterforge/shared/widgets/tr_text.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../core/constants/app_constants.dart';
import '../../core/providers.dart';
import '../../shared/models/repo.dart';
import '../../shared/widgets/animated_card.dart';
import '../../shared/widgets/empty_state.dart';
import '../../shared/widgets/forge_button.dart';
import '../../shared/widgets/skeleton.dart';

enum _Sort { updated, name }

class ProjectsPage extends ConsumerStatefulWidget {
  const ProjectsPage({super.key});
  @override
  ConsumerState<ProjectsPage> createState() => _ProjectsPageState();
}

class _ProjectsPageState extends ConsumerState<ProjectsPage> {
  String _query = '';
  _Sort _sort = _Sort.updated;

  @override
  Widget build(BuildContext context) {
    final repos = ref.watch(reposProvider);
    return RefreshIndicator(
      onRefresh: () => ref.refresh(reposProvider.future),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        children: [
          Row(children: [
            Expanded(
              child: TextField(
                onChanged: (v) => setState(() => _query = v.toLowerCase()),
                decoration: const InputDecoration(hintText: 'Rechercher un dépôt', prefixIcon: Icon(Icons.search)),
              ),
            ),
            PopupMenuButton<_Sort>(
              icon: const Icon(Icons.sort),
              onSelected: (s) => setState(() => _sort = s),
              itemBuilder: (_) => const [
                PopupMenuItem(value: _Sort.updated, child: Text('Plus récents')),
                PopupMenuItem(value: _Sort.name, child: Text('Nom (A → Z)')),
              ],
            ),
          ]),
          const SizedBox(height: 16),
          repos.when(
            loading: () => const SkeletonList(count: 5),
            error: (e, _) => EmptyState(
                lottie: AppAssets.error,
                title: 'Chargement impossible',
                message: e.toString(),
                action: ForgeButton(label: 'Réessayer', tonal: true, onPressed: () => ref.invalidate(reposProvider))),
            data: (list) {
              final items = list.where((r) => r.name.toLowerCase().contains(_query)).toList()
                ..sort((a, b) => _sort == _Sort.name ? a.name.compareTo(b.name) : b.updatedAt.compareTo(a.updatedAt));
              if (items.isEmpty) {
                return const EmptyState(lottie: AppAssets.loading, title: 'Aucun dépôt trouvé');
              }
              return Column(children: [for (final r in items) _RepoTile(r)]);
            },
          ),
        ],
      ),
    );
  }
}

class _RepoTile extends ConsumerWidget {
  const _RepoTile(this.repo);
  final Repo repo;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = Theme.of(context).textTheme;
    final isActive = ref.watch(activeRepoProvider) == repo.fullName;
    return AnimatedCard(
      onTap: () => context.push('/repo', extra: repo),
      child: Row(children: [
        Hero(tag: 'repo_${repo.id}', child: const Icon(Icons.folder, color: AppColors.accent, size: 32)),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(repo.name, style: t.titleSmall, maxLines: 1, overflow: TextOverflow.ellipsis),
            Text(isActive ? 'Dépôt actif' : (repo.description ?? repo.defaultBranch),
                style: t.bodySmall?.copyWith(color: isActive ? AppColors.success : null),
                maxLines: 1,
                overflow: TextOverflow.ellipsis),
          ]),
        ),
        IconButton(
          tooltip: 'Choisir comme dépôt actif',
          icon: Icon(isActive ? Icons.check_circle : Icons.radio_button_unchecked,
              color: isActive ? AppColors.success : null),
          onPressed: () {
            ref.read(activeRepoProvider.notifier).set(repo.fullName);
            ScaffoldMessenger.of(context)
                .showSnackBar(SnackBar(content: Text('Dépôt actif : ${repo.name}')));
          },
        ),
      ]),
    );
  }
}
