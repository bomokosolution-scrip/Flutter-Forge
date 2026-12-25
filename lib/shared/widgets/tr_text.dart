import 'package:flutter/material.dart' hide Text;
import 'package:flutter/material.dart' as m show Text;

/// Remplace `Text` partout : traduit automatiquement le texte français en anglais
/// quand la langue de l'application est « en ». Le changement est immédiat.
class Text extends StatelessWidget {
  const Text(this.data,
      {super.key, this.style, this.textAlign, this.maxLines, this.overflow, this.softWrap, this.textScaler, this.semanticsLabel, this.strutStyle});
  final String data;
  final TextStyle? style;
  final TextAlign? textAlign;
  final int? maxLines;
  final TextOverflow? overflow;
  final bool? softWrap;
  final TextScaler? textScaler;
  final String? semanticsLabel;
  final StrutStyle? strutStyle;

  @override
  Widget build(BuildContext context) {
    final en = Localizations.localeOf(context).languageCode == 'en';
    return m.Text(en ? trEn(data) : data,
        style: style,
        textAlign: textAlign,
        maxLines: maxLines,
        overflow: overflow,
        softWrap: softWrap,
        textScaler: textScaler,
        semanticsLabel: semanticsLabel,
        strutStyle: strutStyle);
  }
}

/// Traduit une chaîne pour les endroits qui n'utilisent pas `Text` (hintText, etc.).
String tr(BuildContext c, String s) => Localizations.localeOf(c).languageCode == 'en' ? trEn(s) : s;

class _Rule {
  const _Rule(this.re, this.f);
  final RegExp re;
  final String Function(RegExpMatch) f;
}

String trEn(String s) {
  final e = _en[s];
  if (e != null) return e;
  for (final r in _rules) {
    final mt = r.re.firstMatch(s);
    if (mt != null) return r.f(mt);
  }
  return s;
}

final _rules = <_Rule>[
  _Rule(RegExp(r'^Votre plan : (.+)$'), (m) => 'Your plan: ${m[1]}'),
  _Rule(RegExp(r'^Plan (.+)$'), (m) => 'Plan ${m[1]}'),
  _Rule(RegExp(r'^Expire dans (\d+) jour\(s\)$'), (m) => 'Expires in ${m[1]} day(s)'),
  _Rule(RegExp(r'^Dépôt actif : (.+)$'), (m) => 'Active repo: ${m[1]}'),
  _Rule(RegExp(r'^Aucun build sur (.+)$'), (m) => 'No builds on ${m[1]}'),
  _Rule(RegExp(r'^Voir tout \((\d+)\)$'), (m) => 'See all (${m[1]})'),
  _Rule(RegExp(r'^Choisir (.+)$'), (m) => 'Choose ${m[1]}'),
  _Rule(RegExp(r'^par (.+)$'), (m) => 'by ${m[1]}'),
  _Rule(RegExp(r'^Développé par (.+)$'), (m) => 'Developed by ${m[1]}'),
  _Rule(RegExp(r'^Projet envoyé vers (.+)$'), (m) => 'Project sent to ${m[1]}'),
  _Rule(RegExp(r'^… et (\d+) autres$'), (m) => '… and ${m[1]} more'),
  _Rule(RegExp(r'^(\d+) fichiers · (.+)$'), (m) => '${m[1]} files · ${m[2]}'),
  _Rule(RegExp(r'^Version (.+) · build (\d+)$'), (m) => 'Version ${m[1]} · build ${m[2]}'),
  _Rule(RegExp(r'^💳 ≈ (\d+) min facturables$'), (m) => '💳 ≈ ${m[1]} billable min'),
  _Rule(RegExp(r'^(\d+) publics · (\d+) privés$'), (m) => '${m[1]} public · ${m[2]} private'),
];

const _en = <String, String>{
  'Photo': 'Photo',
  'ZIP / fichier': 'ZIP / file',
  'Fichier ou ZIP': 'File or ZIP',
  'Android natif': 'Native Android',
  'Que faut-il faire ? (modifier, corriger, ajouter…)': 'What should be done? (edit, fix, add…)',
  'Impossible de lire ce fichier.': 'Unable to read this file.',
  'Voir les fichiers joints.': 'See the attached files.',
  '🤖 Projet Android natif (Gradle) détecté : il sera compilé avec Gradle.': '🤖 Native Android (Gradle) project detected: it will be built with Gradle.',
  'Celui du ZIP': "The ZIP's", 'Celui de FlutterForge': "FlutterForge's",
  '✅ Le workflow du ZIP gère déjà les options de build.': '✅ The ZIP workflow already supports the build options.',
  "⚠️ Le workflow du ZIP n'a pas les options debug/release ni la signature.": '⚠️ The ZIP workflow has no debug/release or signing options.',
  "Recommandé : debug/release et signature depuis l'app. Remplace les workflows du ZIP.": 'Recommended: debug/release and signing from the app. Replaces the ZIP workflows.',
  "Votre workflow est conservé tel quel. Les options debug et signature ne s'appliqueront pas.": 'Your workflow is kept as is. Debug and signing options will not apply.',
  'Renouveler (+30 jours)': 'Renew (+30 days)',
  'Accueil': 'Home', 'Projets': 'Projects', 'Paramètres': 'Settings',
  'Build ton app Flutter depuis ton téléphone.': 'Build your Flutter app from your phone.',
  "Créer avec l'IA": 'Create with AI',
  "Décrivez votre idée, l'IA génère le projet.": 'Describe your idea, the AI generates the project.',
  'Abonnement': 'Subscription', 'Ajouter le workflow de build APK': 'Add the APK build workflow',
  'Alias de la clé': 'Key alias', 'Alias': 'Alias', 'Annuler': 'Cancel', 'Aperçu des fichiers': 'File preview',
  'Appliquer et rebuild': 'Apply and rebuild', 'Appliquer': 'Apply', 'Assistant IA': 'AI assistant',
  'Aucun build pour le moment': 'No builds yet', 'Aucun build': 'No builds', 'Aucun dépôt trouvé': 'No repository found',
  'Aucun dépôt. Créez-en un ci-dessus.': 'No repository. Create one above.', 'Aucun message pour le moment.': 'No messages yet.',
  'Cette mise à jour est obligatoire.': 'This update is mandatory.', 'Chargement impossible': 'Unable to load',
  'Choisir comme dépôt actif': 'Set as active repo', 'Choisissez le ZIP de votre projet Flutter.': 'Choose your Flutter project ZIP.',
  'Clair': 'Light', 'Sombre': 'Dark', 'Compte GitHub': 'GitHub account',
  'Confirmation du paiement en cours…': 'Confirming payment…', 'Confirmer': 'Confirm',
  'Connectez GitHub': 'Connect GitHub', 'Connexion à GitHub': 'Connecting to GitHub', 'Copier': 'Copy',
  'Crée .github/workflows/build.yml': 'Creates .github/workflows/build.yml', 'Créer un dépôt': 'Create a repository',
  'Créer un token GitHub': 'Create a GitHub token', 'Créer un token sur GitHub': 'Create a token on GitHub', 'Créer': 'Create',
  'Créez un dépôt, importez un ZIP, compilez et récupérez votre APK.': 'Create a repo, import a ZIP, build and get your APK.',
  'Derniers builds': 'Latest builds', 'Décrivez votre application': 'Describe your app',
  'Dépôt actif': 'Active repo', 'Dépôt de destination': 'Destination repository', 'Dépôt privé': 'Private repo',
  'Public : code visible de tous, builds gratuits.': 'Public: code visible to all, free builds.',
  'Privé : code caché, builds comptés sur votre quota GitHub.': 'Private: hidden code, builds count against your GitHub quota.',
  'Enregistrer': 'Save', 'Envoyer vers GitHub': 'Send to GitHub', 'Fichier ou mot de passe incorrect.': 'Wrong file or password.',
  'Français': 'French', 'Génération impossible.': 'Generation failed.', 'Générer le projet': 'Generate project',
  'Générer ma signature': 'Generate my signature', 'Générer une signature': 'Generate a signature', 'Générer': 'Generate',
  'Icône envoyée ✅ Lancez un Rebuild.': 'Icon sent ✅ Start a Rebuild.', 'Image illisible. Choisissez un PNG ou JPG.': 'Unreadable image. Choose a PNG or JPG.',
  'Import du projet': 'Project import', 'Importer un keystore (.jks)': 'Import a keystore (.jks)', 'Importer un projet': 'Import a project',
  'Impossible de charger votre abonnement. Tirez pour réessayer.': 'Unable to load your subscription. Pull to retry.',
  'Lancer le build': 'Start build', 'Le dernier build a échoué': 'The last build failed',
  'Le fichier .github/workflows/build.yml sera remplacé par le modèle FlutterForge (Debug/Release + signature).': 'The file .github/workflows/build.yml will be replaced by the FlutterForge template (Debug/Release + signing).',
  'Le token GitHub sera supprimé de cet appareil. Vos projets restent sur GitHub.': 'The GitHub token will be removed from this device. Your projects stay on GitHub.',
  'Ma signature (keystore)': 'My signature (keystore)', 'Ma signature': 'My signature', 'Messages': 'Messages',
  'Mettre à jour le workflow ?': 'Update the workflow?', 'Mettre à jour le workflow de build': 'Update the build workflow',
  'Mettre à jour': 'Update', 'Mise à jour disponible': 'Update available', 'Modifications envoyées ✅': 'Changes sent ✅',
  'Modifier le token': 'Change token', 'Mot de passe de la clé (optionnel)': 'Key password (optional)',
  'Mot de passe du keystore': 'Keystore password', 'Mot de passe': 'Password', 'Nom (A → Z)': 'Name (A → Z)',
  'Nom du dépôt': 'Repository name', 'Nom du signataire': 'Signer name', 'Nouveau token GitHub': 'New GitHub token',
  'Options de build': 'Build options', 'Ouvrir GitHub': 'Open GitHub',
  'Paiement sécurisé par Mobile Money via AffriSend. Abonnement 30 jours, sans renouvellement automatique.': 'Secure Mobile Money payment via AffriSend. 30-day subscription, no automatic renewal.',
  'Plans Pro et Pro Max': 'Pro and Pro Max plans', 'Plus récents': 'Most recent', 'Plus tard': 'Later',
  'Rechercher un dépôt': 'Search a repository', 'Remplacer tout le projet': 'Replace the whole project',
  'Restaurer une sauvegarde': 'Restore a backup', 'Réessayer': 'Retry',
  'Sans sauvegarde, elle sera définitivement perdue et vos prochaines versions ne pourront plus être signées pareil.': 'Without a backup it will be lost forever and your next versions cannot be signed the same way.',
  'Sauvegarde impossible.': 'Backup failed.', 'Sauvegarder': 'Back up', 'Se connecter avec GitHub': 'Sign in with GitHub',
  'Se déconnecter ?': 'Log out?', 'Se déconnecter': 'Log out', 'Se reconnecter avec GitHub': 'Sign in again with GitHub',
  'Signature créée ✅': 'Signature created ✅', 'Signature restaurée ✅': 'Signature restored ✅', 'Signer avec ma signature': 'Sign with my signature',
  'Supprime du dépôt les fichiers absents du ZIP. Sinon, seuls les fichiers du ZIP sont ajoutés ou remplacés.': 'Deletes repo files missing from the ZIP. Otherwise only the ZIP files are added or replaced.',
  'Supprimer la signature ?': 'Delete the signature?', 'Supprimer': 'Delete', 'Sélectionner un ZIP': 'Select a ZIP',
  'Token (scopes : repo + workflow). Stocké chiffré sur votre appareil.': 'Token (scopes: repo + workflow). Stored encrypted on your device.',
  'Tous': 'All', 'Tout lire': 'Mark all read', 'Voir les logs': 'View logs', 'Votre idée': 'Your idea', 'Votre message…': 'Your message…',
  'Une app de suivi de dépenses avec catégories, statistiques et mode sombre…': 'An expense tracking app with categories, statistics and dark mode…',
  'Workflow mis à jour ✅': 'Workflow updated ✅', 'ou collez un token': 'or paste a token', 'Échec': 'Failed',
  'Écriture des fichiers…': 'Writing files…', '✅ Appliqué': '✅ Applied', '🆓 gratuit (dépôt public)': '🆓 free (public repo)', '💳 calcul…': '💳 calculating…',
  '⚠️ Aucun pubspec.yaml à la racine : est-ce bien un projet Flutter ?': '⚠️ No pubspec.yaml at the root: is this really a Flutter project?',
  '✅ Un workflow GitHub Actions est déjà présent.': '✅ A GitHub Actions workflow is already present.',
  '1. Ouvrez GitHub': '1. Open GitHub', '2. Entrez ce code sur GitHub': '2. Enter this code on GitHub',
  '3. Autorisez FlutterForge, puis revenez ici.': '3. Authorize FlutterForge, then come back here.',
  'Projets publics': 'Public projects', 'Projets privés': 'Private projects', 'Gratuit': 'Free', 'Améliorer': 'Upgrade', 'Passer Pro': 'Go Pro',
  'Chargement…': 'Loading…', 'Premium': 'Premium', 'Thème': 'Theme', 'Langue': 'Language', 'Version': 'Version',
  'Mise à jour obligatoire': 'Mandatory update', 'Installer': 'Install', 'Téléchargement…': 'Downloading…',
  'Voir les plans': 'See plans', 'Plan actif': 'ACTIVE', 'jours': 'days', 'heures': 'hours', 'min': 'min', 'sec': 'sec',
  'Illimité': 'Unlimited', 'Temps restant': 'Time left', 'Votre abonnement a expiré': 'Your subscription has expired',
};
