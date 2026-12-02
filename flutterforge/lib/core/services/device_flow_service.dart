import 'package:dio/dio.dart';
import 'github_service.dart';

class DeviceCode {
  const DeviceCode(this.userCode, this.deviceCode, this.uri, this.interval, this.expiresIn);
  final String userCode, deviceCode, uri;
  final int interval, expiresIn;
}

/// Connexion GitHub « Device Flow » : pas de secret côté app, seulement le Client ID public.
class DeviceFlowService {
  DeviceFlowService(this.clientId);
  final String clientId;
  final _dio = Dio(BaseOptions(
    headers: {'Accept': 'application/json'},
    contentType: Headers.formUrlEncodedContentType,
    connectTimeout: const Duration(seconds: 15),
    receiveTimeout: const Duration(seconds: 20),
  ));

  Future<DeviceCode> start() async {
    try {
      final r = await _dio.post<dynamic>('https://github.com/login/device/code',
          data: {'client_id': clientId, 'scope': 'repo workflow'});
      final d = r.data as Map<String, dynamic>;
      if (d['device_code'] == null) {
        throw GithubException(d['error_description']?.toString() ??
            'Device Flow non activé pour cette application GitHub.');
      }
      return DeviceCode(d['user_code'] as String, d['device_code'] as String,
          (d['verification_uri'] as String?) ?? 'https://github.com/login/device',
          (d['interval'] as int?) ?? 5, (d['expires_in'] as int?) ?? 900);
    } on DioException {
      throw GithubException('Connexion impossible. Vérifiez votre réseau.');
    }
  }

  Future<String> waitForToken(DeviceCode c, {required bool Function() cancelled}) async {
    var interval = c.interval;
    final deadline = DateTime.now().add(Duration(seconds: c.expiresIn));
    while (DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(Duration(seconds: interval));
      if (cancelled()) throw GithubException('Annulé.');
      try {
        final r = await _dio.post<dynamic>('https://github.com/login/oauth/access_token', data: {
          'client_id': clientId,
          'device_code': c.deviceCode,
          'grant_type': 'urn:ietf:params:oauth:grant-type:device_code',
        });
        final d = r.data as Map<String, dynamic>;
        if (d['access_token'] != null) return d['access_token'] as String;
        switch (d['error']) {
          case 'authorization_pending':
            break;
          case 'slow_down':
            interval += 5;
          case 'expired_token':
            throw GithubException('Code expiré. Recommencez.');
          case 'access_denied':
            throw GithubException('Connexion refusée sur GitHub.');
          default:
            throw GithubException(d['error_description']?.toString() ?? 'Erreur de connexion.');
        }
      } on DioException {
        // coupure réseau passagère : on réessaie au prochain cycle
      }
    }
    throw GithubException('Code expiré. Recommencez.');
  }
}
