import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

class ChatMsg {
  ChatMsg(this.role, this.text, {DateTime? at, this.applied = false}) : at = at ?? DateTime.now();
  final String role; // 'user' | 'assistant'
  String text;
  final DateTime at;
  bool applied;

  Map<String, dynamic> toJson() => {'r': role, 't': text, 'a': at.toIso8601String(), 'ok': applied};
  factory ChatMsg.fromJson(Map<String, dynamic> j) => ChatMsg(j['r'] as String, j['t'] as String,
      at: DateTime.tryParse((j['a'] as String?) ?? ''), applied: (j['ok'] as bool?) ?? false);
}

/// Historique des conversations, un fichier par dépôt, stocké sur l'appareil.
class ChatStore {
  Future<File> _file(String fullName) async {
    final dir = await getApplicationDocumentsDirectory();
    return File(p.join(dir.path, 'chat_${fullName.replaceAll('/', '__')}.json'));
  }

  static const _web = FlutterSecureStorage();
  String _k(String n) => 'chat_${n.replaceAll('/', '__')}';

  Future<List<ChatMsg>> load(String fullName) async {
    try {
      if (kIsWeb) {
        final raw = await _web.read(key: _k(fullName));
        if (raw == null) return [];
        return (jsonDecode(raw) as List).map((e) => ChatMsg.fromJson(e as Map<String, dynamic>)).toList();
      }
      final f = await _file(fullName);
      if (!await f.exists()) return [];
      return (jsonDecode(await f.readAsString()) as List)
          .map((e) => ChatMsg.fromJson(e as Map<String, dynamic>))
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> save(String fullName, List<ChatMsg> msgs) async {
    try {
      final keep = msgs.length > 200 ? msgs.sublist(msgs.length - 200) : msgs;
      if (kIsWeb) {
        await _web.write(key: _k(fullName), value: jsonEncode(keep.map((m) => m.toJson()).toList()));
        return;
      }
      await (await _file(fullName)).writeAsString(jsonEncode(keep.map((m) => m.toJson()).toList()));
    } catch (_) {}
  }

  Future<void> clear(String fullName) async {
    try {
      final f = await _file(fullName);
      if (await f.exists()) await f.delete();
    } catch (_) {}
  }
}
