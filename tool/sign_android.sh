#!/usr/bin/env bash
# Signature stable de FlutterForge : même clé à chaque build => les mises à jour s'installent par-dessus.
# La clé (protégée par le secret KEYSTORE_PASSWORD) est conservée dans la branche « forge-signing » du dépôt.
set -euo pipefail
if [ -z "${KS_PASS:-}" ]; then
  echo "::warning::Secret KEYSTORE_PASSWORD absent : build signé avec la clé de debug (les mises à jour provoqueront un conflit)."
  exit 0
fi
JKS="$RUNNER_TEMP/forge.jks"
BR=forge-signing
if git ls-remote --exit-code --heads origin "$BR" >/dev/null 2>&1; then
  git fetch --depth=1 origin "$BR"
  git show FETCH_HEAD:forge.jks > "$JKS"
  echo "Clé de signature existante récupérée."
else
  keytool -genkeypair -keystore "$JKS" -alias forge -keyalg RSA -keysize 2048 -validity 10000 \
    -storepass "$KS_PASS" -keypass "$KS_PASS" -dname "CN=FlutterForge, O=Bomoko Solution, C=CD"
  T=$(mktemp -d); cp "$JKS" "$T/forge.jks"
  ( cd "$T" && git init -q -b "$BR" && git config user.name "FlutterForge" && git config user.email "forge@users.noreply.github.com" \
    && git add forge.jks && git commit -q -m "Clé de signature FlutterForge" \
    && git push -q "https://x-access-token:${GH_TOKEN}@github.com/${GH_REPO}.git" "$BR" )
  echo "Nouvelle clé de signature créée et sauvegardée (branche $BR)."
fi
{
  echo "KEYSTORE_PATH=$JKS"
  echo "KEYSTORE_PASSWORD=$KS_PASS"
  echo "KEY_ALIAS=forge"
  echo "KEY_PASSWORD=$KS_PASS"
} >> "$GITHUB_ENV"
python3 - <<'PY'
import os, re
g = next(p for p in ("android/app/build.gradle.kts", "android/app/build.gradle") if os.path.exists(p))
s = open(g).read()
if g.endswith(".kts"):
    blk = 'signingConfigs {\n    create("release") {\n        storeFile = file(System.getenv("KEYSTORE_PATH"))\n        storePassword = System.getenv("KEYSTORE_PASSWORD")\n        keyAlias = System.getenv("KEY_ALIAS")\n        keyPassword = System.getenv("KEY_PASSWORD")\n    }\n}\n'
    ref = 'signingConfig = signingConfigs.getByName("release")'
    pat = r'signingConfig\s*=\s*signingConfigs\.getByName\("debug"\)'
else:
    blk = 'signingConfigs {\n    release {\n        storeFile file(System.getenv("KEYSTORE_PATH"))\n        storePassword System.getenv("KEYSTORE_PASSWORD")\n        keyAlias System.getenv("KEY_ALIAS")\n        keyPassword System.getenv("KEY_PASSWORD")\n    }\n}\n'
    ref = 'signingConfig signingConfigs.release'
    pat = r'signingConfig\s+signingConfigs\.debug'
i = s.index("buildTypes {")
head, tail = s[:i], s[i:]
tail, n = re.subn(pat, ref, tail)
if n == 0:
    tail = re.sub(r"(release\s*\{)", lambda m: m.group(1) + "\n            " + ref, tail, count=1)
open(g, "w").write(head + blk + tail)
print("Gradle configuré pour la signature stable.")
PY
