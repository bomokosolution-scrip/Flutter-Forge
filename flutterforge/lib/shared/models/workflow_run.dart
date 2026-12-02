class WorkflowRun {
  const WorkflowRun({
    required this.id,
    required this.status,
    required this.htmlUrl,
    required this.createdAt,
    required this.title,
    required this.number,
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
      );

  final int id, number;
  final String status, htmlUrl, title;
  final String? conclusion;
  final DateTime createdAt;

  bool get isDone => status == 'completed';
  bool get isSuccess => isDone && conclusion == 'success';
}

/// Étape d'un job GitHub Actions (checkout, flutter pub get, build apk…).
class BuildStep {
  const BuildStep(this.name, this.status, this.conclusion);
  final String name, status;
  final String? conclusion;
  bool get isDone => status == 'completed';
  bool get failed => isDone && conclusion == 'failure';
  bool get skipped => isDone && (conclusion == 'skipped' || conclusion == 'cancelled');
}
