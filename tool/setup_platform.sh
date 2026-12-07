#!/usr/bin/env bash
# Génère le dossier de la plateforme demandée (web ou windows) sans toucher à lib/ ni pubspec.yaml.
set -euo pipefail
PLAT="$1"
TMP=$(mktemp -d)
cp -r lib "$TMP/lib"; cp pubspec.yaml analysis_options.yaml "$TMP/"
flutter create --platforms="$PLAT" --org com.bomoko --project-name flutterforge .
rm -rf lib test && cp -r "$TMP/lib" lib
cp "$TMP/pubspec.yaml" "$TMP/analysis_options.yaml" .
echo "Plateforme $PLAT prête."
