# FlutterForge
**Build ton app Flutter depuis ton téléphone.** — Développé par **Bomoko Solution**
Package : `com.bomoko.flutter`

## Fonctionnalités
- Onboarding animé (Lottie) : présentation, token GitHub (stockage chiffré), thème.
- Accueil : créer un dépôt public, importer un ZIP, historique des builds.
- Import : extraction avec progression, aperçu de l'arborescence, upload via l'API Git Data (blobs → tree → commit → ref), retry automatique.
- Build : dispatch du workflow, polling toutes les 10 s, notifications (3 canaux : Build Status, GitHub Sync, Info), bouton « Télécharger l'APK ».
- Projets : liste, recherche, tri, pull-to-refresh, détail + rebuild.
- Paramètres : token masqué, thème, langue, notifications, contact WhatsApp.

## Captures d'écran (description)
1. Splash : logo enclume + Lottie pulsant. 2. Onboarding 3 pages. 3. Accueil : cartes « Créer » / « Importer » + historique.
4. Import : barre de progression + arbre de fichiers. 5. Projets : liste de dépôts. 6. Paramètres.

## Build via GitHub Actions (recommandé)
1. Poussez ce dossier dans un dépôt GitHub (branche `main`).
2. Le workflow `.github/workflows/build.yml` génère `android/`, applique l'id de package, les permissions et les icônes de notification, puis compile.
3. Récupérez `FlutterForge-apk` dans **Actions → run → Artifacts**.

## Build local
```bash
bash tool/setup_android.sh        # génère android/ + ios/ et applique les patchs
flutter pub get
dart run flutter_launcher_icons   # mipmap Android + icônes iOS
flutter build apk --release
```
Pas de codegen Riverpod : `build_runner` n'est pas nécessaire.

## Icône
`assets/icons/app_icon.png` (1024×1024) : enclume blanche + logo Flutter cyan sur dégradé bleu. Source vectorielle : `assets/images/logo.svg`. Régénération : `python3 tool/gen_assets.py` (Pillow requis).

## Token GitHub
Scopes requis : `repo` + `workflow`. Le token n'est envoyé qu'à `api.github.com` et n'est jamais loggé.

Développé par Bomoko Solution — WhatsApp : +243 891 989 036
