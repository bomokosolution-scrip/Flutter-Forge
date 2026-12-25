import 'dart:convert';
import 'dart:typed_data';
import 'package:archive/archive.dart';
import 'package:flutter/material.dart' hide Text;
import 'package:flutterforge/shared/widgets/tr_text.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../core/constants/app_constants.dart';
import '../../core/constants/notif_channels.dart';
import '../../core/constants/workflow_template.dart';
import '../../core/providers.dart';
import '../../core/services/billing_service.dart';
import '../../core/services/github_service.dart';
import '../../core/utils/format.dart';
import '../../shared/models/local_file.dart';
import '../../shared/models/repo.dart';
import '../../shared/widgets/animated_card.dart';
import '../../shared/widgets/build_options_card.dart';
import '../../shared/widgets/build_panel.dart';
import '../../shared/widgets/empty_state.dart';
import '../../shared/widgets/forge_button.dart';
import '../../shared/widgets/lottie_view.dart';
import '../projects/build_tracker.dart';

enum _Stage { extracting, preview, uploading, uploaded, failed }

class _Node {
  const _Node(this.name, this.depth, this.isDir);
  final String name;
  final int depth;
  final bool isDir;
}

class ImportPage extends ConsumerStatefulWidget {
  const ImportPage({super.key, required this.zipBytes});
  final Uint8List zipBytes;
  @override
  ConsumerState<ImportPage> createState() => _ImportPageState();
}

class _ImportPageState extends ConsumerState<ImportPage> {
  _Stage _stage = _Stage.extracting;
  double _progress = 0;
  String _label = 'Extraction…';
  String? _error, _target;
  List<LocalFile> _files = [];
  List<_Node> _tree = [];
  bool _replaceAll = false, _addWorkflow = true, _hasWorkflow = false, _hasPubspec = false, _zipWfOk = false, _useForgeWf = true, _native = false;
  Repo? _uploaded;

  @override
  void initState() {
    super.initState();
    _extract();
  }

  Future<void> _extract() async {
    setState(() {
      _stage = _Stage.extracting;
      _progress = 0;
      _label = 'Extraction…';
    });
    try {
      final bytes = widget.zipBytes;
      final archive = ZipDecoder().decodeBytes(bytes);
      final entries = archive.files.where((f) => f.isFile && !f.name.contains('..')).toList();
      // Si le ZIP contient un seul dossier racine, on l'aplatit.
      final roots = entries.map((f) => f.name.split('/').first).toSet();
      final strip = roots.length == 1 && entries.every((f) => f.name.contains('/')) ? '${roots.first}/' : '';

      final out = <LocalFile>[];
      for (var i = 0; i < entries.length; i++) {
        final f = entries[i];
        final name = f.name.substring(strip.length);
        final skip = name.isEmpty || name.startsWith('__MACOSX/') || name.endsWith('.DS_Store') ||
            name.startsWith('.git/') || name.startsWith('build/') || name.startsWith('.dart_tool/');
        if (!skip) {
          out.add(LocalFile(name, Uint8List.fromList(f.content as List<int>)));
        }
        if (i % 5 == 0 || i == entries.length - 1) {
          if (!mounted) return;
          setState(() {
            _progress = (i + 1) / entries.length;
            _label = 'Extraction ${i + 1}/${entries.length}';
          });
          await Future<void>.delayed(Duration.zero); // laisse respirer l'UI
        }
      }
      if (out.isEmpty) throw const FormatException('ZIP vide');
      out.sort((a, b) => a.path.compareTo(b.path));
      if (!mounted) return;
      setState(() {
        _files = out;
        _tree = _buildTree(out);
        _hasWorkflow = out.any((f) => f.path.startsWith('.github/workflows/'));
        // Le workflow du ZIP gère-t-il déjà les options FlutterForge (debug/release + signature) ?
        _zipWfOk = out.any((f) =>
            f.path.startsWith('.github/workflows/') && (() {
              final t = utf8.decode(f.bytes, allowMalformed: true);
              return t.contains('build_mode') && t.contains('ANDROID_SIGN_KIND');
            })());
        _useForgeWf = !_zipWfOk;
        _hasPubspec = out.any((f) => f.path == 'pubspec.yaml');
        _native = !_hasPubspec && out.any((f) => f.path == 'settings.gradle' || f.path == 'settings.gradle.kts');
        _stage = _Stage.preview;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'Impossible de lire ce ZIP. Vérifiez que le fichier est valide.';
        _stage = _Stage.failed;
      });
    }
  }

  List<_Node> _buildTree(List<LocalFile> files) {
    final nodes = <_Node>[];
    final seen = <String>{};
    for (final f in files) {
      final parts = f.path.split('/');
      for (var d = 0; d < parts.length - 1; d++) {
        final dirPath = parts.sublist(0, d + 1).join('/');
        if (seen.add(dirPath)) nodes.add(_Node(parts[d], d, true));
      }
      nodes.add(_Node(parts.last, parts.length - 1, false));
    }
    return nodes;
  }

  Future<void> _upload(List<Repo> repos) async {
    final repo = repos.firstWhere((r) => r.fullName == _target);
    final notif = ref.read(notificationProvider);
    setState(() {
      _stage = _Stage.uploading;
      _progress = 0;
      _label = 'Préparation…';
    });
    try {
      await ref.read(billingProvider).registerProject(repo.fullName, isPrivate: repo.isPrivate);
      ref.invalidate(subscriptionProvider);
      final files = [..._files];
      if (_hasWorkflow && _useForgeWf) {
        files.removeWhere((f) => f.path.startsWith('.github/workflows/'));
        files.add(LocalFile('.github/workflows/build.yml', Uint8List.fromList(utf8.encode(workflowFor(_native)))));
      } else if (_addWorkflow && !_hasWorkflow) {
        files.add(LocalFile('.github/workflows/build.yml', Uint8List.fromList(utf8.encode(workflowFor(_native)))));
      }
      await ref.read(githubProvider).uploadFiles(
            repo: repo,
            files: files,
            message: 'Import via FlutterForge',
            deleteMissing: _replaceAll,
            onProgress: (v, l) {
              if (mounted) setState(() {
                _progress = v;
                _label = l;
              });
            },
          );
      await ref.read(activeRepoProvider.notifier).set(repo.fullName);
      ref.invalidate(runsProvider(repo.fullName));
      await notif.show(NotifChannel.sync, 2002, 'Upload terminé', '${files.length} fichiers envoyés vers ${repo.fullName}');
      if (mounted) setState(() {
        _uploaded = repo;
        _stage = _Stage.uploaded;
      });
    } on QuotaException catch (e) {
      if (mounted) setState(() {
        _error = e.message;
        _stage = _Stage.failed;
      });
    } on GithubException catch (e) {
      await notif.show(NotifChannel.sync, 2003, 'Upload échoué', e.message);
      if (mounted) setState(() {
        _error = e.message;
        _stage = _Stage.failed;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Import du projet')),
      body: AnimatedSwitcher(
        duration: const Duration(milliseconds: 300),
        child: KeyedSubtree(
          key: ValueKey(_stage),
          child: ListView(padding: const EdgeInsets.all(16), children: _content(context)),
        ),
      ),
    );
  }

  List<Widget> _content(BuildContext context) {
    final t = Theme.of(context).textTheme;
    switch (_stage) {
      case _Stage.extracting:
      case _Stage.uploading:
        return [
          const SizedBox(height: 40),
          const Center(child: LottieView(AppAssets.loading, size: 160)),
          Center(child: Text(_label, style: t.titleMedium)),
          const SizedBox(height: 16),
          TweenAnimationBuilder<double>(
            tween: Tween(end: _progress),
            duration: const Duration(milliseconds: 250),
            builder: (_, v, __) => LinearProgressIndicator(
                value: v, minHeight: 10, borderRadius: BorderRadius.circular(10)),
          ),
          const SizedBox(height: 8),
          Center(child: Text('${(_progress * 100).round()} %', style: t.bodyMedium)),
        ];
      case _Stage.preview:
        final size = _files.fold<int>(0, (s, f) => s + f.size);
        final reposAsync = ref.watch(reposProvider);
        final shown = _tree.length > 400 ? _tree.sublist(0, 400) : _tree;
        return [
          AnimatedCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${_files.length} fichiers · ${formatBytes(size)}', style: t.titleMedium),
              const SizedBox(height: 8),
              if (_native)
                const Text('🤖 Projet Android natif (Gradle) détecté : il sera compilé avec Gradle.')
              else if (!_hasPubspec)
                const Text('⚠️ Aucun pubspec.yaml à la racine : est-ce bien un projet Flutter ou Android ?'),
              if (_hasWorkflow) ...[
                Text(_zipWfOk
                    ? '✅ Le workflow du ZIP gère déjà les options de build.'
                    : "⚠️ Le workflow du ZIP n'a pas les options debug/release ni la signature."),
                const SizedBox(height: 8),
                SegmentedButton<bool>(
                  showSelectedIcon: false,
                  segments: const [
                    ButtonSegment(value: false, label: Text('Celui du ZIP')),
                    ButtonSegment(value: true, label: Text('Celui de FlutterForge')),
                  ],
                  selected: {_useForgeWf},
                  onSelectionChanged: (v) => setState(() => _useForgeWf = v.first),
                ),
                const SizedBox(height: 6),
                Text(_useForgeWf
                    ? 'Recommandé : debug/release et signature depuis l\'app. Remplace les workflows du ZIP.'
                    : 'Votre workflow est conservé tel quel. Les options debug et signature ne s\'appliqueront pas.'),
              ],
            ]),
          ),
          Text('Aperçu des fichiers', style: t.titleMedium),
          const SizedBox(height: 8),
          Container(
            height: 280,
            decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surface, borderRadius: BorderRadius.circular(16)),
            child: ListView.builder(
              padding: const EdgeInsets.all(8),
              itemCount: shown.length + (_tree.length > shown.length ? 1 : 0),
              itemBuilder: (_, i) {
                if (i == shown.length) return Text('… et ${_tree.length - shown.length} autres');
                final n = shown[i];
                return Padding(
                  padding: EdgeInsets.only(left: n.depth * 14.0, top: 2, bottom: 2),
                  child: Row(children: [
                    Icon(n.isDir ? Icons.folder : Icons.insert_drive_file_outlined,
                        size: 16, color: n.isDir ? AppColors.accent : null),
                    const SizedBox(width: 6),
                    Expanded(child: Text(n.name, overflow: TextOverflow.ellipsis)),
                  ]),
                );
              },
            ),
          ),
          const SizedBox(height: 12),
          if (!_hasWorkflow)
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Ajouter le workflow de build APK'),
              subtitle: const Text('Crée .github/workflows/build.yml'),
              value: _addWorkflow,
              onChanged: (v) => setState(() => _addWorkflow = v),
            ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Remplacer tout le projet'),
            subtitle: const Text('Supprime du dépôt les fichiers absents du ZIP. Sinon, seuls les fichiers du ZIP sont ajoutés ou remplacés.'),
            value: _replaceAll,
            onChanged: (v) => setState(() => _replaceAll = v),
          ),
          reposAsync.when(
            loading: () => const LinearProgressIndicator(),
            error: (e, _) => Text(e.toString()),
            data: (repos) {
              if (repos.isEmpty) {
                return const Text('Aucun dépôt : créez-en un depuis l\'accueil.');
              }
              final active = ref.read(activeRepoProvider);
              _target ??= repos.any((r) => r.fullName == active) ? active : repos.first.fullName;
              return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                DropdownButtonFormField<String>(
                  value: _target,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Dépôt de destination'),
                  items: [
                    for (final r in repos)
                      DropdownMenuItem(value: r.fullName, child: Text(r.fullName, overflow: TextOverflow.ellipsis)),
                  ],
                  onChanged: (v) => setState(() => _target = v),
                ),
                const SizedBox(height: 16),
                SizedBox(
                    width: double.infinity,
                    child: ForgeButton(
                        label: 'Envoyer vers GitHub', icon: Icons.cloud_upload, onPressed: () => _upload(repos))),
              ]);
            },
          ),
        ];
      case _Stage.uploaded:
        final tracker = ref.watch(buildTrackerProvider);
        return [
          const Center(child: LottieView(AppAssets.success, size: 150, repeat: false)),
          Center(child: Text('Projet envoyé vers ${_uploaded?.fullName}', style: t.titleMedium, textAlign: TextAlign.center)),
          const SizedBox(height: 16),
          const BuildPanel(),
          if (!tracker.busy) const BuildOptionsCard(),
          if (tracker.phase == BuildPhase.idle || tracker.phase == BuildPhase.failed)
            SizedBox(
                width: double.infinity,
                child: ForgeButton(
                    label: 'Lancer le build',
                    icon: Icons.rocket_launch,
                    onPressed: () => ref.read(buildTrackerProvider.notifier).start(_uploaded!))),
          const SizedBox(height: 8),
          SizedBox(
              width: double.infinity,
              child: ForgeButton(label: "Retour à l'accueil", tonal: true, onPressed: () => context.go('/home'))),
        ];
      case _Stage.failed:
        return [
          const SizedBox(height: 24),
          EmptyState(
            lottie: AppAssets.error,
            repeat: false,
            title: 'Échec',
            message: _error,
            action: ForgeButton(
              label: 'Réessayer',
              onPressed: () => _files.isEmpty ? _extract() : setState(() => _stage = _Stage.preview),
            ),
          ),
        ];
    }
  }
}
