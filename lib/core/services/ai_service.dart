import 'dart:convert';
import 'dart:io';
import 'package:archive/archive.dart';
import 'package:dio/dio.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import '../constants/app_constants.dart';
import 'billing_service.dart';
import 'storage_service.dart';

/// Génère un projet Flutter via Claude (le serveur détient la clé Anthropic) et le renvoie sous forme de ZIP.
class AiService {
  AiService(this._storage);
  final StorageService _storage;

  Future<String> generateZip(String name, String idea, void Function(String status, int files) onProgress) async {
    final dio = Dio(BaseOptions(
        baseUrl: AppTexts.billingUrl,
        connectTimeout: const Duration(seconds: 15),
        receiveTimeout: Duration.zero,
        validateStatus: (s) => s != null && s < 500));
    final Response<ResponseBody> r;
    try {
      r = await dio.post<ResponseBody>('/v1/ai/generate',
          data: {'name': name, 'idea': idea},
          options: Options(
              responseType: ResponseType.stream,
              headers: {'Authorization': 'Bearer ${await _storage.readToken() ?? ''}'}));
    } on DioException catch (e) {
      throw QuotaException('Connexion impossible (${e.type.name}). Vérifiez votre réseau.');
    }
    if (r.statusCode == 402) {
      throw QuotaException('Limite de générations IA atteinte pour aujourd\'hui. Passez à un plan supérieur ou revenez demain.');
    }
    if (r.statusCode != 200) throw QuotaException('Service IA indisponible (${r.statusCode}). Réessayez plus tard.');

    final claude = r.headers.value('x-ai-provider') == 'claude';
    final buf = StringBuffer();
    var pending = '', files = 0;
    try {
      await for (final chunk in r.data!.stream.cast<List<int>>().transform(utf8.decoder)) {
        pending += chunk;
        int i;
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
            if (claude) {
              if (d['type'] == 'content_block_delta') txt = (d['delta'] as Map?)?['text'] as String?;
            } else {
              final parts = ((d['candidates'] as List?)?.firstOrNull as Map?)?['content']?['parts'] as List?;
              txt = parts?.map((x) => (x as Map)['text'] ?? '').join();
            }
            if (txt != null && txt.isNotEmpty) buf.write(txt);
          } on QuotaException {
            rethrow;
          } catch (_) {}
        }
        final n = RegExp(r'^=== FILE: ', multiLine: true).allMatches(buf.toString()).length;
        if (n != files) {
          files = n;
          onProgress('Écriture du fichier $files…', files);
        }
      }
    } on DioException catch (e) {
      throw QuotaException('Connexion interrompue (${e.type.name}). Réessayez.');
    }
    final text = buf.toString();
    if (text.contains('=== ERROR ===')) throw QuotaException('La génération a été interrompue. Réessayez.');

    final parts = RegExp(r'^=== FILE: (.+?) ===[ \t]*\r?\n', multiLine: true).allMatches(text).toList();
    if (parts.isEmpty) throw QuotaException('Aucun fichier généré. Reformulez votre idée.');
    final archive = Archive();
    for (var i = 0; i < parts.length; i++) {
      final path = parts[i].group(1)!.trim();
      if (path.startsWith('/') || path.contains('..')) continue;
      final end = i + 1 < parts.length ? parts[i + 1].start : text.length;
      var body = text.substring(parts[i].end, end).trimRight();
      body = body.replaceAll(RegExp(r'^```\w*\n'), '').replaceAll(RegExp(r'\n```$'), '');
      final bytes = utf8.encode('$body\n');
      archive.addFile(ArchiveFile(path, bytes.length, bytes));
    }
    if (archive.isEmpty) throw QuotaException('Projet généré invalide. Réessayez.');
    final dir = await getTemporaryDirectory();
    final slug = name.trim().isEmpty ? 'projet' : name.trim().replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
    final out = File(p.join(dir.path, '${slug}_${DateTime.now().millisecondsSinceEpoch}.zip'));
    await out.writeAsBytes(ZipEncoder().encode(archive)!);
    return out.path;
  }
}
