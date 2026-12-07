import 'package:flutter/material.dart' hide Text;
import 'package:flutterforge/shared/widgets/tr_text.dart';
import '../../core/constants/app_constants.dart';

/// Badge de statut animé (en attente / en cours / réussi / échec).
class StatusBadge extends StatelessWidget {
  const StatusBadge({super.key, required this.status, this.conclusion});
  final String status;
  final String? conclusion;

  @override
  Widget build(BuildContext context) {
    final (Color color, IconData icon, String label) = switch (status) {
      'completed' when conclusion == 'success' => (AppColors.success, Icons.check_circle, 'Réussi'),
      'completed' when conclusion == 'cancelled' => (Colors.grey, Icons.cancel, 'Annulé'),
      'completed' => (AppColors.danger, Icons.error, 'Échec'),
      'in_progress' => (AppColors.primary, Icons.sync, 'En cours'),
      _ => (AppColors.warning, Icons.schedule, 'En attente'),
    };
    return AnimatedContainer(
      duration: const Duration(milliseconds: 300),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(color: color.withOpacity(0.14), borderRadius: BorderRadius.circular(20)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 250),
          child: status == 'in_progress'
              ? SizedBox(
                  key: const ValueKey('spin'),
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(strokeWidth: 2, color: color))
              : Icon(icon, key: ValueKey(label), size: 16, color: color),
        ),
        const SizedBox(width: 6),
        Text(label, style: TextStyle(color: color, fontWeight: FontWeight.w600, fontSize: 12)),
      ]),
    );
  }
}
