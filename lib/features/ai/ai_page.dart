import 'package:flutter/material.dart' hide Text;
import 'package:flutterforge/shared/widgets/tr_text.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../core/providers.dart';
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

  @override
  void dispose() {
    _name.dispose();
    _idea.dispose();
    super.dispose();
  }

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
      });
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
                  labelText: 'Votre idée',
                  hintText: 'Une app de suivi de dépenses avec catégories, statistiques et mode sombre…')),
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
        Text('L\'IA génère le code, puis vous pouvez l\'envoyer sur GitHub et construire l\'APK, le tout dans l\'application. La génération prend 1 à 3 minutes.',
            style: t.bodySmall),
      ]),
    );
  }
}
