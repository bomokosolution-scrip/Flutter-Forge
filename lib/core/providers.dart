import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../shared/models/repo.dart';
import '../shared/models/workflow_run.dart';
import 'services/ai_service.dart';
import 'services/billing_service.dart';
import 'services/chat_store.dart';
import 'services/icon_service.dart';
import 'services/github_service.dart';
import 'services/notification_service.dart';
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
final subscriptionProvider = FutureProvider<Subscription>((ref) => ref.watch(billingProvider).me());
final aiProvider = Provider<AiService>((ref) => AiService(ref.watch(storageProvider)));
final iconProvider = Provider<IconService>((_) => IconService());
final chatStoreProvider = Provider<ChatStore>((_) => ChatStore());
