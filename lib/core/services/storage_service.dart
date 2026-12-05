import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Stockage chiffré (token GitHub + préférences). Le token ne quitte jamais l'appareil
/// sauf vers api.github.com. Toute erreur de lecture/écriture est absorbée
/// (ex. clé Keystore invalide après réinstallation) pour ne jamais bloquer l'app.
class StorageService {
  static const _s = FlutterSecureStorage(
      aOptions: AndroidOptions(encryptedSharedPreferences: true));

  Future<String?> read(String key) async {
    try {
      return await _s.read(key: key);
    } catch (_) {
      try {
        await _s.deleteAll();
      } catch (_) {}
      return null;
    }
  }

  Future<void> write(String key, String value) async {
    try {
      await _s.write(key: key, value: value);
    } catch (_) {}
  }

  Future<void> delete(String key) async {
    try {
      await _s.delete(key: key);
    } catch (_) {}
  }

  Future<String?> readToken() => read('gh_token');
  Future<void> saveToken(String t) => write('gh_token', t);
}
