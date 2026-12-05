import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../core/constants/app_constants.dart';
import '../../core/constants/notif_channels.dart';
import '../../core/providers.dart';
import '../../core/services/billing_service.dart';
import '../../core/services/github_service.dart';
import '../../core/utils/format.dart';
import '../../core/utils/launcher.dart';
import '../settings/settings_controller.dart';
import '../../shared/widgets/animated_card.dart';
import '../../shared/widgets/billable_text.dart';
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
  bool _creating = false, _private = false;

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
      if (BillingService.enabled) {
        final sub = await ref.read(billingProvider).me();
        final q = sub.quota;
        if (_private ? sub.usedPriv >= q.priv : sub.usedPub >= q.pub) {
          if (mounted) {
            _snack(_private ? 'Les projets privés sont réservés aux plans Pro.' : 'Limite de projets publics atteinte.');
            context.push('/premium');
          }
          return;
        }
      }
      final repo = await ref.read(githubProvider).createRepo(name, private: _private);
      await ref.read(billingProvider).registerProject(repo.fullName, isPrivate: repo.isPrivate);
      ref.invalidate(subscriptionProvider);
      await ref.read(activeRepoProvider.notifier).set(repo.fullName);
      ref.invalidate(reposProvider);
      _name.clear();
      await ref.read(notificationProvider).show(NotifChannel.sync, 2001, 'Dépôt créé', repo.fullName);
      if (mounted) _snack('Dépôt ${repo.fullName} créé ✅');
    } on QuotaException catch (e) {
      if (mounted) _snack(e.message);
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
      const SizedBox(height: 12),
      if (BillingService.enabled) const _PlanBanner(),
      const _ActiveRepoCard(),
      if (BillingService.enabled)
        AnimatedCard(
          onTap: () => context.push('/ai'),
          child: Row(children: [
            const Icon(Icons.auto_awesome, color: AppColors.accent),
            const SizedBox(width: 12),
            Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Créer avec l\'IA', style: t.titleMedium),
              Text('Décrivez votre idée, Claude génère le projet.', style: t.bodySmall),
            ])),
            const Icon(Icons.chevron_right),
          ]),
        ),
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
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Dépôt privé'),
            subtitle: Text(_private ? 'Code visible par vous seul (minutes GitHub Actions limitées).' : 'Public : code visible de tous, builds gratuits.'),
            secondary: Icon(_private ? Icons.lock : Icons.public),
            value: _private,
            onChanged: (v) => setState(() => _private = v),
          ),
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
      Text('Derniers builds', style: t.titleMedium),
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
    final repo = ref.watch(reposProvider).valueOrNull?.where((x) => x.fullName == active).firstOrNull;
    final isPrivate = repo?.isPrivate;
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
                    for (final r in runs.take(5))
                      AnimatedCard(
                        onTap: () => openUrl(context, r.htmlUrl),
                        child: Row(children: [
                          Expanded(
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text('#${r.number} · $active',
                                maxLines: 1, overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.titleSmall),
                            Text('${formatDate(r.createdAt, lang)}${r.isDone ? ' · ⏱ ${formatDuration(r.elapsed)}' : ''}',
                                style: Theme.of(context).textTheme.bodySmall),
                            BillableText(fullName: active, run: r, isPrivate: isPrivate),
                          ])),
                          StatusBadge(status: r.status, conclusion: r.conclusion),
                        ]),
                      ),
                    if (runs.length > 5 && repo != null)
                      TextButton(
                          onPressed: () => context.push('/repo', extra: repo),
                          child: Text('Voir tout (${runs.length})')),
                  ],
                ),
        );
  }
}

class _ActiveRepoCard extends ConsumerWidget {
  const _ActiveRepoCard();

  void _pick(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => Consumer(builder: (ctx, ref, _) {
        final active = ref.watch(activeRepoProvider);
        return ref.watch(reposProvider).when(
              loading: () => const Padding(padding: EdgeInsets.all(16), child: SkeletonList()),
              error: (e, _) => Padding(padding: const EdgeInsets.all(24), child: Text(e.toString())),
              data: (repos) => repos.isEmpty
                  ? const Padding(padding: EdgeInsets.all(24), child: Text('Aucun dépôt. Créez-en un ci-dessus.'))
                  : ListView(shrinkWrap: true, children: [
                      for (final r in repos)
                        ListTile(
                          leading: Icon(r.isPrivate ? Icons.lock_outline : Icons.folder, color: AppColors.accent),
                          title: Text(r.name, overflow: TextOverflow.ellipsis),
                          trailing: r.fullName == active ? const Icon(Icons.check_circle, color: AppColors.success) : null,
                          onTap: () {
                            ref.read(activeRepoProvider.notifier).set(r.fullName);
                            Navigator.pop(ctx);
                          },
                        ),
                    ]),
            );
      }),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final active = ref.watch(activeRepoProvider);
    final t = Theme.of(context).textTheme;
    return AnimatedCard(
      onTap: () => _pick(context),
      child: Row(children: [
        const Icon(Icons.folder_special_outlined, color: AppColors.accent),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Dépôt actif', style: t.bodySmall),
            Text(active ?? 'Aucun — appuyez pour choisir',
                style: t.titleSmall, maxLines: 1, overflow: TextOverflow.ellipsis),
          ]),
        ),
        TextButton(onPressed: () => context.go('/projects'), child: const Text('Tous')),
        const Icon(Icons.unfold_more),
      ]),
    );
  }
}

class _PlanBanner extends ConsumerWidget {
  const _PlanBanner();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sub = ref.watch(subscriptionProvider).valueOrNull;
    final t = Theme.of(context).textTheme;
    final label = sub?.label ?? '…';
    final colors = {
      Plan.free: Colors.blueGrey,
      Plan.pro: const Color(0xFF0D47A1),
      Plan.promax: const Color(0xFF6A1B9A),
      Plan.superpro: const Color(0xFFE65100),
    };
    final c = colors[sub?.plan ?? Plan.free]!;
    return AnimatedCard(
      onTap: () => context.push('/premium'),
      child: Row(children: [
        Icon(Icons.workspace_premium, color: c, size: 32),
        const SizedBox(width: 12),
        Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Plan $label', style: t.titleMedium?.copyWith(color: c)),
          Text(
              sub == null
                  ? 'Chargement…'
                  : '${sub.usedPub > sub.quota.pub ? sub.quota.pub : sub.usedPub}/${limitText(sub.quota.pub)} publics · '
                      '${sub.usedPriv > sub.quota.priv ? sub.quota.priv : sub.usedPriv}/${limitText(sub.quota.priv)} privés'
                      '${sub.isPaid ? ' · ${sub.daysLeft} j' : ''}',
              style: t.bodySmall),
        ])),
        if (sub?.plan != Plan.superpro) Text(sub?.isPaid == true ? 'Améliorer' : 'Passer Pro', style: TextStyle(color: c, fontWeight: FontWeight.w600)),
      ]),
    );
  }
}
