import 'dart:io';

/// Fichier extrait du ZIP, prêt à être envoyé vers GitHub.
class LocalFile {
  const LocalFile(this.path, this.file, this.size);
  final String path;
  final File file;
  final int size;
}
