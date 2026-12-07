import 'package:flutter/material.dart' hide Text;
import 'package:flutterforge/shared/widgets/tr_text.dart';
import 'lottie_view.dart';

class EmptyState extends StatelessWidget {
  const EmptyState({super.key, required this.lottie, required this.title, this.message, this.action, this.size = 120, this.repeat = true});
  final String lottie, title;
  final String? message;
  final Widget? action;
  final double size;
  final bool repeat;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        LottieView(lottie, size: size, repeat: repeat),
        Text(title, style: t.titleMedium, textAlign: TextAlign.center),
        if (message != null) ...[
          const SizedBox(height: 4),
          Text(message!, style: t.bodyMedium, textAlign: TextAlign.center),
        ],
        if (action != null) ...[const SizedBox(height: 12), action!],
      ]),
    );
  }
}
