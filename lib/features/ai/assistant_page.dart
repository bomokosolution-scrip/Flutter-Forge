import 'dart:convert';
import 'dart:typed_data';
import 'dart:io';
import 'package:flutter/material.dart' hide Text;
import 'package:flutterforge/shared/widgets/tr_text.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import '../../core/providers.dart';
import '../../core/services/ai_service.dart';
import '../../core/services/attachments.dart';
import '../../core/services/billing_service.dart';
import '../../core/services/chat_store.dart';
import '../../core/services/github_service.dart';
import '../../shared/models/local_file.dart';
import '../../shared/models/repo.dart';
import '../projects/build_tracker.dart';

class AssistantArgs {
  const AssistantArgs(this.repo, {this.fixRunId});
  final Repo repo;
  final int? fixRunId;
}

class AssistantPage extends ConsumerStatefulWidget {
  const AssistantPage({super.key, required this.args});
  final AssistantArgs args;
  @override
  ConsumerState<AssistantPage> createState() => _AssistantPageState();
}

class _AssistantPageState extends ConsumerState<AssistantPage> {
  final _input = TextEditingController();
  final _scroll = ScrollController();
  List<ChatMsg> _msgs = [];
  List<({String path, int size})>? _tree;
  bool _busy = false, _loaded = false;
  String? _error;
  Repo get _repo => widget.args.repo;

  static const _binExt = {'png', 'jpg', 'jpeg', 'gif', 'webp', 'ttf', 'otf', 'jar', 'zip', 'json_lottie', 'ico', 'mp3', 'mp4'};

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    _msgs = await ref.read(chatStoreProvider).load(_repo.fullName);
    if (!mounted) return;
    setState(() => _loaded = true);
    _toEnd();
    if (widget.args.fixRunId != null) _autoFix(widget.args.fixRunId!);
  }

  @override
  void dispose() {
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _toEnd() => WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scroll.hasClients) _scroll.jumpTo(_scroll.position.maxScrollExtent);
      });

  Future<void> _save() => ref.read(chatStoreProvider).save(_repo.fullName, _msgs);

  /// Arborescence + fichiers clés (pubspec, main, fichiers cités) envoyés comme contexte.
  Future<String> _context(String hint) async {
    final gh = ref.read(githubProvider);
    _tree ??= await gh.listTree(_repo);
    final paths = _tree!.where((e) => !_binExt.contains(p.extension(e.path).replaceFirst('.', '').toLowerCase())).toList();
    final want = <String>{'pubspec.yaml', 'lib/main.dart'};
    for (final m in RegExp(r'[\w./-]+\.(dart|yaml|json|gradle|kts|xml|properties)').allMatches(hint)) {
      final cand = m.group(0)!;
      final hit = paths.where((e) => e.path == cand || e.path.endsWith('/$cand')).map((e) => e.path);
      want.addAll(hit);
    }
    final out = StringBuffer('Dépôt : ${_repo.fullName}\nFichiers :\n');
    for (final e in paths.take(200)) {
      out.writeln(e.path);
    }
    var total = 0;
    for (final f in want.take(8)) {
      if (!paths.any((e) => e.path == f)) continue;
      var c = await gh.readFile(_repo, f) ?? '';
      if (c.length > 12000) c = c.substring(0, 12000);
      if (total + c.length > 40000) break;
      total += c.length;
      out.writeln('\n--- $f ---\n$c');
    }
    return out.toString();
  }

  /// Historique envoyé : 12 derniers messages, rôles alternés, fichiers proposés résumés.
  List<Map<String, String>> _history() {
    final out = <Map<String, String>>[];
    for (final m in _msgs.where((m) => m.text.trim().isNotEmpty).toList().reversed.take(12).toList().reversed) {
      var t = m.text;
      if (m.role == 'assistant') {
        final r = AiReply.parse(t);
        t = r.files.isEmpty ? t : '${r.text}\n[Fichiers proposés : ${r.files.keys.join(', ')}]';
      }
      if (out.isNotEmpty && out.last['role'] == m.role) {
        out.last['content'] = '${out.last['content']}\n\n$t';
      } else {
        out.add({'role': m.role, 'content': t});
      }
    }
    while (out.isNotEmpty && out.first['role'] != 'user') {
      out.removeAt(0);
    }
    return out;
  }

  Future<void> _autoFix(int runId) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final log = await ref.read(githubProvider).failureLog(_repo.fullName, runId);
      // Erreur connue côté workflow (ancien modèle) : correction automatique, sans IA ni quota.
      if (log.contains('is not a valid Dart package name')) {
        await ref.read(githubProvider).updateWorkflow(_repo);
        _msgs.add(ChatMsg('assistant', 'J\'ai mis à jour le workflow de build (nom de projet invalide pour Flutter). Je relance le build.'));
        await _save();
        ref.read(buildTrackerProvider.notifier).start(_repo);
        if (mounted) Navigator.of(context).pop();
        return;
      }
      await _send('Le build GitHub Actions a échoué. Voici l\'extrait du journal :\n\n$log\n\nCorrige le projet : explique la cause et renvoie uniquement les fichiers modifiés.',
          hint: log);
    } on GithubException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  final List<Attachment> _att = [];

  Future<void> _attach({bool imagesOnly = false}) async {
    try {
      final got = await pickAttachments(imagesOnly: imagesOnly);
      if (!mounted || got.isEmpty) return;
      setState(() {
        for (final a in got) {
          if (_att.length < 5) _att.add(a);
        }
      });
    } catch (_) {
      if (mounted) setState(() => _error = 'Impossible de lire ce fichier.');
    }
  }

  /// Texte des pièces jointes (fichiers et contenu d'un ZIP), limité en taille.
  String _attText(List<Attachment> list) {
    final b = StringBuffer();
    for (final a in list) {
      if (a.text != null) b.writeln('=== FILE: ${a.name} ===\n${a.text}\n');
      if (a.zipTexts != null) {
        b.writeln('Contenu du ZIP « ${a.name} » :');
        a.zipTexts!.forEach((k, v) => b.writeln('=== FILE: $k ===\n$v\n'));
      }
    }
    final t = b.toString();
    return t.length > 150000 ? t.substring(0, 150000) : t;
  }

  Future<void> _send(String text, {String hint = '', List<Attachment> attachments = const []}) async {
    _msgs.add(ChatMsg('user', attachments.isEmpty ? text : '$text\n📎 ${attachments.map((a) => a.name).join(', ')}'));
    final reply = ChatMsg('assistant', '');
    _msgs.add(reply);
    setState(() {
      _busy = true;
      _error = null;
    });
    _toEnd();
    try {
      final ctx = await _context('$text $hint');
      final hist = _history()..removeWhere((m) => m['content']!.isEmpty);
      final extra = _attText(attachments);
      if (extra.isNotEmpty && hist.isNotEmpty && hist.last['role'] == 'user') {
        hist.last['content'] = '${hist.last['content']}\n\nFichiers joints :\n$extra';
      }
      final imgs = [for (final a in attachments) if (a.isImage) a.imageB64!];
      await ref.read(aiProvider).chat(hist, ctx, images: imgs, (full) {
        reply.text = full;
        if (mounted) {
          setState(() {});
          _toEnd();
        }
      });
    } on QuotaException catch (e) {
      _error = e.message;
    } on GithubException catch (e) {
      _error = e.message;
    } catch (_) {
      _error = 'Erreur inattendue. Réessayez.';
    }
    if (reply.text.trim().isEmpty) _msgs.remove(reply);
    await _save();
    if (mounted) setState(() => _busy = false);
    _toEnd();
  }

  Future<void> _apply(ChatMsg m, {bool rebuild = false}) async {
    final files = AiReply.parse(m.text).files;
    if (files.isEmpty) return;
    setState(() => _busy = true);
    try {
      final list = <LocalFile>[for (final e in files.entries) LocalFile(e.key, Uint8List.fromList(utf8.encode(e.value)))];
      await ref.read(githubProvider).uploadFiles(
          repo: _repo, files: list, message: 'Modification via assistant IA', onProgress: (_, __) {});
      m.applied = true;
      _tree = null;
      await _save();
      if (rebuild) {
        ref.read(buildTrackerProvider.notifier).start(_repo);
        if (mounted) Navigator.of(context).pop();
        return;
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Modifications envoyées ✅')));
      }
    } on GithubException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _bubble(ChatMsg m) {
    final cs = Theme.of(context).colorScheme;
    final isUser = m.role == 'user';
    final r = isUser ? null : AiReply.parse(m.text);
    final streaming = _busy && identical(m, _msgs.last) && !isUser;
    return Align(
      alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.88),
        margin: const EdgeInsets.symmetric(vertical: 4),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
            color: isUser ? cs.primaryContainer : cs.surfaceContainerHighest, borderRadius: BorderRadius.circular(16)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SelectableText(isUser ? m.text : (r!.text.isEmpty && streaming ? '…' : r.text)),
          if (r != null && r.files.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(spacing: 6, runSpacing: 4, children: [
              for (final f in r.files.keys) Chip(label: Text(f, style: const TextStyle(fontSize: 11)), visualDensity: VisualDensity.compact),
            ]),
            if (streaming) const Padding(padding: EdgeInsets.only(top: 6), child: Text('Écriture des fichiers…')),
            if (!streaming && !m.applied)
              Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Wrap(spacing: 8, children: [
                    FilledButton.tonal(onPressed: _busy ? null : () => _apply(m), child: const Text('Appliquer')),
                    FilledButton(onPressed: _busy ? null : () => _apply(m, rebuild: true), child: const Text('Appliquer et rebuild')),
                  ])),
            if (m.applied) const Padding(padding: EdgeInsets.only(top: 6), child: Text('✅ Appliqué')),
          ],
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('Assistant · ${_repo.name}', overflow: TextOverflow.ellipsis), actions: [
        IconButton(
            tooltip: 'Effacer l\'historique',
            icon: const Icon(Icons.delete_outline),
            onPressed: _busy
                ? null
                : () async {
                    await ref.read(chatStoreProvider).clear(_repo.fullName);
                    setState(() => _msgs = []);
                  }),
      ]),
      body: Column(children: [
        Expanded(
          child: !_loaded
              ? const Center(child: CircularProgressIndicator())
              : _msgs.isEmpty
                  ? const Center(
                      child: Padding(
                          padding: EdgeInsets.all(24),
                          child: Text(
                              'Dites à l\'IA ce que vous voulez : ajouter une fonction, corriger une erreur, connecter Firebase ou Supabase…\n\nElle ne modifie rien sans que vous appuyiez sur « Appliquer ». Ne collez jamais de clé secrète.',
                              textAlign: TextAlign.center)))
                  : ListView(controller: _scroll, padding: const EdgeInsets.all(12), children: [for (final m in _msgs) _bubble(m)]),
        ),
        if (_error != null)
          Padding(padding: const EdgeInsets.fromLTRB(16, 4, 16, 0), child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error))),
        if (_busy) const LinearProgressIndicator(),
        SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 6, 12, 8),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              if (_att.isNotEmpty)
                Align(
                    alignment: Alignment.centerLeft,
                    child: Wrap(spacing: 6, children: [
                      for (final a in _att)
                        InputChip(
                            label: Text('${a.icon} ${a.name}'),
                            onDeleted: _busy ? null : () => setState(() => _att.remove(a))),
                    ])),
              Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              PopupMenuButton<String>(
                  enabled: !_busy,
                  icon: const Icon(Icons.attach_file),
                  onSelected: (v) => _attach(imagesOnly: v == 'img'),
                  itemBuilder: (_) => const [
                        PopupMenuItem(value: 'img', child: Text('Photo')),
                        PopupMenuItem(value: 'file', child: Text('Fichier ou ZIP')),
                      ]),
              Expanded(
                  child: TextField(
                      controller: _input,
                      minLines: 1,
                      maxLines: 5,
                      enabled: !_busy,
                      decoration: const InputDecoration(hintText: 'Votre message…'))),
              const SizedBox(width: 8),
              IconButton.filled(
                  icon: const Icon(Icons.send),
                  onPressed: _busy
                      ? null
                      : () {
                          final t = _input.text.trim();
                          if (t.isEmpty && _att.isEmpty) return;
                          _input.clear();
                          final at = List<Attachment>.of(_att);
                          setState(_att.clear);
                          _send(t.isEmpty ? 'Voir les fichiers joints.' : t, attachments: at);
                        }),
            ]),
            ]),
          ),
        ),
      ]),
    );
  }
}
