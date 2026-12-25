/// Workflow injecté dans les projets importés : choix debug/release + signature optionnelle.
const workflowTemplate = r'''name: Build APK
on:
  workflow_dispatch:
    inputs:
      build_mode:
        description: Mode de build
        type: choice
        default: release
        options: [release, debug]
      sign:
        description: Signer avec la signature de lutilisateur
        type: choice
        default: 'false'
        options: ['false', 'true']
jobs:
  build:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - uses: actions/setup-java@v4
        with:
          distribution: temurin
          java-version: '17'
      - uses: subosito/flutter-action@v2
        with:
          channel: stable
          cache: true
      - name: Generer android/ si absent
        run: |
          if [ ! -d android ]; then
            NAME=$(grep -m1 '^name:' pubspec.yaml | sed 's/^name:[[:space:]]*//' | tr -d '"\r ')
            NAME=$(echo "$NAME" | tr 'A-Z-' 'a-z_' | sed 's/[^a-z0-9_]/_/g')
            case "$NAME" in [0-9]*|"") NAME="app_$NAME";; esac
            flutter create --platforms=android --project-name "$NAME" .
          fi
      - name: Appliquer l'icone FlutterForge
        run: |
          if [ -d .forge/icon/res ]; then cp -r .forge/icon/res/. android/app/src/main/res/; fi
      - run: flutter pub get
      - name: Activer le desugaring Java (requis par certains plugins)
        run: |
          python3 - <<'PY'
          import os, re
          g = next((p for p in ("android/app/build.gradle.kts", "android/app/build.gradle") if os.path.exists(p)), None)
          if g:
              t = open(g).read()
              if "esugaring" not in t:
                  kts = g.endswith(".kts")
                  flag = "isCoreLibraryDesugaringEnabled = true" if kts else "coreLibraryDesugaringEnabled true"
                  if re.search(r"compileOptions\s*\{", t):
                      t = re.sub(r"(compileOptions\s*\{)", lambda m: m.group(1) + "\n        " + flag, t, count=1)
                  else:
                      t = re.sub(r"(android\s*\{)", lambda m: m.group(1) + "\n    compileOptions {\n        " + flag + "\n    }", t, count=1)
                  dep = 'coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")' if kts else "coreLibraryDesugaring 'com.android.tools:desugar_jdk_libs:2.1.4'"
                  t += "\ndependencies {\n    " + dep + "\n}\n"
                  open(g, "w").write(t)
                  print("Desugaring active")
          PY
      - name: Preparer la signature
        if: inputs.build_mode == 'release' && inputs.sign == 'true'
        env:
          KS_KIND: ${{ secrets.ANDROID_SIGN_KIND }}
          KEY_PEM: ${{ secrets.ANDROID_KEY_PEM }}
          CERT_PEM: ${{ secrets.ANDROID_CERT_PEM }}
          KS_B64: ${{ secrets.ANDROID_KEYSTORE_BASE64 }}
          KS_PASS: ${{ secrets.ANDROID_KEYSTORE_PASSWORD }}
          KS_ALIAS: ${{ secrets.ANDROID_KEY_ALIAS }}
          KS_KEYPASS: ${{ secrets.ANDROID_KEY_PASSWORD }}
        run: |
          if [ "$KS_KIND" = "pem" ]; then
            printf '%s' "$KEY_PEM" > "$RUNNER_TEMP/key.pem"
            printf '%s' "$CERT_PEM" > "$RUNNER_TEMP/cert.pem"
            openssl pkcs12 -export -inkey "$RUNNER_TEMP/key.pem" -in "$RUNNER_TEMP/cert.pem" -name "$KS_ALIAS" -out "$RUNNER_TEMP/release.jks" -passout env:KS_PASS
            KP="$KS_PASS"
          else
            echo "$KS_B64" | base64 -d > "$RUNNER_TEMP/release.jks"
            KP="$KS_KEYPASS"
          fi
          {
            echo "KEYSTORE_PATH=$RUNNER_TEMP/release.jks"
            echo "KEYSTORE_PASSWORD=$KS_PASS"
            echo "KEY_ALIAS=$KS_ALIAS"
            echo "KEY_PASSWORD=$KP"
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
          PY
      - name: Build APK
        run: flutter build apk --${{ inputs.build_mode || 'release' }}
      - uses: actions/upload-artifact@v4
        with:
          name: apk-${{ inputs.build_mode || 'release' }}
          path: build/app/outputs/flutter-apk/app-${{ inputs.build_mode || 'release' }}.apk
''';

/// Workflow pour les projets Android natifs (Java/Kotlin, Gradle) : même options debug/release + signature.
const nativeWorkflowTemplate = r'''name: Build APK
on:
  workflow_dispatch:
    inputs:
      build_mode:
        description: Mode de build
        type: choice
        default: release
        options: [release, debug]
      sign:
        description: Signer avec la signature de lutilisateur
        type: choice
        default: 'false'
        options: ['false', 'true']
jobs:
  build:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - uses: actions/setup-java@v4
        with:
          distribution: temurin
          java-version: '17'
      - uses: gradle/actions/setup-gradle@v4
        with:
          gradle-version: '8.9'
      - name: Appliquer l'icone FlutterForge
        run: |
          if [ -d .forge/icon/res ] && [ -d app/src/main/res ]; then cp -r .forge/icon/res/. app/src/main/res/; fi
      - name: Licences Android
        run: yes | "$ANDROID_HOME/cmdline-tools/latest/bin/sdkmanager" --licenses >/dev/null 2>&1 || true
      - name: Preparer la signature
        if: inputs.build_mode == 'release' && inputs.sign == 'true'
        env:
          KS_KIND: ${{ secrets.ANDROID_SIGN_KIND }}
          KEY_PEM: ${{ secrets.ANDROID_KEY_PEM }}
          CERT_PEM: ${{ secrets.ANDROID_CERT_PEM }}
          KS_B64: ${{ secrets.ANDROID_KEYSTORE_BASE64 }}
          KS_PASS: ${{ secrets.ANDROID_KEYSTORE_PASSWORD }}
          KS_ALIAS: ${{ secrets.ANDROID_KEY_ALIAS }}
          KS_KEYPASS: ${{ secrets.ANDROID_KEY_PASSWORD }}
        run: |
          if [ "$KS_KIND" = "pem" ]; then
            printf '%s' "$KEY_PEM" > "$RUNNER_TEMP/key.pem"
            printf '%s' "$CERT_PEM" > "$RUNNER_TEMP/cert.pem"
            openssl pkcs12 -export -inkey "$RUNNER_TEMP/key.pem" -in "$RUNNER_TEMP/cert.pem" -name "$KS_ALIAS" -out "$RUNNER_TEMP/release.jks" -passout env:KS_PASS
            KP="$KS_PASS"
          else
            echo "$KS_B64" | base64 -d > "$RUNNER_TEMP/release.jks"
            KP="$KS_KEYPASS"
          fi
          {
            echo "KEYSTORE_PATH=$RUNNER_TEMP/release.jks"
            echo "KEYSTORE_PASSWORD=$KS_PASS"
            echo "KEY_ALIAS=$KS_ALIAS"
            echo "KEY_PASSWORD=$KP"
          } >> "$GITHUB_ENV"
      - name: Build
        run: |
          if [ -f gradlew ]; then chmod +x gradlew; G=./gradlew; else G=gradle; fi
          if [ "${{ inputs.build_mode }}" = "debug" ]; then $G --no-daemon assembleDebug; else $G --no-daemon assembleRelease; fi
      - name: Signer et collecter l'APK
        run: |
          mkdir -p out
          MODE="${{ inputs.build_mode || 'release' }}"
          if [ "$MODE" = "debug" ]; then
            cp "$(find . -path '*/outputs/apk/debug/*.apk' | head -1)" out/app-debug.apk
          else
            APK=$(find . -path '*/outputs/apk/release/*.apk' | head -1)
            BT=$(ls -d "$ANDROID_HOME"/build-tools/* | sort -V | tail -1)
            if [ -z "$KEYSTORE_PATH" ]; then
              keytool -genkeypair -keystore "$RUNNER_TEMP/debug.jks" -alias androiddebugkey -keyalg RSA -keysize 2048 -validity 10000 -storepass android -keypass android -dname "CN=Android Debug,O=Android,C=US"
              KEYSTORE_PATH="$RUNNER_TEMP/debug.jks"; KEYSTORE_PASSWORD=android; KEY_ALIAS=androiddebugkey; KEY_PASSWORD=android
            fi
            "$BT/zipalign" -f -p 4 "$APK" "$RUNNER_TEMP/aligned.apk"
            "$BT/apksigner" sign --ks "$KEYSTORE_PATH" --ks-pass "pass:$KEYSTORE_PASSWORD" --key-pass "pass:$KEY_PASSWORD" --ks-key-alias "$KEY_ALIAS" --out out/app-release.apk "$RUNNER_TEMP/aligned.apk"
          fi
      - uses: actions/upload-artifact@v4
        with:
          name: apk-${{ inputs.build_mode || 'release' }}
          path: out/app-${{ inputs.build_mode || 'release' }}.apk
''';

/// Choisit le modèle selon le type de projet.
String workflowFor(bool native) => native ? nativeWorkflowTemplate : workflowTemplate;
