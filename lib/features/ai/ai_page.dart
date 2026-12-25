import 'package:flutter/material.dart' hide Text;
import 'package:flutterforge/shared/widgets/tr_text.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../core/providers.dart';
import '../../core/services/attachments.dart';
import '../../core/services/billing_service.dart';
import '../../shared/widgets/animated_card.dart';
import '../../shared/widgets/forge_button.dart';

class AiPage extends ConsumerStatefulWidget {
  const AiPage({super.key});
  @override
  ConsumerState<AiPage> createState() => _AiPageState();
}

class _AiPageState extends ConsumerState<AiPage> {
  final _name = TextEditingController();
  final _idea = TextEditingController();
  bool _busy = false;
  String _status = '';
  String? _error;
  String _kind = 'flutter';
  final List<Attachment> _att = [];

  @override
  void dispose() {
    _name.dispose();
    _idea.dispose();
    super.dispose();
  }

  Future<void> _attach({bool imagesOnly = false}) async {
    try {
      final got = await pickAttachments(imagesOnly: imagesOnly);
      if (!mounted || got.isEmpty) return;
      setState(() {
        for (final a in got) {
          if (a.isZip) _att.removeWhere((x) => x.isZip);
          if (_att.length < 6) _att.add(a);
          if (a.isZip && a.kind != null) _kind = a.kind!;
        }
      });
    } catch (_) {
      if (mounted) setState(() => _error = 'Impossible de lire ce fichier.');
    }
  }

  bool get _hasZip => _att.any((a) => a.isZip);

  Future<void> _generate() async {
    final idea = _idea.text.trim();
    if (idea.length < 10) {
      setState(() => _error = 'Décrivez votre idée en quelques phrases.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _status = 'L\'IA réfléchit à votre projet…';
    });
    try {
      final zip = await ref.read(aiProvider).generateZip(_name.text, idea, (s, n) {
        if (mounted) setState(() => _status = s);
      }, kind: _kind, attachments: List.of(_att));
      if (mounted) context.pushReplacement('/import', extra: zip);
    } on QuotaException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'Connexion impossible. Vérifiez votre réseau.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Créer avec l\'IA')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        AnimatedCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const Icon(Icons.auto_awesome),
            const SizedBox(width: 8),
            Text('Décrivez votre application', style: t.titleMedium),
          ]),
          const SizedBox(height: 12),
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'flutter', label: Text('Flutter'), icon: Icon(Icons.flutter_dash)),
              ButtonSegment(value: 'android', label: Text('Android natif'), icon: Icon(Icons.android)),
            ],
            selected: {_kind},
            onSelectionChanged: _busy ? null : (v) => setState(() => _kind = v.first),
          ),
          const SizedBox(height: 12),
          TextField(
              controller: _name,
              enabled: !_busy,
              decoration: const InputDecoration(labelText: 'Nom de l\'app (optionnel)', hintText: 'Ma Todo')),
          const SizedBox(height: 12),
          TextField(
              controller: _idea,
              enabled: !_busy,
              maxLines: 6,
              maxLength: 3000,
              decoration: const InputDecoration(
                  labelText: _hasZip ? 'Que faut-il faire ? (modifier, corriger, ajouter…)' : 'Votre idée',
                  hintText: _hasZip ? 'Ajoute un mode sombre et corrige le bug du formulaire…' : 'Une app de suivi de dépenses avec catégories, statistiques et mode sombre…')),
          Wrap(spacing: 8, children: [
            OutlinedButton.icon(onPressed: _busy ? null : () => _attach(imagesOnly: true), icon: const Icon(Icons.photo_outlined), label: const Text('Photo')),
            OutlinedButton.icon(onPressed: _busy ? null : () => _attach(), icon: const Icon(Icons.attach_file), label: const Text('ZIP / fichier')),
          ]),
          if (_att.isNotEmpty)
            Wrap(spacing: 6, children: [
              for (final a in _att)
                InputChip(
                  label: Text('${a.icon} ${a.name}'),
                  onDeleted: _busy ? null : () => setState(() => _att.remove(a)),
                ),
            ]),
          if (_error != null) Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error))),
          if (_busy) ...[
            const LinearProgressIndicator(),
            const SizedBox(height: 8),
            Text(_status, style: t.bodySmall),
            const SizedBox(height: 8),
          ],
          SizedBox(
              width: double.infinity,
              child: ForgeButton(label: 'Générer le projet', icon: Icons.bolt, loading: _busy, onPressed: _busy ? null : _generate)),
        ])),
        Text('Joignez un ZIP pour modifier un projet existant, ou une photo (maquette, capture d\'erreur). Pour un projet Android natif, l\'IA écrit du Java. L\'IA génère le code, puis vous pouvez l\'envoyer sur GitHub et construire l\'APK, le tout dans l\'application. La génération prend 1 à 3 minutes.',
            style: t.bodySmall),
      ]),
    );
  }
}
