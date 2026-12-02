import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/constants/app_constants.dart';
import '../../core/utils/launcher.dart';
import '../../features/projects/build_tracker.dart';
import 'animated_card.dart';
import 'forge_button.dart';
import 'status_badge.dart';

/// Panneau de suivi du build en cours (statut, progression, bouton APK).
class BuildPanel extends ConsumerWidget {
  const BuildPanel({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(buildTrackerProvider);
    if (s.phase == BuildPhase.idle) return const SizedBox.shrink();
    final run = s.run;
    final title = switch (s.phase) {
      BuildPhase.dispatching => 'Déclenchement du build…',
      BuildPhase.failed => s.error ?? 'Erreur',
      _ => run == null ? 'En attente du démarrage…' : '${run.title} · #${run.number}',
    };
    return AnimatedCard(
      child: AnimatedSize(
        duration: const Duration(milliseconds: 250),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Text(title, style: Theme.of(context).textTheme.titleMedium)),
            if (s.phase == BuildPhase.failed)
              const StatusBadge(status: 'completed', conclusion: 'failure')
            else
              StatusBadge(status: run?.status ?? 'queued', conclusion: run?.conclusion),
          ]),
          if (s.busy) ...[
            const SizedBox(height: 12),
            const LinearProgressIndicator(minHeight: 6, borderRadius: BorderRadius.all(Radius.circular(6))),
          ],
          if (run != null && run.isDone) ...[
            const SizedBox(height: 12),
            Wrap(spacing: 8, runSpacing: 8, children: [
              if (run.isSuccess)
                ForgeButton(
                    label: "Télécharger l'APK",
                    icon: Icons.download,
                    onPressed: () => openUrl(context, run.htmlUrl)),
              ForgeButton(
                  label: 'Voir les logs',
                  icon: Icons.open_in_new,
                  tonal: true,
                  onPressed: () => openUrl(context, run.htmlUrl)),
            ]),
            if (run.isSuccess)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text("L'APK se trouve dans « Artifacts » en bas de la page GitHub.",
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(color: AppColors.primary)),
              ),
          ],
        ]),
      ),
    );
  }
}
