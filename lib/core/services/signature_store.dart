import 'storage_service.dart';

/// Signature Android de l'utilisateur (keystore + mots de passe), stockée chiffrée sur l'appareil.
class Signature {
  const Signature({
    this.keystoreB64 = '',
    this.keyPem = '',
    this.certPem = '',
    required this.storePass,
    required this.alias,
    required this.keyPass,
  });

  /// Soit un keystore importé (keystoreB64), soit une clé générée sur l'appareil (PEM).
  final String keystoreB64, keyPem, certPem, storePass, alias, keyPass;
  bool get isPem => keyPem.isNotEmpty;

  Map<String, dynamic> toJson() => {
        'ks': keystoreB64, 'keyPem': keyPem, 'certPem': certPem,
        'storePass': storePass, 'alias': alias, 'keyPass': keyPass,
      };

  factory Signature.fromJson(Map<String, dynamic> j) => Signature(
        keystoreB64: (j['ks'] as String?) ?? '',
        keyPem: (j['keyPem'] as String?) ?? '',
        certPem: (j['certPem'] as String?) ?? '',
        storePass: j['storePass'] as String,
        alias: j['alias'] as String,
        keyPass: j['keyPass'] as String,
      );
}

class SignatureStore {
  SignatureStore(this._s);
  final StorageService _s;

  Future<Signature?> load() async {
    final k = await _s.read('sig_ks');
    final a = await _s.read('sig_alias');
    final sp = await _s.read('sig_sp');
    final kp = await _s.read('sig_kp');
    final kPem = await _s.read('sig_key_pem') ?? '';
    final cPem = await _s.read('sig_cert_pem') ?? '';
    final hasKey = (k != null && k.isNotEmpty) || kPem.isNotEmpty;
    if (!hasKey || a == null || a.isEmpty || sp == null || sp.isEmpty) return null;
    return Signature(
        keystoreB64: k ?? '', keyPem: kPem, certPem: cPem, alias: a, storePass: sp,
        keyPass: (kp == null || kp.isEmpty) ? sp : kp);
  }

  Future<void> save(Signature s) async {
    await _s.write('sig_ks', s.keystoreB64);
    await _s.write('sig_key_pem', s.keyPem);
    await _s.write('sig_cert_pem', s.certPem);
    await _s.write('sig_alias', s.alias);
    await _s.write('sig_sp', s.storePass);
    await _s.write('sig_kp', s.keyPass);
  }

  Future<void> clear() async {
    for (final k in ['sig_ks', 'sig_key_pem', 'sig_cert_pem', 'sig_alias', 'sig_sp', 'sig_kp']) {
      await _s.write(k, '');
    }
  }
}
