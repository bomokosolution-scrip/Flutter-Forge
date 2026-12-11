import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/constants/notif_channels.dart';
import '../../core/providers.dart';
import '../../core/services/billing_service.dart';
import '../../core/services/github_service.dart';
import '../../shared/models/repo.dart';
import '../../shared/models/workflow_run.dart';

enum BuildPhase { idle, dispatching, running, done, failed }

class BuildState {
  const BuildState({this.phase = BuildPhase.idle, this.run, this.error, this.repo, this.steps = const [], this.billableMinutes = 0, this.isPrivate = false});
  final BuildPhase phase;
  final WorkflowRun? run;
  final String? error, repo;
  final List<BuildStep> steps;
  final int billableMinutes;
  final bool isPrivate;
  bool get busy => phase == BuildPhase.dispatching || phase == BuildPhase.running;
}

/// Déclenche le build, interroge GitHub toutes les 10 s et notifie chaque changement.
class BuildTracker extends StateNotifier<BuildState> {
  BuildTracker(this._ref) : super(const BuildState());
  final Ref _ref;
  Timer? _timer;
  String? _lastKey;
  int _polls = 0;
  static const _notifId = 1001;

  Future<void> start(Repo repo) async {
    _timer?.cancel();
    _lastKey = null;
    _polls = 0;
    state = BuildState(phase: BuildPhase.dispatching, repo: repo.fullName);
    final since = DateTime.now().toUtc().subtract(const Duration(seconds: 20));
    final notif = _ref.read(notificationProvider);
    final opts = _ref.read(buildOptionsProvider);
    final gh = _ref.read(githubProvider);
    try {
      await _ref.read(billingProvider).registerProject(repo.fullName, isPrivate: repo.isPrivate);
      var sign = false;
      if (opts.release && opts.sign) {
        final sig = await _ref.read(signatureStoreProvider).load();
        if (sig == null) throw GithubException('Aucune signature enregistrée (Paramètres → Ma signature).');
        await gh.syncSigningSecrets(repo, sig);
        sign = true;
      }
      final withOptions = await gh.dispatchBuild(repo, release: opts.release, sign: sign);
      if (!withOptions && (!opts.release || sign)) {
        await notif.show(NotifChannel.build, _notifId + 1, 'Build lancé avec votre workflow',
            "Les options debug / signature n'agissent pas sur un workflow personnalisé. Onglet Projets → « Mettre à jour le workflow » pour les activer.");
      }
    } on QuotaException catch (e) {
      state = BuildState(phase: BuildPhase.failed, error: e.message, repo: repo.fullName);
      return;
    } on GithubException catch (e) {
      state = BuildState(phase: BuildPhase.failed, error: e.message, repo: repo.fullName);
      await notif.show(NotifChannel.build, _notifId, 'Build impossible', e.message);
      return;
    }
    state = BuildState(phase: BuildPhase.running, repo: repo.fullName);
    _schedule(repo, since, const Duration(seconds: 5));
  }

  void _schedule(Repo repo, DateTime since, Duration d) {
    _timer = Timer(d, () => _poll(repo, since));
  }

  Future<void> _poll(Repo repo, DateTime since) async {
    _polls++;
    final notif = _ref.read(notificationProvider);
    try {
      final runs = await _ref.read(githubProvider).listRuns(repo.fullName, event: 'workflow_dispatch');
      final fresh = runs.where((r) => r.createdAt.isAfter(since)).toList();
      if (fresh.isEmpty) {
        if (_polls > 12) {
          state = BuildState(phase: BuildPhase.failed, error: 'Aucun build détecté.', repo: repo.fullName);
          return;
        }
      } else {
        final run = fresh.first;
        var steps = state.steps;
        var billable = state.billableMinutes;
        try {
          final info = await _ref.read(githubProvider).listJobs(repo.fullName, run.id);
          steps = info.steps;
          billable = info.billableMinutes;
        } on GithubException {
          // on garde les étapes précédentes
        }
        final current = steps.where((st) => !st.isDone).firstOrNull?.name;
        final key = '${run.status}/${run.conclusion}/$current';
        state = BuildState(
            phase: run.isDone ? BuildPhase.done : BuildPhase.running,
            run: run,
            repo: repo.fullName,
            steps: steps,
            billableMinutes: billable,
            isPrivate: repo.isPrivate);
        if (key != _lastKey) {
          _lastKey = key;
          _ref.invalidate(runsProvider(repo.fullName));
          if (run.isDone) {
            await notif.cancel(_notifId);
            await notif.show(
                NotifChannel.build,
                _notifId + 1,
                run.isSuccess ? 'Build réussi ✅' : 'Build échoué ❌',
                run.isSuccess ? '${repo.name} : APK prêt à télécharger.' : '${repo.name} : consultez les logs.');
          } else {
            await notif.show(NotifChannel.build, _notifId,
                run.status == 'in_progress' ? 'Build en cours…' : 'Build en file d\'attente',
                current ?? repo.fullName, ongoing: true);
          }
        }
        if (run.isDone) return;
      }
    } on GithubException {
      // Erreur passagère : on réessaie au prochain cycle.
    }
    _schedule(repo, since, const Duration(seconds: 6));
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}

final buildTrackerProvider =
    StateNotifierProvider<BuildTracker, BuildState>((ref) => BuildTracker(ref));

/// Options choisies avant de lancer un build.
class BuildOptions {
  const BuildOptions({this.release = true, this.sign = false});
  final bool release, sign;
  BuildOptions copyWith({bool? release, bool? sign}) =>
      BuildOptions(release: release ?? this.release, sign: sign ?? this.sign);
}

final buildOptionsProvider = StateProvider<BuildOptions>((_) => const BuildOptions());
