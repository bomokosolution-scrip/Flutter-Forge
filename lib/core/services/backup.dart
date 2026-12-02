import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import 'package:pointycastle/export.dart' hide Signature;
import 'signature_store.dart';

/// Sauvegarde chiffrée d'une signature : AES-256-GCM, clé dérivée du mot de passe (PBKDF2-SHA256).
Future<Uint8List> encryptSignature(Signature s, String pass) =>
    compute<List<String>, Uint8List>(_enc, [jsonEncode(s.toJson()), pass]);

/// Renvoie la signature, ou null si le fichier est invalide ou le mot de passe incorrect.
Future<Signature?> decryptSignature(Uint8List file, String pass) async {
  final json = await compute<List<Object>, String?>(_dec, [file, pass]);
  if (json == null) return null;
  try {
    return Signature.fromJson(jsonDecode(json) as Map<String, dynamic>);
  } catch (_) {
    return null;
  }
}

Uint8List _key(String pass, Uint8List salt) {
  final kdf = PBKDF2KeyDerivator(HMac(SHA256Digest(), 64))..init(Pbkdf2Parameters(salt, 100000, 32));
  return kdf.process(Uint8List.fromList(utf8.encode(pass)));
}

GCMBlockCipher _cipher(bool encrypt, Uint8List key, Uint8List iv) =>
    GCMBlockCipher(AESEngine())..init(encrypt, AEADParameters(KeyParameter(key), 128, iv, Uint8List(0)));

Uint8List _enc(List<String> a) {
  final rnd = Random.secure();
  Uint8List rand(int n) => Uint8List.fromList(List.generate(n, (_) => rnd.nextInt(256)));
  final salt = rand(16), iv = rand(12);
  final data = _cipher(true, _key(a[1], salt), iv).process(Uint8List.fromList(utf8.encode(a[0])));
  return Uint8List.fromList(utf8.encode(jsonEncode({
    'app': 'FlutterForge', 'v': 1,
    'salt': base64Encode(salt), 'iv': base64Encode(iv), 'data': base64Encode(data),
  })));
}

String? _dec(List<Object> a) {
  try {
    final m = jsonDecode(utf8.decode(a[0] as Uint8List)) as Map<String, dynamic>;
    final salt = base64Decode(m['salt'] as String);
    final iv = base64Decode(m['iv'] as String);
    final plain = _cipher(false, _key(a[1] as String, salt), iv).process(base64Decode(m['data'] as String));
    return utf8.decode(plain);
  } catch (_) {
    return null;
  }
}
