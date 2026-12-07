import 'dart:convert';
import 'dart:math';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart' hide Text;
import 'package:flutterforge/shared/widgets/tr_text.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:permission_handler/permission_handler.dart';
import '../../core/constants/app_constants.dart';
import '../../core/constants/l10n.dart';
import '../../core/providers.dart';
import '../../core/services/github_service.dart';
import '../../shared/widgets/animated_card.dart';
import '../../core/services/backup.dart';
import '../../core/services/keygen.dart';
import '../../core/services/signature_store.dart';
import '../../shared/widgets/contact_button.dart';
import '../../shared/widgets/forge_button.dart';
import '../auth/device_login_sheet.dart';
import 'settings_controller.dart';

class SettingsPage extends ConsumerWidget {
  const SettingsPage({super.key});

  Future<void> _editToken(BuildContext context, WidgetRef ref) async {
    final c = TextEditingController();
    var busy = false;
    String? err;
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          title: const Text('Modifier le token'),
          content: TextField(
            controller: c,
            obscureText: true,
            autocorrect: false,
            decoration: InputDecoration(labelText: 'Nouveau token GitHub', errorText: err),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Annuler')),
            FilledButton(
              onPressed: busy
                  ? null
                  : () async {
                      set(() {
                        busy = true;
                        err = null;
                      });
                      try {
                        final token = c.text.trim();
                        final login = await ref.read(githubProvider).verifyToken(token);
                        await ref.read(authProvider).signedIn(token, login);
                        if (ctx.mounted) Navigator.pop(ctx);
                      } on GithubException catch (e) {
                        set(() {
                          busy = false;
                          err = e.message;
                        });
                      }
                    },
              child: const Text('Enregistrer'),
            ),
          ],
        ),
      ),
    );
    c.dispose();
  }

  Future<void> _importKeystore(BuildContext context, WidgetRef ref) async {
    final r = await FilePicker.platform.pickFiles(type: FileType.any, withData: true);
    final bytes = r?.files.single.bytes;
    if (bytes == null || !context.mounted) return;
    // Un vrai keystore commence par 0xFEEDFEED (JKS) ou 0x30 (PKCS12).
    final isJks = bytes.length > 4 && bytes[0] == 0xFE && bytes[1] == 0xED && bytes[2] == 0xFE && bytes[3] == 0xED;
    final isP12 = bytes.isNotEmpty && bytes[0] == 0x30;
    if (!isJks && !isP12) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(bytes.isNotEmpty && bytes[0] == 0x7B
              ? 'Ce fichier est une sauvegarde FlutterForge, pas un keystore. Utilisez « Restaurer une sauvegarde ».'
              : 'Fichier invalide : un keystore .jks ou .p12 est attendu.')));
      return;
    }
    final alias = TextEditingController();
    final storePass = TextEditingController();
    final keyPass = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Ma signature'),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(controller: alias, autocorrect: false, decoration: const InputDecoration(labelText: 'Alias de la clé')),
            const SizedBox(height: 8),
            TextField(controller: storePass, obscureText: true, decoration: const InputDecoration(labelText: 'Mot de passe du keystore')),
            const SizedBox(height: 8),
            TextField(controller: keyPass, obscureText: true, decoration: const InputDecoration(labelText: 'Mot de passe de la clé (optionnel)')),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annuler')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Enregistrer')),
        ],
      ),
    );
    if (ok == true && alias.text.trim().isNotEmpty && storePass.text.isNotEmpty) {
      await ref.read(signatureStoreProvider).save(Signature(
          keystoreB64: base64Encode(bytes),
          alias: alias.text.trim(),
          storePass: storePass.text,
          keyPass: keyPass.text));
      ref.invalidate(signatureProvider);
    }
    alias.dispose();
    storePass.dispose();
    keyPass.dispose();
  }

  Future<void> _generateSignature(BuildContext context, WidgetRef ref) async {
    final alias = TextEditingController(text: 'upload');
    final cn = TextEditingController(text: 'FlutterForge');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Générer ma signature'),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Text('Une clé RSA 2048 valable 25 ans est créée sur votre téléphone. '
                'Elle ne sort de l\'appareil que chiffrée, vers les dépôts que vous signez. '
                'Attention : si vous perdez ce téléphone, la clé est perdue.'),
            const SizedBox(height: 12),
            TextField(controller: alias, autocorrect: false, decoration: const InputDecoration(labelText: 'Alias')),
            const SizedBox(height: 8),
            TextField(controller: cn, decoration: const InputDecoration(labelText: 'Nom du signataire')),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annuler')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Générer')),
        ],
      ),
    );
    final a = alias.text.trim().isEmpty ? 'upload' : alias.text.trim();
    final name = cn.text.trim().isEmpty ? 'FlutterForge' : cn.text.trim();
    alias.dispose();
    cn.dispose();
    if (ok != true || !context.mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const AlertDialog(
        content: Row(children: [
          CircularProgressIndicator(),
          SizedBox(width: 16),
          Expanded(child: Text('Génération en cours (jusqu\'à 30 s)…')),
        ]),
      ),
    );
    try {
      final k = await generateSigningKey(commonName: name);
      const chars = 'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789';
      final rnd = Random.secure();
      final pw = List.generate(24, (_) => chars[rnd.nextInt(chars.length)]).join();
      await ref.read(signatureStoreProvider).save(
          Signature(keyPem: k.keyPem, certPem: k.certPem, alias: a, storePass: pw, keyPass: pw));
      ref.invalidate(signatureProvider);
      messenger.showSnackBar(const SnackBar(content: Text('Signature créée ✅')));
    } catch (_) {
      messenger.showSnackBar(const SnackBar(content: Text('Génération impossible.')));
    } finally {
      if (context.mounted) Navigator.of(context, rootNavigator: true).pop();
    }
  }

  Future<String?> _askPass(BuildContext context, String title, {bool confirm = false}) async {
    final a = TextEditingController();
    final b = TextEditingController();
    String? err;
    final r = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          title: Text(title),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(
                controller: a,
                obscureText: true,
                decoration: InputDecoration(labelText: 'Mot de passe', errorText: confirm ? null : err)),
            if (confirm) ...[
              const SizedBox(height: 8),
              TextField(
                  controller: b,
                  obscureText: true,
                  decoration: InputDecoration(labelText: 'Confirmer', errorText: err)),
            ],
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Annuler')),
            FilledButton(
              onPressed: () {
                if (a.text.length < 6) {
                  set(() => err = '6 caractères minimum');
                } else if (confirm && a.text != b.text) {
                  set(() => err = 'Les mots de passe diffèrent');
                } else {
                  Navigator.pop(ctx, a.text);
                }
              },
              child: const Text('OK'),
            ),
          ],
        ),
      ),
    );
    a.dispose();
    b.dispose();
    return r;
  }

  Future<void> _backupSignature(BuildContext context, WidgetRef ref) async {
    final sig = await ref.read(signatureStoreProvider).load();
    if (sig == null || !context.mounted) return;
    final pass = await _askPass(context, 'Mot de passe de la sauvegarde', confirm: true);
    if (pass == null || !context.mounted) return;
    final m = ScaffoldMessenger.of(context);
    try {
      final bytes = await encryptSignature(sig, pass);
      final path = await FilePicker.platform.saveFile(
          dialogTitle: 'Enregistrer la sauvegarde',
          fileName: 'flutterforge-signature-${sig.alias}.ffsig',
          bytes: bytes);
      m.showSnackBar(SnackBar(
          content: Text(path == null
              ? 'Sauvegarde annulée.'
              : 'Sauvegarde enregistrée ✅ Gardez le fichier ET le mot de passe en lieu sûr.')));
    } catch (_) {
      m.showSnackBar(const SnackBar(content: Text('Sauvegarde impossible.')));
    }
  }

  Future<void> _restoreSignature(BuildContext context, WidgetRef ref) async {
    final r = await FilePicker.platform.pickFiles(type: FileType.any, withData: true);
    final bytes = r?.files.single.bytes;
    if (bytes == null || !context.mounted) return;
    final pass = await _askPass(context, 'Mot de passe de la sauvegarde');
    if (pass == null || !context.mounted) return;
    final m = ScaffoldMessenger.of(context);
    final sig = await decryptSignature(bytes, pass);
    if (sig == null) {
      m.showSnackBar(const SnackBar(content: Text('Fichier ou mot de passe incorrect.')));
      return;
    }
    await ref.read(signatureStoreProvider).save(sig);
    ref.invalidate(signatureProvider);
    m.showSnackBar(const SnackBar(content: Text('Signature restaurée ✅')));
  }

  Future<void> _deleteSignature(BuildContext context, WidgetRef ref) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Supprimer la signature ?'),
        content: const Text('Sans sauvegarde, elle sera définitivement perdue et vos prochaines versions ne pourront plus être signées pareil.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annuler')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Supprimer')),
        ],
      ),
    );
    if (ok != true) return;
    await ref.read(signatureStoreProvider).clear();
    ref.invalidate(signatureProvider);
  }

  Future<void> _toggleNotif(WidgetRef ref, bool v) async {
    final ctrl = ref.read(settingsProvider.notifier);
    if (!v) return ctrl.setNotifications(false);
    final ok = await ref.read(notificationProvider).requestPermission();
    if (!ok) {
      await openAppSettings(); // permission refusée : l'utilisateur l'active dans les réglages
      return;
    }
    await ctrl.setNotifications(true);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(settingsProvider);
    final t = ref.watch(stringsProvider);
    final tt = Theme.of(context).textTheme;
    final token = ref.watch(tokenProvider).valueOrNull;
    // Token masqué : seuls les 4 premiers caractères (préfixe) sont affichés.
    final masked = (token == null || token.isEmpty)
        ? 'Non défini'
        : '${token.substring(0, token.length < 4 ? token.length : 4)}••••••••••••';
    final login = ref.watch(loginProvider).valueOrNull;
    return ListView(padding: const EdgeInsets.all(16), children: [
      AnimatedCard(
        child: Row(children: [
          const Icon(Icons.account_circle_outlined, color: AppColors.accent, size: 32),
          const SizedBox(width: 12),
          Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Compte GitHub', style: tt.titleSmall),
            Text(login == null ? 'Non connecté' : '@$login', style: tt.bodyMedium, overflow: TextOverflow.ellipsis),
          ])),
        ]),
      ),
      AnimatedCard(
        child: Row(children: [
          const Icon(Icons.vpn_key_outlined, color: AppColors.accent),
          const SizedBox(width: 12),
          Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(t.get('token'), style: tt.titleSmall),
            Text(masked, style: tt.bodyMedium),
          ])),
          IconButton(icon: const Icon(Icons.edit_outlined), onPressed: () => _editToken(context, ref)),
        ]),
      ),
      AnimatedCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(t.get('theme'), style: tt.titleSmall),
          const SizedBox(height: 8),
          SegmentedButton<ThemeMode>(
            showSelectedIcon: false,
            style: const ButtonStyle(
                visualDensity: VisualDensity.compact,
                padding: WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 6))),
            segments: const [
              ButtonSegment(value: ThemeMode.light, label: FittedBox(fit: BoxFit.scaleDown, child: Text('Clair'))),
              ButtonSegment(value: ThemeMode.dark, label: FittedBox(fit: BoxFit.scaleDown, child: Text('Sombre'))),
              ButtonSegment(value: ThemeMode.system, label: FittedBox(fit: BoxFit.scaleDown, child: Text('Auto'))),
            ],
            selected: {s.themeMode},
            onSelectionChanged: (v) => ref.read(settingsProvider.notifier).setTheme(v.first),
          ),
          const SizedBox(height: 16),
          Text(t.get('language'), style: tt.titleSmall),
          const SizedBox(height: 8),
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'fr', label: Text('Français')),
              ButtonSegment(value: 'en', label: Text('English')),
            ],
            selected: {s.lang},
            onSelectionChanged: (v) => ref.read(settingsProvider.notifier).setLang(v.first),
          ),
        ]),
      ),
      AnimatedCard(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: SwitchListTile(
          title: Text(t.get('notifications')),
          subtitle: const Text('Build Status · GitHub Sync · Info'),
          value: s.notifications,
          onChanged: (v) => _toggleNotif(ref, v),
        ),
      ),
      if (AppTexts.githubClientId.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: ForgeButton(
              label: 'Se reconnecter avec GitHub',
              icon: Icons.login,
              tonal: true,
              onPressed: () => showDeviceLogin(context)),
        ),
      Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: ForgeButton(
            label: 'Se déconnecter',
            icon: Icons.logout,
            tonal: true,
            onPressed: () async {
              final ok = await showDialog<bool>(
                context: context,
                builder: (ctx) => AlertDialog(
                  title: const Text('Se déconnecter ?'),
                  content: const Text('Le token GitHub sera supprimé de cet appareil. Vos projets restent sur GitHub.'),
                  actions: [
                    TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annuler')),
                    FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Se déconnecter')),
                  ],
                ),
              );
              if (ok != true) return;
              await ref.read(authProvider).signOut();
              if (context.mounted) context.go('/onboarding');
            }),
      ),
      AnimatedCard(
        child: Row(children: [
          const Icon(Icons.draw_outlined, color: AppColors.accent),
          const SizedBox(width: 12),
          Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Ma signature (keystore)', style: tt.titleSmall),
            Text(ref.watch(signatureProvider).valueOrNull == null
                    ? 'Aucune — générez-en une ou importez un .jks'
                    : 'Alias : ${ref.watch(signatureProvider).valueOrNull!.alias}',
                style: tt.bodyMedium),
          ])),
          if (ref.watch(signatureProvider).valueOrNull != null) ...[
            IconButton(
                tooltip: 'Sauvegarder',
                icon: const Icon(Icons.save_alt),
                onPressed: () => _backupSignature(context, ref)),
            IconButton(
                tooltip: 'Supprimer',
                icon: const Icon(Icons.delete_outline),
                onPressed: () => _deleteSignature(context, ref)),
          ] else
            PopupMenuButton<String>(
              icon: const Icon(Icons.add_circle_outline),
              onSelected: (v) {
                switch (v) {
                  case 'gen':
                    _generateSignature(context, ref);
                  case 'imp':
                    _importKeystore(context, ref);
                  case 'res':
                    _restoreSignature(context, ref);
                }
              },
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'gen', child: Text('Générer une signature')),
                PopupMenuItem(value: 'imp', child: Text('Importer un keystore (.jks)')),
                PopupMenuItem(value: 'res', child: Text('Restaurer une sauvegarde')),
              ],
            ),
        ]),
      ),
      if (AppTexts.billingUrl.isNotEmpty)
        AnimatedCard(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          onTap: () => context.push('/premium'),
          child: const ListTile(
            leading: Icon(Icons.workspace_premium, color: Color(0xFFFFB300)),
            title: Text('Abonnement'),
            subtitle: Text('Plans Pro et Pro Max'),
            trailing: Icon(Icons.chevron_right),
          ),
        ),
      AnimatedCard(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        onTap: () => context.push('/about'),
        child: ListTile(
          leading: const Icon(Icons.info_outline),
          title: Text(t.get('about')),
          subtitle: Text('${t.get('version')} ${AppTexts.version} · ${AppTexts.developer}'),
          trailing: const Icon(Icons.chevron_right),
        ),
      ),
      const SizedBox(height: 8),
      const Center(child: ContactButton()),
    ]);
  }
}
