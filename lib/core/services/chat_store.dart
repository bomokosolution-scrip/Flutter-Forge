import 'dart:convert';
import 'dart:io';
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

  Future<List<ChatMsg>> load(String fullName) async {
    try {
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
