class Repo {
  const Repo({
    required this.id,
    required this.name,
    required this.owner,
    required this.defaultBranch,
    required this.isPrivate,
    required this.updatedAt,
    this.description,
  });

  factory Repo.fromJson(Map<String, dynamic> j) => Repo(
        id: j['id'] as int,
        name: j['name'] as String,
        owner: (j['owner'] as Map<String, dynamic>)['login'] as String,
        defaultBranch: (j['default_branch'] as String?) ?? 'main',
        isPrivate: (j['private'] as bool?) ?? false,
        updatedAt: DateTime.tryParse((j['updated_at'] as String?) ?? '') ?? DateTime.now(),
        description: j['description'] as String?,
      );

  final int id;
  final String name, owner, defaultBranch;
  final bool isPrivate;
  final DateTime updatedAt;
  final String? description;

  String get fullName => '$owner/$name';
  String get htmlUrl => 'https://github.com/$owner/$name';
}
