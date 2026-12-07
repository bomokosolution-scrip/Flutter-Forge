import 'package:flutter/material.dart' hide Text;
import 'package:flutterforge/shared/widgets/tr_text.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/providers.dart';
import '../models/workflow_run.dart';

/// Minutes facturables estimées d'un build terminé (dépôt privé), ou « gratuit » (dépôt public).
class BillableText extends ConsumerWidget {
  const BillableText({super.key, required this.fullName, required this.run, required this.isPrivate});
  final String fullName;
  final WorkflowRun run;
  final bool? isPrivate; // null = confidentialité du dépôt pas encore connue

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!run.isDone || isPrivate == null) return const SizedBox.shrink();
    final style = Theme.of(context).textTheme.bodySmall;
    if (!isPrivate!) return Text('🆓 gratuit (dépôt public)', style: style);
    return ref.watch(runBillableProvider((fullName: fullName, runId: run.id))).when(
          data: (m) => Text('💳 ≈ $m min facturables', style: style),
          loading: () => Text('💳 calcul…', style: style),
          error: (_, __) => const SizedBox.shrink(),
        );
  }
}
