import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart' hide Text;
import 'package:flutterforge/shared/widgets/tr_text.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import '../../core/constants/app_constants.dart';

class AppUpdate {
  AppUpdate(this.version, this.build, this.notes, this.url, this.mandatory, [this.sha = '']);
  final String version, notes, url, sha;
  final int build;
  final bool mandatory;
  factory AppUpdate.fromJson(Map<String, dynamic> j) => AppUpdate(
      (j['version'] ?? '') as String, (j['build'] as num).toInt(), (j['notes'] ?? '') as String, j['url'] as String, (j['mandatory'] as bool?) ?? false, (j['sha'] ?? '') as String);
  bool get isNewer => build > AppTexts.appBuild;
}

Future<void> showUpdateDialog(BuildContext context, AppUpdate u) => showGeneralDialog<void>(
      context: context,
      barrierDismissible: !u.mandatory,
      barrierLabel: 'Mise à jour',
      barrierColor: Colors.black54,
      transitionDuration: const Duration(milliseconds: 380),
      transitionBuilder: (_, a, __, child) => FadeTransition(
          opacity: a, child: ScaleTransition(scale: CurvedAnimation(parent: a, curve: Curves.easeOutBack), child: child)),
      pageBuilder: (_, __, ___) => PopScope(canPop: !u.mandatory, child: Center(child: _UpdateCard(u))),
    );

class _UpdateCard extends StatefulWidget {
  const _UpdateCard(this.u);
  final AppUpdate u;
  @override
  State<_UpdateCard> createState() => _UpdateCardState();
}

class _UpdateCardState extends State<_UpdateCard> {
  double? _p; // null = pas démarré, -1 = indéterminé
  String _status = '';
  bool _busy = false;

  Future<void> _go() async {
    setState(() {
      _busy = true;
      _p = 0;
      _status = 'Téléchargement…';
    });
    try {
      if (!widget.u.url.startsWith('https://')) throw const FormatException('https');
      final dir = (await getExternalStorageDirectory()) ?? await getTemporaryDirectory();
      final path = '${dir.path}/flutterforge_${widget.u.build}.apk';
      await Dio().download(widget.u.url, path, deleteOnError: true, onReceiveProgress: (r, t) {
        if (mounted) setState(() => _p = t > 0 ? r / t : -1);
      });
      if (!mounted) return;
      // Anti-falsification : si le panel fournit l'empreinte SHA-256, l'APK téléchargé doit lui correspondre.
      if (widget.u.sha.isNotEmpty) {
        final digest = await sha256.bind(File(path).openRead()).first;
        if (digest.toString() != widget.u.sha.toLowerCase()) {
          await File(path).delete();
          throw const FormatException('sha');
        }
      }
      setState(() {
        _p = 1;
        _status = 'Installation…';
      });
      await Permission.requestInstallPackages.request();
      await OpenFilex.open(path, type: 'application/vnd.android.package-archive');
      if (mounted) setState(() {
        _busy = false;
        _status = 'Appuyez sur « Installer » dans la fenêtre Android.';
      });
    } catch (e) {
      if (e is FormatException) {
        if (mounted) setState(() {
          _busy = false;
          _p = null;
          _status = 'Fichier de mise à jour invalide (empreinte différente). Installation annulée par sécurité.';
        });
        return;
      }
      final code = e is DioException ? e.response?.statusCode : null;
      if (mounted) setState(() {
        _busy = false;
        _p = null;
        _status = code != null
            ? 'Lien de mise à jour invalide (erreur $code). Le lien doit être un téléchargement direct du fichier .apk.'
            : 'Échec du téléchargement. Vérifiez votre connexion et réessayez.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final u = widget.u;
    return Material(
      color: Colors.transparent,
      child: Container(
        margin: const EdgeInsets.all(24),
        padding: const EdgeInsets.all(22),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(28),
          gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF0B1F4D), Color(0xFF0D47A1)]),
          boxShadow: const [BoxShadow(color: Color(0x88007FFF), blurRadius: 40)],
          border: Border.all(color: const Color(0x55F7D618)),
        ),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Container(
                padding: const EdgeInsets.all(10),
                decoration: const BoxDecoration(shape: BoxShape.circle, gradient: LinearGradient(colors: [Color(0xFFF7D618), Color(0xFFCE1021)])),
                child: const Icon(Icons.system_update, color: Colors.white)),
            const SizedBox(width: 12),
            Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Mise à jour disponible', style: t.titleMedium?.copyWith(color: Colors.white, fontWeight: FontWeight.w800)),
              Text('Version ${u.version} · build ${u.build}', style: t.bodySmall?.copyWith(color: Colors.white70)),
            ])),
          ]),
          if (u.notes.trim().isNotEmpty) ...[
            const SizedBox(height: 14),
            ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 150),
                child: SingleChildScrollView(child: Text(u.notes, style: const TextStyle(color: Colors.white)))),
          ],
          if (_p != null) ...[
            const SizedBox(height: 18),
            ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: TweenAnimationBuilder<double>(
                    tween: Tween(end: (_p ?? 0) < 0 ? 0 : (_p ?? 0)),
                    duration: const Duration(milliseconds: 250),
                    builder: (_, v, __) => LinearProgressIndicator(
                        value: (_p ?? 0) < 0 ? null : v,
                        minHeight: 12,
                        backgroundColor: Colors.white24,
                        valueColor: const AlwaysStoppedAnimation(Color(0xFFF7D618))))),
            const SizedBox(height: 6),
            Text('${_status.isEmpty ? '' : _status}${(_p ?? 0) > 0 && _p! < 1 ? '  ${(_p! * 100).round()} %' : ''}',
                style: const TextStyle(color: Colors.white70, fontSize: 12)),
          ] else if (_status.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(_status, style: const TextStyle(color: Color(0xFFFFB3BA), fontSize: 12)),
          ],
          const SizedBox(height: 18),
          Row(children: [
            if (!u.mandatory && !_busy)
              Expanded(child: TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Plus tard', style: TextStyle(color: Colors.white70)))),
            Expanded(
                flex: 2,
                child: FilledButton(
                    style: FilledButton.styleFrom(backgroundColor: const Color(0xFFF7D618), foregroundColor: Colors.black, padding: const EdgeInsets.symmetric(vertical: 14)),
                    onPressed: _busy ? null : _go,
                    child: Text(_p == 1 ? 'Réinstaller' : 'Mettre à jour', style: const TextStyle(fontWeight: FontWeight.w800)))),
          ]),
          if (u.mandatory)
            const Padding(padding: EdgeInsets.only(top: 8), child: Text('Cette mise à jour est obligatoire.', style: TextStyle(color: Colors.white54, fontSize: 11))),
        ]),
      ),
    );
  }
}
