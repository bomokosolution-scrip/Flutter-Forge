import 'dart:typed_data';

/// Fichier extrait ou généré, gardé en mémoire (fonctionne sur Android, Windows et web).
class LocalFile {
  const LocalFile(this.path, this.bytes);
  final String path;
  final Uint8List bytes;
  int get size => bytes.length;
}
