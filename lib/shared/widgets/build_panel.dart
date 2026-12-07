import 'dart:async';
import 'dart:io' show Platform;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart' hide Text;
import 'package:flutterforge/shared/widgets/tr_text.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';
import '../../core/constants/app_constants.dart';
import '../../core/providers.dart';
import '../../core/services/github_service.dart';
import '../../core/utils/format.dart';
import '../../core/utils/launcher.dart';
import '../models/workflow_run.dart';
import '../../features/projects/build_tracker.dart';
import 'animated_card.dart';
import 'forge_button.dart';
import 'status_badge.dart';

/// Panneau de suivi du build : statut, progression, téléchargement + installation de l'APK.
class BuildPanel extends ConsumerStatefulWidget {
  const BuildPanel({super.key});
  @override
  ConsumerState<BuildPanel> createState() => _BuildPanelState();
}

class _BuildPanelState extends ConsumerState<BuildPanel> {
  double? _dl; // null = pas de téléchargement en cours
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    // Rafraîchit le chronomètre chaque seconde tant que le build tourne.
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && ref.read(buildTrackerProvider).busy) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  void _snack(String m) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  Future<void> _download(String fullName, int runId) async {
    if (kIsWeb || !Platform.isAndroid) {
      // Hors Android : l'APK se récupère depuis la page du build sur GitHub.
      openUrl(context, 'https://github.com/$fullName/actions/runs/$runId');
      return;
    }
    setState(() => _dl = 0);
    try {
      final dir = (await getExternalStorageDirectory()) ?? await getTemporaryDirectory();
      final file = await ref.read(githubProvider).downloadApk(
            fullName: fullName,
            runId: runId,
            dirPath: dir.path,
            onProgress: (v) {
              if (mounted) setState(() => _dl = v);
            },
          );
      // Ouvre l'installateur Android (autoriser « sources inconnues » si demandé).
      await OpenFilex.open(file.path, type: 'application/vnd.android.package-archive');
    } on GithubException catch (e) {
      if (mounted) _snack(e.message);
    } catch (_) {
      if (mounted) _snack('Téléchargement impossible.');
    } finally {
      if (mounted) setState(() => _dl = null);
    }
  }

  @override
  Widget build(BuildContext context) {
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
          if (run != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text('⏱ ${formatDuration(run.elapsed)}',
                  style: Theme.of(context).textTheme.bodySmall),
            ),
          if (run != null)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                  s.isPrivate
                      ? '💳 ≈ ${s.billableMinutes} min facturables (estimation, dépôt privé)'
                      : '🆓 Dépôt public : minutes gratuites',
                  style: Theme.of(context).textTheme.bodySmall),
            ),
          if (s.busy) ...[
            const SizedBox(height: 12),
            LinearProgressIndicator(
                value: s.steps.isEmpty ? null : s.steps.where((x) => x.isDone).length / s.steps.length,
                minHeight: 6,
                borderRadius: const BorderRadius.all(Radius.circular(6))),
          ],
          if (s.steps.isNotEmpty) ...[
            const SizedBox(height: 12),
            for (final st in s.steps) _StepRow(st),
          ],
          if (run != null && run.isDone) ...[
            const SizedBox(height: 12),
            Wrap(spacing: 8, runSpacing: 8, children: [
              if (run.isSuccess)
                ForgeButton(
                  label: _dl == null ? "Télécharger l'APK" : 'Téléchargement ${(_dl! * 100).round()} %',
                  icon: Icons.download,
                  onPressed: _dl == null && s.repo != null ? () => _download(s.repo!, run.id) : null,
                ),
              ForgeButton(
                  label: 'Voir les logs',
                  icon: Icons.open_in_new,
                  tonal: true,
                  onPressed: () => openUrl(context, run.htmlUrl)),
            ]),
            if (_dl != null) ...[
              const SizedBox(height: 10),
              LinearProgressIndicator(value: _dl, minHeight: 6, borderRadius: BorderRadius.circular(6)),
            ],
            if (run.isSuccess && _dl == null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text("L'APK est téléchargé puis l'installation s'ouvre automatiquement.",
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(color: AppColors.accent)),
              ),
          ],
        ]),
      ),
    );
  }
}

class _StepRow extends StatelessWidget {
  const _StepRow(this.step);
  final BuildStep step;

  @override
  Widget build(BuildContext context) {
    final running = step.status == 'in_progress';
    final (IconData icon, Color color) = step.failed
        ? (Icons.cancel, AppColors.danger)
        : step.skipped
            ? (Icons.remove_circle_outline, Colors.grey)
            : step.isDone
                ? (Icons.check_circle, AppColors.success)
                : (Icons.radio_button_unchecked, Colors.grey);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(children: [
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 250),
          child: running
              ? const SizedBox(
                  key: ValueKey('run'), width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2.2))
              : Icon(icon, key: ValueKey('$icon$color'), size: 18, color: color),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(step.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontWeight: running ? FontWeight.w700 : FontWeight.w400)),
        ),
        if (step.elapsed != null && !step.skipped)
          Text(formatDuration(step.elapsed!), style: const TextStyle(fontSize: 12, color: Colors.grey)),
      ]),
    );
  }
}
