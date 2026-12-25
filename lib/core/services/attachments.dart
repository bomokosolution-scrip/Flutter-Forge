import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;

/// Pièce jointe envoyée à l'IA : photo, fichier texte ou projet ZIP.
class Attachment {
  Attachment({required this.name, this.imageB64, this.text, this.zipTexts, this.zipBytes, this.zipPrefix = '', this.kind});
  final String name;
  final String? imageB64; // JPEG réduit, base64
  final String? text;
  final Map<String, String>? zipTexts;
  final Uint8List? zipBytes;
  final String zipPrefix;
  final String? kind; // 'flutter' | 'android' (projet ZIP)

  bool get isImage => imageB64 != null;
  bool get isZip => zipBytes != null;
  String get icon => isImage ? '🖼️' : (isZip ? '🗜️' : '📄');
}

const _skipDirs = ['/build/', '/.git/', '/.dart_tool/', '/node_modules/', '/.gradle/', '/.idea/', '/Pods/', '/.forge/', '/.github/'];
const _binExt = [
  'png', 'jpg', 'jpeg', 'gif', 'webp', 'ico', 'jar', 'aar', 'so', 'apk', 'aab', 'zip', 'ttf', 'otf', 'woff', 'woff2',
  'mp3', 'mp4', 'wav', 'ogg', 'pdf', 'keystore', 'jks', 'class', 'dex', 'bin', 'lock', 'webm'
];

/// Lit un ZIP et en tire les fichiers texte utiles (limités en taille) + le type de projet.
Map<String, dynamic> _readZip(Uint8List bytes) {
  final arc = ZipDecoder().decodeBytes(bytes);
  final names = arc.files.where((f) => f.isFile).map((f) => f.name.replaceAll('\\', '/')).toList();
  var prefix = '';
  if (names.isNotEmpty) {
    final firsts = names.map((n) => n.contains('/') ? n.substring(0, n.indexOf('/') + 1) : '').toSet();
    if (firsts.length == 1 && firsts.first.isNotEmpty) prefix = firsts.first;
  }
  String rel(String n) => n.startsWith(prefix) ? n.substring(prefix.length) : n;
  final rels = names.map(rel).toSet();
  final kind = rels.contains('pubspec.yaml')
      ? 'flutter'
      : (rels.contains('settings.gradle') || rels.contains('settings.gradle.kts'))
          ? 'android'
          : null;
  int prio(String p) {
    if (p == 'pubspec.yaml' || p.endsWith('AndroidManifest.xml') || p.contains('build.gradle') || p.contains('settings.gradle')) return 0;
    if (p.startsWith('lib/') || p.contains('src/main/java') || p.contains('src/main/kotlin') || p.startsWith('src/')) return 1;
    return 2;
  }

  final cands = <MapEntry<String, ArchiveFile>>[];
  for (final f in arc.files) {
    if (!f.isFile) continue;
    final p = rel(f.name.replaceAll('\\', '/'));
    final low = '/${p.toLowerCase()}';
    if (_skipDirs.any(low.contains)) continue;
    final ext = p.contains('.') ? p.split('.').last.toLowerCase() : '';
    if (_binExt.contains(ext) || f.size > 40000) continue;
    cands.add(MapEntry(p, f));
  }
  cands.sort((a, b) {
    final c = prio(a.key).compareTo(prio(b.key));
    return c != 0 ? c : a.key.compareTo(b.key);
  });
  final texts = <String, String>{};
  var total = 0;
  for (final e in cands) {
    final data = e.value.content as List<int>;
    if (total + data.length > 180000 || texts.length >= 90) continue;
    texts[e.key] = utf8.decode(data, allowMalformed: true);
    total += data.length;
  }
  return {'prefix': prefix, 'kind': kind, 'texts': texts};
}

/// Réduit une image à 1280 px max, JPEG qualité 78, pour rester léger.
String? _shrink(Uint8List bytes) {
  final im = img.decodeImage(bytes);
  if (im == null) return null;
  var out = im;
  if (im.width > 1280 || im.height > 1280) {
    out = im.width >= im.height ? img.copyResize(im, width: 1280) : img.copyResize(im, height: 1280);
  }
  var q = 78;
  var jpg = img.encodeJpg(out, quality: q);
  while (base64Encode(jpg).length > 650000 && q > 40) {
    q -= 14;
    jpg = img.encodeJpg(out, quality: q);
  }
  return base64Encode(jpg);
}

Future<List<Attachment>> pickAttachments({bool imagesOnly = false}) async {
  final res = await FilePicker.platform.pickFiles(
    allowMultiple: true,
    withData: true,
    type: imagesOnly ? FileType.image : FileType.any,
  );
  if (res == null) return [];
  final out = <Attachment>[];
  for (final f in res.files) {
    final b = f.bytes;
    if (b == null) continue;
    final ext = (f.extension ?? '').toLowerCase();
    if (['png', 'jpg', 'jpeg', 'webp', 'gif', 'bmp'].contains(ext)) {
      final b64 = await compute(_shrink, b);
      if (b64 != null) out.add(Attachment(name: f.name, imageB64: b64));
    } else if (ext == 'zip') {
      final m = await compute(_readZip, b);
      out.add(Attachment(
        name: f.name,
        zipBytes: b,
        zipTexts: Map<String, String>.from(m['texts'] as Map),
        zipPrefix: m['prefix'] as String,
        kind: m['kind'] as String?,
      ));
    } else if (!_binExt.contains(ext)) {
      var t = utf8.decode(b, allowMalformed: true);
      if (t.length > 60000) t = t.substring(0, 60000);
      out.add(Attachment(name: f.name, text: t));
    }
  }
  return out;
}

/// Superpose les fichiers renvoyés par l'IA sur le ZIP d'origine.
Uint8List _overlay(Map<String, dynamic> a) {
  final base = a['zip'] as Uint8List;
  final prefix = a['prefix'] as String;
  final files = Map<String, String>.from(a['files'] as Map);
  final arc = ZipDecoder().decodeBytes(base);
  final out = Archive();
  final done = <String>{};
  for (final f in arc.files) {
    if (!f.isFile) continue;
    final n = f.name.replaceAll('\\', '/');
    final rel = n.startsWith(prefix) ? n.substring(prefix.length) : n;
    if (files.containsKey(rel)) {
      final bytes = utf8.encode(files[rel]!);
      out.addFile(ArchiveFile(n, bytes.length, bytes));
      done.add(rel);
    } else {
      out.addFile(ArchiveFile(n, f.size, f.content as List<int>));
    }
  }
  files.forEach((k, v) {
    if (done.contains(k)) return;
    final bytes = utf8.encode(v);
    out.addFile(ArchiveFile('$prefix$k', bytes.length, bytes));
  });
  return Uint8List.fromList(ZipEncoder().encode(out)!);
}

Future<Uint8List> overlayOnZip(Uint8List zip, String prefix, Map<String, String> files) =>
    compute(_overlay, {'zip': zip, 'prefix': prefix, 'files': files});
