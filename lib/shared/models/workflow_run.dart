class WorkflowRun {
  const WorkflowRun({
    required this.id,
    required this.status,
    required this.htmlUrl,
    required this.createdAt,
    required this.title,
    required this.number,
    required this.startedAt,
    required this.updatedAt,
    this.conclusion,
  });

  factory WorkflowRun.fromJson(Map<String, dynamic> j) => WorkflowRun(
        id: j['id'] as int,
        status: (j['status'] as String?) ?? 'queued',
        conclusion: j['conclusion'] as String?,
        htmlUrl: j['html_url'] as String,
        createdAt: DateTime.parse(j['created_at'] as String),
        title: (j['display_title'] ?? j['name'] ?? 'Build').toString(),
        number: (j['run_number'] as int?) ?? 0,
        startedAt: DateTime.tryParse((j['run_started_at'] as String?) ?? '') ?? DateTime.parse(j['created_at'] as String),
        updatedAt: DateTime.tryParse((j['updated_at'] as String?) ?? '') ?? DateTime.parse(j['created_at'] as String),
      );

  final int id, number;
  final String status, htmlUrl, title;
  final String? conclusion;
  final DateTime createdAt, startedAt, updatedAt;

  /// Durée de traitement (en direct tant que le build n'est pas terminé).
  Duration get elapsed {
    final d = (isDone ? updatedAt : DateTime.now().toUtc()).difference(startedAt);
    return d.isNegative ? Duration.zero : d;
  }

  bool get isDone => status == 'completed';
  bool get isSuccess => isDone && conclusion == 'success';
}

/// Étape d'un job GitHub Actions (checkout, flutter pub get, build apk…).
class BuildStep {
  const BuildStep(this.name, this.status, this.conclusion, {this.startedAt, this.completedAt});
  final String name, status;
  final String? conclusion;
  final DateTime? startedAt, completedAt;

  Duration? get elapsed {
    final s = startedAt;
    if (s == null) return null;
    final d = (completedAt ?? DateTime.now().toUtc()).difference(s);
    return d.isNegative ? Duration.zero : d;
  }

  bool get isDone => status == 'completed';
  bool get failed => isDone && conclusion == 'failure';
  bool get skipped => isDone && (conclusion == 'skipped' || conclusion == 'cancelled');
}
