#!/usr/bin/env bash
# Génère android/ + ios/, puis applique id de package, permissions et icônes de notification.
set -euo pipefail
TMP=$(mktemp -d)
cp -r lib "$TMP/lib"; cp pubspec.yaml analysis_options.yaml "$TMP/"
flutter create --platforms=android,ios --org com.bomoko --project-name flutterforge .
rm -rf lib test && cp -r "$TMP/lib" lib
cp "$TMP/pubspec.yaml" "$TMP/analysis_options.yaml" .
python3 tool/patch_android.py
cp -r android_res/. android/app/src/main/res/
echo "Setup terminé."
