import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Stockage chiffré (token GitHub + préférences). Le token ne quitte jamais l'appareil
/// sauf vers api.github.com.
class StorageService {
  static const _s = FlutterSecureStorage(
      aOptions: AndroidOptions(encryptedSharedPreferences: true));

  Future<String?> readToken() => _s.read(key: 'gh_token');
  Future<void> saveToken(String t) => _s.write(key: 'gh_token', value: t);
  Future<String?> read(String key) => _s.read(key: key);
  Future<void> write(String key, String value) => _s.write(key: key, value: value);
}
