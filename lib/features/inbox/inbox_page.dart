import 'package:flutter/material.dart' hide Text;
import 'package:flutterforge/shared/widgets/tr_text.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/providers.dart';
import '../../shared/widgets/animated_card.dart';

class InboxPage extends ConsumerStatefulWidget {
  const InboxPage({super.key});
  @override
  ConsumerState<InboxPage> createState() => _InboxPageState();
}

class _InboxPageState extends ConsumerState<InboxPage> {
  @override
  void initState() {
    super.initState();
    Future.microtask(() async {
      await ref.read(inboxProvider.notifier).poll();
    });
  }

  String _ago(int ms) {
    final d = DateTime.now().difference(DateTime.fromMillisecondsSinceEpoch(ms));
    if (d.inMinutes < 2) return 'À l\'instant';
    if (d.inHours < 1) return 'Il y a ${d.inMinutes} min';
    if (d.inDays < 1) return 'Il y a ${d.inHours} h';
    return 'Il y a ${d.inDays} j';
  }

  @override
  Widget build(BuildContext context) {
    final items = ref.watch(inboxProvider);
    final t = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Messages'), actions: [
        if (items.any((e) => !e.read))
          TextButton(onPressed: () => ref.read(inboxProvider.notifier).markAllRead(), child: const Text('Tout lire')),
        if (items.isNotEmpty)
          IconButton(icon: const Icon(Icons.delete_outline), onPressed: () => ref.read(inboxProvider.notifier).clear()),
      ]),
      body: items.isEmpty
          ? const Center(child: Text('Aucun message pour le moment.'))
          : ListView(padding: const EdgeInsets.all(16), children: [
              for (final m in items)
                AnimatedCard(
                    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Icon(m.read ? Icons.mark_email_read_outlined : Icons.mark_email_unread, color: m.read ? null : const Color(0xFFF7D618)),
                  const SizedBox(width: 12),
                  Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(m.title, style: t.titleSmall),
                    const SizedBox(height: 4),
                    Text(m.body),
                    const SizedBox(height: 6),
                    Text(_ago(m.at), style: t.bodySmall),
                  ])),
                ])),
            ]),
    );
  }
}
