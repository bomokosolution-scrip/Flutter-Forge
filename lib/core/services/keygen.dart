import 'package:basic_utils/basic_utils.dart';
import 'package:flutter/foundation.dart';
import 'package:pointycastle/export.dart';

class GeneratedKey {
  const GeneratedKey(this.keyPem, this.certPem);
  final String keyPem, certPem;
}

/// Génère une clé RSA 2048 + certificat auto-signé valable 25 ans, hors du thread UI.
Future<GeneratedKey> generateSigningKey({required String commonName}) async {
  final m = await compute(_generate, commonName);
  return GeneratedKey(m['key']!, m['cert']!);
}

Map<String, String> _generate(String cn) {
  final pair = CryptoUtils.generateRSAKeyPair(keySize: 2048);
  final priv = pair.privateKey as RSAPrivateKey;
  final pub = pair.publicKey as RSAPublicKey;
  final csr = X509Utils.generateRsaCsrPem({'CN': cn, 'O': 'FlutterForge', 'C': 'FR'}, priv, pub);
  final cert = X509Utils.generateSelfSignedCertificate(priv, csr, 9125);
  return {'key': CryptoUtils.encodeRSAPrivateKeyToPem(priv), 'cert': cert};
}
