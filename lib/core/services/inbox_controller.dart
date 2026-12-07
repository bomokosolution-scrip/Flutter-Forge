import 'dart:async';
import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../constants/notif_channels.dart';
import 'billing_service.dart';
import 'notification_service.dart';
import 'push_service.dart';
import 'storage_service.dart';

class InboxItem {
  InboxItem(this.id, this.title, this.body, this.at, {this.read = false});
  final String id, title, body;
  final int at;
  bool read;
  Map<String, dynamic> toJson() => {'id': id, 't': title, 'b': body, 'a': at, 'r': read};
  factory InboxItem.fromJson(Map<String, dynamic> j) =>
      InboxItem(j['id'] as String, j['t'] as String, j['b'] as String, (j['a'] as num).toInt(), read: (j['r'] as bool?) ?? false);
}

/// Boîte de réception : interroge le serveur toutes les 3 min (app ouverte), notifie les nouveaux messages.
class InboxController extends StateNotifier<List<InboxItem>> {
  InboxController(this._billing, this._storage, this._notif) : super([]);
  final BillingService _billing;
  final StorageService _storage;
  final NotificationService _notif;
  Timer? _timer;
  bool _loaded = false, _firstEver = false;

  int get unread => state.where((e) => !e.read).length;

  Future<void> _load() async {
    if (_loaded) return;
    _loaded = true;
    final raw = await _storage.read('inbox_items');
    _firstEver = raw == null;
    if (raw != null) {
      try {
        state = (jsonDecode(raw) as List).map((e) => InboxItem.fromJson(e as Map<String, dynamic>)).toList();
      } catch (_) {}
    }
  }

  Future<void> _save() => _storage.write('inbox_items', jsonEncode(state.take(60).map((e) => e.toJson()).toList()));

  void start() {
    if (!BillingService.enabled) return;
    _timer?.cancel();
    poll();
    _timer = Timer.periodic(const Duration(minutes: 3), (_) => poll());
  }

  void stop() => _timer?.cancel();

  Future<void> poll() async {
    try {
      await _load();
      final remote = await _billing.inbox();
      final known = state.map((e) => e.id).toSet();
      final fresh = remote.where((m) => !known.contains(m['id'])).toList();
      if (fresh.isEmpty) return;
      final items = fresh
          .map((m) => InboxItem(m['id'] as String, (m['title'] ?? '') as String, (m['body'] ?? '') as String,
              (m['at'] as num?)?.toInt() ?? DateTime.now().millisecondsSinceEpoch,
              read: _firstEver)) // premier lancement : l'historique existant n'est pas « nouveau »
          .toList();
      state = [...items, ...state]..sort((a, b) => b.at.compareTo(a.at));
      if (!_firstEver && !PushService.enabled) {
        for (final i in items.take(3)) {
          await _notif.show(NotifChannel.info, i.id.hashCode & 0x7fffffff, i.title, i.body);
        }
      }
      _firstEver = false;
      await _save();
    } catch (_) {}
  }

  Future<void> markAllRead() async {
    state = [for (final e in state) InboxItem(e.id, e.title, e.body, e.at, read: true)];
    await _save();
  }

  Future<void> clear() async {
    state = [];
    await _save();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}
