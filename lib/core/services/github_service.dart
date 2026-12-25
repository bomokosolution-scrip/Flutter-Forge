import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:archive/archive.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:pinenacl/x25519.dart';
import '../constants/workflow_template.dart';
import '../../shared/models/local_file.dart';
import '../../shared/models/repo.dart';
import '../../shared/models/workflow_run.dart';
import 'signature_store.dart';
import 'storage_service.dart';

class GithubException implements Exception {
  GithubException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Intercepteur d'auth : le token n'est ajouté QUE pour api.github.com.
class _AuthInterceptor extends Interceptor {
  _AuthInterceptor(this._storage);
  final StorageService _storage;

  @override
  void onRequest(RequestOptions o, RequestInterceptorHandler h) async {
    if (o.uri.host == 'api.github.com') {
      if (!o.headers.containsKey('Authorization')) {
        final t = await _storage.readToken();
        if (t != null && t.isNotEmpty) o.headers['Authorization'] = 'Bearer $t';
      }
      o.headers['Accept'] = 'application/vnd.github+json';
      o.headers['X-GitHub-Api-Version'] = '2022-11-28';
    }
    h.next(o);
  }
}

/// Retry automatique (réseau + erreurs 5xx), 3 tentatives max.
class _RetryInterceptor extends Interceptor {
  _RetryInterceptor(this._dio);
  final Dio _dio;

  @override
  void onError(DioException e, ErrorInterceptorHandler h) async {
    final o = e.requestOptions;
    final n = (o.extra['retry'] as int?) ?? 0;
    final code = e.response?.statusCode ?? 0;
    final retryable = code >= 500 ||
        e.type == DioExceptionType.connectionError ||
        e.type == DioExceptionType.connectionTimeout ||
        e.type == DioExceptionType.sendTimeout ||
        e.type == DioExceptionType.receiveTimeout;
    if (retryable && n < 3) {
      o.extra['retry'] = n + 1;
      await Future<void>.delayed(Duration(seconds: n + 1));
      try {
        h.resolve(await _dio.fetch<dynamic>(o));
      } on DioException catch (err) {
        h.next(err);
      }
      return;
    }
    h.next(e);
  }
}

/// Logs sûrs : méthode + chemin + statut uniquement (jamais d'en-têtes ni de corps).
class _SafeLogInterceptor extends Interceptor {
  @override
  void onResponse(Response<dynamic> r, ResponseInterceptorHandler h) {
    debugPrint('[GH] ${r.requestOptions.method} ${r.requestOptions.path} -> ${r.statusCode}');
    h.next(r);
  }

  @override
  void onError(DioException e, ErrorInterceptorHandler h) {
    debugPrint('[GH] ${e.requestOptions.method} ${e.requestOptions.path} -> ${e.response?.statusCode ?? e.type.name}');
    h.next(e);
  }
}

class GithubService {
  GithubService(this._storage) {
    _dio = Dio(BaseOptions(
      baseUrl: 'https://api.github.com',
      connectTimeout: const Duration(seconds: 15),
      receiveTimeout: const Duration(seconds: 30),
      sendTimeout: const Duration(seconds: 60),
    ));
    _dio.interceptors.addAll([
      _AuthInterceptor(_storage),
      _RetryInterceptor(_dio),
      if (kDebugMode) _SafeLogInterceptor(),
    ]);
  }

  final StorageService _storage;
  late final Dio _dio;

  Future<T> _guard<T>(Future<T> Function() f) async {
    try {
      return await f();
    } on DioException catch (e) {
      throw GithubException(_message(e));
    }
  }

  String _message(DioException e) {
    final code = e.response?.statusCode;
    final data = e.response?.data;
    var api = data is Map ? data['message']?.toString() : null;
    if (data is Map && data['errors'] is List && (data['errors'] as List).isNotEmpty) {
      final first = (data['errors'] as List).first;
      if (first is Map && first['message'] != null) api = '${api ?? ''} ${first['message']}'.trim();
    }
    switch (code) {
      case 401:
        return 'Token GitHub invalide ou expiré.';
      case 403:
        return api ?? 'Accès refusé (scopes requis : repo et workflow).';
      case 404:
        return 'Ressource introuvable (dépôt ou workflow absent).';
      case 422:
        return api ?? 'Données refusées par GitHub (nom déjà utilisé ?).';
    }
    if (e.type == DioExceptionType.connectionError ||
        e.type == DioExceptionType.connectionTimeout) {
      return 'Connexion impossible. Vérifiez votre réseau.';
    }
    return api ?? 'Erreur réseau inattendue.';
  }

  /// Vérifie un token SANS le sauvegarder ; renvoie le login GitHub.
  Future<String> verifyToken(String token) => _guard(() async {
        final r = await _dio.get<dynamic>('/user',
            options: Options(headers: {'Authorization': 'Bearer $token'}));
        return (r.data as Map<String, dynamic>)['login'] as String;
      });

  Future<List<Repo>> listRepos() => _guard(() async {
        final out = <Repo>[];
        for (var page = 1; page <= 3; page++) {
          final r = await _dio.get<dynamic>('/user/repos', queryParameters: {
            'per_page': 100, 'page': page, 'sort': 'updated', 'affiliation': 'owner',
          });
          final list = (r.data as List).cast<Map<String, dynamic>>();
          out.addAll(list.map(Repo.fromJson));
          if (list.length < 100) break;
        }
        return out;
      });

  /// Dépôt public ; auto_init crée un premier commit (nécessaire à l'API Git Data).
  Future<Repo> createRepo(String name, {bool private = false}) => _guard(() async {
        final r = await _dio.post<dynamic>('/user/repos', data: {
          'name': name,
          'private': private,
          'auto_init': true,
          'description': 'Créé avec FlutterForge — Bomoko Solution',
        });
        return Repo.fromJson(r.data as Map<String, dynamic>);
      });

  Future<String?> _headCommit(String full, String branch) async {
    try {
      final r = await _dio.get<dynamic>('/repos/$full/git/ref/heads/$branch');
      return ((r.data as Map<String, dynamic>)['object'] as Map<String, dynamic>)['sha'] as String;
    } on DioException catch (e) {
      final c = e.response?.statusCode;
      if (c == 404 || c == 409) return null; // dépôt vide ou branche absente
      rethrow;
    }
  }

  /// Arborescence du dépôt (fichiers uniquement).
  Future<List<({String path, int size})>> listTree(Repo repo) => _guard(() async {
        final r = await _dio.get<dynamic>('/repos/${repo.fullName}/git/trees/${repo.defaultBranch}',
            queryParameters: {'recursive': 1});
        return ((r.data as Map<String, dynamic>)['tree'] as List)
            .cast<Map<String, dynamic>>()
            .where((e) => e['type'] == 'blob')
            .map((e) => (path: e['path'] as String, size: (e['size'] as int?) ?? 0))
            .toList();
      });

  Future<String?> readFile(Repo repo, String path) async {
    try {
      final r = await _dio.get<String>('/repos/${repo.fullName}/contents/$path',
          queryParameters: {'ref': repo.defaultBranch},
          options: Options(responseType: ResponseType.plain, headers: {'Accept': 'application/vnd.github.raw+json'}));
      return r.data;
    } on DioException {
      return null;
    }
  }

  /// Extrait utile du journal du job en échec (erreurs + fin du journal).
  Future<String> failureLog(String fullName, int runId) => _guard(() async {
        final jobs = await _dio.get<dynamic>('/repos/$fullName/actions/runs/$runId/jobs');
        final list = ((jobs.data as Map<String, dynamic>)['jobs'] as List).cast<Map<String, dynamic>>();
        if (list.isEmpty) return '';
        final bad = list.firstWhere((j) => j['conclusion'] == 'failure', orElse: () => list.first);
        final r = await _dio.get<dynamic>('/repos/$fullName/actions/jobs/${bad['id']}/logs',
            options: Options(followRedirects: false, validateStatus: (s) => s != null && s < 400));
        String raw;
        final loc = r.headers.value('location');
        if (loc != null) {
          raw = (await Dio().get<String>(loc, options: Options(responseType: ResponseType.plain))).data ?? '';
        } else {
          raw = r.data?.toString() ?? '';
        }
        final lines = raw
            .split('\n')
            .map((l) => l
                .replaceAll(RegExp(r'\x1B\[[0-9;]*m'), '')
                .replaceFirst(RegExp(r'^\d{4}-\d\d-\d\dT[\d:.]+Z '), '')
                .trimRight())
            .where((l) => l.isNotEmpty)
            .toList();
        final errs = lines.where((l) => l.contains('Error') || l.contains('error:') || l.contains('Exception')).toSet().take(60);
        final tail = lines.length > 40 ? lines.sublist(lines.length - 40) : lines;
        final out = 'ERREURS :\n${errs.join('\n')}\n\nFIN DU JOURNAL :\n${tail.join('\n')}';
        return out.length > 8000 ? out.substring(0, 8000) : out;
      });

  String _mode(String path) =>
      (path == 'gradlew' || path.endsWith('/gradlew') || path.endsWith('.sh')) ? '100755' : '100644';

  /// Blobs → tree → commit → update ref, avec progression 0..1.
  Future<void> uploadFiles({
    required Repo repo,
    required List<LocalFile> files,
    required String message,
    required void Function(double progress, String label) onProgress,
    bool deleteMissing = false,
  }) =>
      _guard(() async {
        final full = repo.fullName;
        final branch = repo.defaultBranch;
        var head = await _headCommit(full, branch);
        if (head == null) {
          // Dépôt vide : on crée un commit initial via l'API Contents.
          onProgress(0, 'Initialisation du dépôt…');
          await _dio.put<dynamic>('/repos/$full/contents/README.md', data: {
            'message': 'Initial commit',
            'content': base64Encode(utf8.encode('# ${repo.name}\n')),
          });
          head = await _headCommit(full, branch);
          if (head == null) throw GithubException('Impossible d\'initialiser le dépôt.');
        }
        final commit = await _dio.get<dynamic>('/repos/$full/git/commits/$head');
        final baseTree = ((commit.data as Map<String, dynamic>)['tree'] as Map<String, dynamic>)['sha'];

        final entries = <Map<String, dynamic>>[];
        const batch = 6;
        for (var i = 0; i < files.length; i += batch) {
          final chunk = files.sublist(i, (i + batch).clamp(0, files.length));
          final shas = await Future.wait(chunk.map((f) async {
            final bytes = f.bytes;
            final r = await _dio.post<dynamic>('/repos/$full/git/blobs',
                data: {'content': base64Encode(bytes), 'encoding': 'base64'});
            return (r.data as Map<String, dynamic>)['sha'] as String;
          }));
          for (var k = 0; k < chunk.length; k++) {
            entries.add({'path': chunk[k].path, 'mode': _mode(chunk[k].path), 'type': 'blob', 'sha': shas[k]});
          }
          final done = (i + chunk.length) / files.length;
          onProgress(done * 0.9, 'Envoi ${i + chunk.length}/${files.length} fichiers');
        }
        if (deleteMissing) {
          // Mode « remplacer tout » : supprime les fichiers absents du ZIP (sauf .github/).
          onProgress(0.91, 'Recherche des fichiers à supprimer…');
          final t = await _dio.get<dynamic>('/repos/$full/git/trees/$baseTree',
              queryParameters: {'recursive': 1});
          final keep = files.map((f) => f.path).toSet();
          for (final e in ((t.data as Map<String, dynamic>)['tree'] as List).cast<Map<String, dynamic>>()) {
            final path = e['path'] as String;
            if (e['type'] == 'blob' && !keep.contains(path) && !path.startsWith('.github/')) {
              entries.add({'path': path, 'mode': e['mode'], 'type': 'blob', 'sha': null});
            }
          }
        }
        onProgress(0.92, 'Création de l\'arborescence…');
        final tree = await _dio.post<dynamic>('/repos/$full/git/trees',
            data: {'base_tree': baseTree, 'tree': entries});
        onProgress(0.96, 'Création du commit…');
        final newCommit = await _dio.post<dynamic>('/repos/$full/git/commits', data: {
          'message': message,
          'tree': (tree.data as Map<String, dynamic>)['sha'],
          'parents': [head],
        });
        await _dio.patch<dynamic>('/repos/$full/git/refs/heads/$branch',
            data: {'sha': (newCommit.data as Map<String, dynamic>)['sha']});
        onProgress(1, 'Terminé');
      });

  /// Déclenche le workflow (mode debug/release + signature) ; secours sans inputs pour les anciens workflows.
  /// Retourne false si le workflow du dépôt n'a pas les options (il est alors lancé tel quel).
  Future<bool> dispatchBuild(Repo repo, {bool release = true, bool sign = false}) => _guard(() async {
        Map<String, dynamic>? wf;
        for (var i = 0; i < 6 && wf == null; i++) {
          final r = await _dio.get<dynamic>('/repos/${repo.fullName}/actions/workflows');
          final list = ((r.data as Map<String, dynamic>)['workflows'] as List)
              .cast<Map<String, dynamic>>()
              .where((w) => w['state'] == 'active')
              .toList();
          wf = list.where((w) => (w['path'] as String).endsWith('build.yml')).firstOrNull ??
              list.firstOrNull;
          // GitHub met quelques secondes à enregistrer un workflow tout juste poussé.
          if (wf == null) await Future<void>.delayed(const Duration(seconds: 3));
        }
        if (wf == null) throw GithubException('Aucun workflow GitHub Actions trouvé dans ce dépôt.');
        final url = '/repos/${repo.fullName}/actions/workflows/${wf['id']}/dispatches';
        try {
          await _dio.post<dynamic>(url, data: {
            'ref': repo.defaultBranch,
            'inputs': {'build_mode': release ? 'release' : 'debug', 'sign': sign ? 'true' : 'false'},
          });
          return true;
        } on DioException catch (e) {
          if (e.response?.statusCode != 422) rethrow;
          // Workflow personnalisé sans inputs : on le lance tel quel.
          await _dio.post<dynamic>(url, data: {'ref': repo.defaultBranch});
          return false;
        }
      });

  /// Envoie la signature dans les secrets GitHub Actions du dépôt (chiffrée avec sa clé publique).
  Future<void> syncSigningSecrets(Repo repo, Signature sig) => _guard(() async {
        final k = await _dio.get<dynamic>('/repos/${repo.fullName}/actions/secrets/public-key');
        final data = k.data as Map<String, dynamic>;
        final box = SealedBox(PublicKey(base64Decode(data['key'] as String)));
        Future<void> put(String name, String value) async {
          final enc = box.encrypt(Uint8List.fromList(utf8.encode(value)));
          await _dio.put<dynamic>('/repos/${repo.fullName}/actions/secrets/$name', data: {
            'encrypted_value': base64Encode(Uint8List.fromList(enc)),
            'key_id': data['key_id'],
          });
        }

        await put('ANDROID_SIGN_KIND', sig.isPem ? 'pem' : 'keystore');
        if (sig.isPem) {
          await put('ANDROID_KEY_PEM', sig.keyPem);
          await put('ANDROID_CERT_PEM', sig.certPem);
        } else {
          await put('ANDROID_KEYSTORE_BASE64', sig.keystoreB64);
        }
        await put('ANDROID_KEYSTORE_PASSWORD', sig.storePass);
        await put('ANDROID_KEY_ALIAS', sig.alias);
        await put('ANDROID_KEY_PASSWORD', sig.keyPass);
      });

  /// Remplace .github/workflows/build.yml par le modèle FlutterForge (options debug/release + signature).
  Future<void> updateWorkflow(Repo repo) => _guard(() async {
        final path = '/repos/${repo.fullName}/contents/.github/workflows/build.yml';
        String? sha;
        try {
          final r = await _dio.get<dynamic>(path, queryParameters: {'ref': repo.defaultBranch});
          sha = (r.data as Map<String, dynamic>)['sha'] as String?;
        } on DioException catch (e) {
          if (e.response?.statusCode != 404) rethrow;
        }
        var native = false;
        try {
          await _dio.get<dynamic>('/repos/${repo.fullName}/contents/pubspec.yaml', queryParameters: {'ref': repo.defaultBranch});
        } on DioException catch (e) {
          if (e.response?.statusCode == 404) native = true;
        }
        await _dio.put<dynamic>(path, data: {
          'message': 'Mise à jour du workflow (FlutterForge)',
          'content': base64Encode(utf8.encode(workflowFor(native))),
          'branch': repo.defaultBranch,
          if (sha != null) 'sha': sha,
        });
      });

  Future<List<WorkflowRun>> listRuns(String fullName, {String? event}) => _guard(() async {
        final r = await _dio.get<dynamic>('/repos/$fullName/actions/runs',
            queryParameters: {'per_page': 10, if (event != null) 'event': event});
        return ((r.data as Map<String, dynamic>)['workflow_runs'] as List)
            .cast<Map<String, dynamic>>()
            .map(WorkflowRun.fromJson)
            .toList();
      });

  /// Étapes des jobs + estimation des minutes facturables (chaque job est arrondi à la minute
  /// supérieure ; coefficient Linux ×1, Windows ×2, macOS ×10, self-hosted ×0).
  /// Seuls les dépôts privés consomment le quota ; les dépôts publics sont gratuits.
  Future<({List<BuildStep> steps, int billableMinutes})> listJobs(String fullName, int runId) =>
      _guard(() async {
        final r = await _dio.get<dynamic>('/repos/$fullName/actions/runs/$runId/jobs');
        final jobs = ((r.data as Map<String, dynamic>)['jobs'] as List).cast<Map<String, dynamic>>();
        final steps = <BuildStep>[];
        var billable = 0;
        for (final j in jobs) {
          final labels = ((j['labels'] as List?) ?? []).map((e) => e.toString().toLowerCase()).toList();
          final mult = labels.contains('self-hosted')
              ? 0
              : labels.any((l) => l.contains('macos'))
                  ? 10
                  : labels.any((l) => l.contains('windows'))
                      ? 2
                      : 1;
          final start = DateTime.tryParse((j['started_at'] as String?) ?? '');
          if (start != null) {
            final end = DateTime.tryParse((j['completed_at'] as String?) ?? '') ?? DateTime.now().toUtc();
            final secs = end.difference(start).inSeconds;
            billable += (secs <= 0 ? 1 : (secs / 60).ceil()) * mult;
          }
          for (final st in ((j['steps'] as List?) ?? []).cast<Map<String, dynamic>>()) {
            steps.add(BuildStep(st['name'] as String, st['status'] as String, st['conclusion'] as String?,
                startedAt: DateTime.tryParse((st['started_at'] as String?) ?? ''),
                completedAt: DateTime.tryParse((st['completed_at'] as String?) ?? '')));
          }
        }
        return (steps: steps, billableMinutes: billable);
      });

  /// Télécharge l'artifact du run, en extrait l'APK et renvoie le fichier.
  Future<File> downloadApk({
    required String fullName,
    required int runId,
    required String dirPath,
    required void Function(double progress) onProgress,
  }) =>
      _guard(() async {
        final list = await _dio.get<dynamic>('/repos/$fullName/actions/runs/$runId/artifacts');
        final arts = ((list.data as Map<String, dynamic>)['artifacts'] as List)
            .cast<Map<String, dynamic>>()
            .where((a) => a['expired'] != true)
            .toList();
        if (arts.isEmpty) throw GithubException('Aucun artifact disponible (expiré ou build sans APK).');
        // L'API répond par une redirection vers une URL signée : on la lit sans la suivre,
        // pour ne jamais envoyer le token à un autre domaine.
        final r = await _dio.get<dynamic>('/repos/$fullName/actions/artifacts/${arts.first['id']}/zip',
            options: Options(followRedirects: false, validateStatus: (s) => s != null && s < 400));
        final url = r.headers.value('location');
        if (url == null) throw GithubException('Lien de téléchargement introuvable.');
        final zip = File('$dirPath/artifact_$runId.zip');
        await Dio().download(url, zip.path, onReceiveProgress: (got, total) {
          if (total > 0) onProgress(got / total * 0.9);
        });
        final archive = ZipDecoder().decodeBytes(await zip.readAsBytes());
        final apk = archive.files.where((f) => f.isFile && f.name.endsWith('.apk')).firstOrNull;
        if (apk == null) throw GithubException("Aucun fichier APK dans l'artifact.");
        final out = File('$dirPath/${fullName.split('/').last}-$runId.apk');
        await out.writeAsBytes(apk.content as List<int>);
        await zip.delete();
        onProgress(1);
        return out;
      });
}
