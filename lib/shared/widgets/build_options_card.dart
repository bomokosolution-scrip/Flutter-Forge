import 'package:flutter/material.dart' hide Text;
import 'package:flutterforge/shared/widgets/tr_text.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/providers.dart';
import '../../features/projects/build_tracker.dart';
import 'animated_card.dart';

/// Choix Debug / Release et signature, avant de lancer un build.
class BuildOptionsCard extends ConsumerWidget {
  const BuildOptionsCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final o = ref.watch(buildOptionsProvider);
    final sig = ref.watch(signatureProvider).valueOrNull;
    final canSign = o.release && sig != null;
    void set(BuildOptions v) => ref.read(buildOptionsProvider.notifier).state = v;
    return AnimatedCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Options de build', style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: 10),
        SegmentedButton<bool>(
          segments: const [
            ButtonSegment(value: false, icon: Icon(Icons.bug_report_outlined), label: Text('Debug')),
            ButtonSegment(value: true, icon: Icon(Icons.rocket_launch_outlined), label: Text('Release')),
          ],
          selected: {o.release},
          onSelectionChanged: (v) => set(o.copyWith(release: v.first)),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Signer avec ma signature'),
          subtitle: Text(sig == null
              ? 'Aucune signature : ajoutez-en une dans Paramètres.'
              : o.release
                  ? 'Alias : ${sig.alias}'
                  : 'Disponible en mode Release uniquement.'),
          value: o.sign && canSign,
          onChanged: canSign ? (v) => set(o.copyWith(sign: v)) : null,
        ),
      ]),
    );
  }
}
