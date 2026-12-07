import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../shared/models/repo.dart';
import '../shared/models/workflow_run.dart';
import 'services/ai_service.dart';
import 'services/billing_service.dart';
import 'services/inbox_controller.dart';
import 'services/chat_store.dart';
import 'services/icon_service.dart';
import 'services/github_service.dart';
import 'services/notification_service.dart';
import 'services/push_service.dart';
import 'services/signature_store.dart';
import 'services/storage_service.dart';

final storageProvider = Provider<StorageService>((_) => StorageService());
final notificationProvider = Provider<NotificationService>((_) => NotificationService());
final githubProvider = Provider<GithubService>((ref) => GithubService(ref.watch(storageProvider)));

final tokenProvider = FutureProvider<String?>((ref) => ref.watch(storageProvider).readToken());
final reposProvider = FutureProvider<List<Repo>>((ref) => ref.watch(githubProvider).listRepos());
final runsProvider = FutureProvider.family<List<WorkflowRun>, String>(
    (ref, fullName) => ref.watch(githubProvider).listRuns(fullName));

/// Dépôt « actif » (dernier utilisé), mémorisé entre les sessions.
class ActiveRepoController extends StateNotifier<String?> {
  ActiveRepoController(this._s) : super(null) {
    _s.read('active_repo').then((v) {
      if (v != null && v.isNotEmpty) state = v;
    });
  }
  final StorageService _s;
  Future<void> clear() async {
    state = null;
    await _s.delete('active_repo');
  }

  Future<void> set(String fullName) async {
    state = fullName;
    await _s.write('active_repo', fullName);
  }
}

final activeRepoProvider = StateNotifierProvider<ActiveRepoController, String?>(
    (ref) => ActiveRepoController(ref.read(storageProvider)));

final signatureStoreProvider = Provider<SignatureStore>((ref) => SignatureStore(ref.watch(storageProvider)));
final signatureProvider = FutureProvider<Signature?>((ref) => ref.watch(signatureStoreProvider).load());

/// Minutes facturables estimées d'un run terminé (mis en cache : un run terminé ne change plus).
final runBillableProvider = FutureProvider.family<int, ({String fullName, int runId})>((ref, a) async =>
    (await ref.watch(githubProvider).listJobs(a.fullName, a.runId)).billableMinutes);

final billingProvider = Provider<BillingService>((ref) => BillingService(ref.watch(storageProvider)));
bool _subWarm = false;

/// Abonnement : affiché instantanément depuis le cache local, puis confirmé par le serveur.
final subscriptionProvider = FutureProvider<Subscription>((ref) async {
  final b = ref.watch(billingProvider);
  if (!_subWarm) {
    _subWarm = true;
    final c = await b.cachedMe();
    if (c != null) {
      Future(() async {
        try {
          await b.me();
        } catch (_) {}
        try {
          ref.invalidateSelf();
        } catch (_) {}
      });
      return c;
    }
  }
  return b.me();
});

/// Incrémenté quand le serveur demande une resynchronisation (push silencieux).
final syncProvider = StateProvider<int>((_) => 0);
final aiProvider = Provider<AiService>((ref) => AiService(ref.watch(storageProvider)));
final iconProvider = Provider<IconService>((_) => IconService());
final chatStoreProvider = Provider<ChatStore>((_) => ChatStore());

/// Login GitHub du compte connecté (mémorisé ; récupéré une fois si absent).
final loginProvider = FutureProvider<String?>((ref) async {
  final st = ref.watch(storageProvider);
  final saved = await st.read('gh_login');
  if (saved != null && saved.isNotEmpty) return saved;
  final t = await st.readToken();
  if (t == null || t.isEmpty) return null;
  try {
    final l = await ref.read(githubProvider).verifyToken(t);
    await st.write('gh_login', l);
    return l;
  } catch (_) {
    return null;
  }
});

/// Changement de compte : met à jour le stockage ET tout l'état affiché, immédiatement.
class AuthActions {
  AuthActions(this._ref);
  final Ref _ref;

  void _refreshAll() {
    _ref.invalidate(tokenProvider);
    _ref.invalidate(loginProvider);
    _ref.invalidate(reposProvider);
    _ref.invalidate(runsProvider);
    _ref.invalidate(subscriptionProvider);
  }

  Future<void> signedIn(String token, String login) async {
    final st = _ref.read(storageProvider);
    await st.saveToken(token);
    await st.write('gh_login', login);
    await st.delete('sub_cache');
    await _ref.read(activeRepoProvider.notifier).clear();
    _refreshAll();
  }

  Future<void> signOut() async {
    final st = _ref.read(storageProvider);
    await st.delete('gh_token');
    await st.delete('gh_login');
    await st.delete('sub_cache');
    await _ref.read(activeRepoProvider.notifier).clear();
    _refreshAll();
  }
}

final authProvider = Provider<AuthActions>((ref) => AuthActions(ref));

final inboxProvider = StateNotifierProvider<InboxController, List<InboxItem>>(
    (ref) => InboxController(ref.watch(billingProvider), ref.watch(storageProvider), ref.watch(notificationProvider)));

final pushProvider = Provider<PushService>((ref) => PushService(
    ref.watch(billingProvider), ref.watch(notificationProvider), () async {
      ref.invalidate(subscriptionProvider);
      ref.read(syncProvider.notifier).state++;
      await ref.read(inboxProvider.notifier).poll();
    }));
