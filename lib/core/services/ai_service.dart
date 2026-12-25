import 'dart:typed_data';
import 'attachments.dart';
import 'dart:convert';
import 'dart:io';
import 'package:archive/archive.dart';
import 'package:dio/dio.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import '../constants/app_constants.dart';
import 'billing_service.dart';
import 'storage_service.dart';

/// Réponse IA découpée : explication + fichiers proposés (=== FILE: chemin ===).
class AiReply {
  AiReply(this.text, this.files);
  final String text;
  final Map<String, String> files;

  static final _marker = RegExp(r'^=== FILE: (.+?) ===[ \t]*\r?\n', multiLine: true);

  /// Chemins interdits : sortie du projet, workflows (risque d'exfiltration de secrets) et dossier .forge.
  static bool safePath(String path) =>
      !(path.startsWith('/') || path.contains('..') || path.startsWith('.github/') || path.startsWith('.forge/'));

  factory AiReply.parse(String raw) {
    final ms = _marker.allMatches(raw).toList();
    if (ms.isEmpty) return AiReply(raw.trim(), {});
    final files = <String, String>{};
    for (var i = 0; i < ms.length; i++) {
      final path = ms[i].group(1)!.trim();
      final end = i + 1 < ms.length ? ms[i + 1].start : raw.length;
      var body = raw.substring(ms[i].end, end).trimRight();
      body = body.replaceAll(RegExp(r'^```\w*\n'), '').replaceAll(RegExp(r'\n```$'), '');
      if (safePath(path)) files[path] = '$body\n';
    }
    return AiReply(raw.substring(0, ms.first.start).trim(), files);
  }
}

/// IA (Gemini en gratuit, Claude en payant) via le serveur de facturation : génération de projet et assistant.
class AiService {
  AiService(this._storage);
  final StorageService _storage;

  Dio get _dio => Dio(BaseOptions(
      baseUrl: AppTexts.billingUrl,
      connectTimeout: const Duration(seconds: 15),
      receiveTimeout: Duration.zero,
      validateStatus: (s) => s != null && s < 500));

  /// Appelle un endpoint IA en streaming et renvoie le texte complet (onText reçoit le texte cumulé).
  Future<String> _stream(String path, Map<String, dynamic> data, void Function(String full) onText) async {
    final Response<ResponseBody> r;
    try {
      r = await _dio.post<ResponseBody>(path,
          data: data,
          options: Options(
              responseType: ResponseType.stream,
              headers: {'Authorization': 'Bearer ${await _storage.readToken() ?? ''}'}));
    } on DioException catch (e) {
      if (e.type == DioExceptionType.badResponse) {
        throw QuotaException('Le service IA est momentanément indisponible. Réessayez dans un instant.');
      }
      throw QuotaException('Connexion impossible (${e.type.name}). Vérifiez votre réseau.');
    }
    if (r.statusCode == 402) {
      throw QuotaException('Limite d\'utilisation de l\'IA atteinte pour aujourd\'hui. Passez à un plan supérieur ou revenez demain.');
    }
    if (r.statusCode != 200) throw QuotaException('Service IA indisponible (${r.statusCode}). Réessayez plus tard.');

    final provider = r.headers.value('x-ai-provider') ?? 'gemini'; // jamais affiché à l'utilisateur
    final buf = StringBuffer();
    var pending = '';
    try {
      await for (final chunk in r.data!.stream.cast<List<int>>().transform(utf8.decoder)) {
        pending += chunk;
        int i;
        var changed = false;
        while ((i = pending.indexOf('\n')) >= 0) {
          final line = pending.substring(0, i).trim();
          pending = pending.substring(i + 1);
          if (!line.startsWith('data:')) continue;
          try {
            final d = jsonDecode(line.substring(5)) as Map<String, dynamic>;
            if (d['error'] != null || d['type'] == 'error') {
              throw QuotaException('Erreur du service IA. Réessayez plus tard.');
            }
            String? txt;
            if (provider == 'claude') {
              if (d['type'] == 'content_block_delta') txt = (d['delta'] as Map?)?['text'] as String?;
            } else if (provider == 'openai') {
              txt = (((d['choices'] as List?)?.firstOrNull as Map?)?['delta'] as Map?)?['content'] as String?;
            } else {
              final parts = ((d['candidates'] as List?)?.firstOrNull as Map?)?['content']?['parts'] as List?;
              txt = parts?.map((x) => (x as Map)['text'] ?? '').join();
            }
            if (txt != null && txt.isNotEmpty) {
              buf.write(txt);
              changed = true;
            }
          } on QuotaException {
            rethrow;
          } catch (_) {}
        }
        if (changed) onText(buf.toString());
      }
    } on DioException catch (e) {
      throw QuotaException('Connexion interrompue (${e.type.name}). Réessayez.');
    }
    return buf.toString();
  }

  /// Assistant : conversation + contexte du projet. Renvoie le texte brut de la réponse.
  Future<String> chat(List<Map<String, String>> messages, String context, void Function(String full) onText,
          {List<String> images = const []}) =>
      _stream('/v1/ai/chat', {
        'messages': messages,
        'context': context,
        if (images.isNotEmpty) 'images': [for (final i in images) {'mime': 'image/jpeg', 'data': i}],
      }, onText);

  Future<Uint8List> generateZip(String name, String idea, void Function(String status, int files) onProgress,
      {String kind = 'flutter', List<Attachment> attachments = const []}) async {
    var files = 0;
    Attachment? base;
    for (final a in attachments) {
      if (a.isZip) base = a;
    }
    final extras = StringBuffer();
    for (final a in attachments) {
      if (a.text != null) extras.writeln('=== FILE: ${a.name} ===\n${a.text}\n');
    }
    final text = await _stream('/v1/ai/generate', {
      'name': name,
      'idea': idea,
      'kind': kind,
      if (base != null) 'files': base.zipTexts,
      if (extras.isNotEmpty) 'extras': extras.toString(),
      'images': [for (final a in attachments) if (a.isImage) {'mime': 'image/jpeg', 'data': a.imageB64}],
    }, (full) {
      final n = RegExp(r'^=== FILE: ', multiLine: true).allMatches(full).length;
      if (n != files) {
        files = n;
        onProgress('Écriture du fichier $files…', files);
      }
    });
    if (text.contains('=== ERROR ===')) throw QuotaException('La génération a été interrompue. Réessayez.');
    final reply = AiReply.parse(text);
    if (reply.files.isEmpty) throw QuotaException('Aucun fichier généré. Reformulez votre idée.');
    if (base != null) return overlayOnZip(base.zipBytes!, base.zipPrefix, reply.files);
    final archive = Archive();
    reply.files.forEach((path, body) {
      final bytes = utf8.encode(body);
      archive.addFile(ArchiveFile(path, bytes.length, bytes));
    });
    return Uint8List.fromList(ZipEncoder().encode(archive)!);
  }
}
