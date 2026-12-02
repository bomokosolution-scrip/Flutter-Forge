import 'package:intl/intl.dart';

String formatBytes(int b) {
  if (b < 1024) return '$b o';
  if (b < 1024 * 1024) return '${(b / 1024).toStringAsFixed(1)} Ko';
  return '${(b / 1048576).toStringAsFixed(1)} Mo';
}

String formatDate(DateTime d, String lang) =>
    DateFormat('dd MMM, HH:mm', lang).format(d.toLocal());

String formatDuration(Duration d) {
  final m = d.inMinutes;
  final sec = d.inSeconds % 60;
  return m > 0 ? '$m min ${sec.toString().padLeft(2, '0')} s' : '$sec s';
}
