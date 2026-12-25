#!/usr/bin/env python3
"""Adapte le projet Android généré par `flutter create` (id, permissions, desugaring)."""
import re
from pathlib import Path

m = Path('android/app/src/main/AndroidManifest.xml')
s = m.read_text()
if 'POST_NOTIFICATIONS' not in s:
    perms = ('    <uses-permission android:name="android.permission.INTERNET"/>\n'
             '    <uses-permission android:name="android.permission.POST_NOTIFICATIONS"/>\n'
             '    <uses-permission android:name="android.permission.VIBRATE"/>\n'
             '    <uses-permission android:name="android.permission.REQUEST_INSTALL_PACKAGES"/>\n')
    s = s.replace('<application', perms + '    <application', 1)
intent = '<intent><action android:name="android.intent.action.VIEW"/><data android:scheme="https"/></intent>'
if 'android:scheme="https"' not in s:
    if '<queries>' in s:
        s = s.replace('<queries>', '<queries>\n        ' + intent, 1)
    else:
        s = s.replace('<application', '    <queries>\n        ' + intent + '\n    </queries>\n    <application', 1)
s = re.sub(r'android:label="[^"]*"', 'android:label="FlutterForge"', s, count=1)
# Durcissement : pas de sauvegarde adb (protège les données), pas de trafic HTTP en clair.
if 'android:allowBackup' not in s:
    s = s.replace('<application', '<application android:allowBackup="false" android:usesCleartextTraffic="false"', 1)
m.write_text(s)

for name in ('build.gradle.kts', 'build.gradle'):
    g = Path('android/app') / name
    if not g.exists():
        continue
    t = g.read_text()
    kts = name.endswith('.kts')
    # Seul applicationId change (namespace reste celui de MainActivity)
    t = re.sub(r'applicationId\s*=?\s*["\'][^"\']+["\']',
               'applicationId = "com.bomoko.flutter"' if kts else 'applicationId "com.bomoko.flutter"', t, count=1)
    if 'esugaring' not in t:
        flag = 'isCoreLibraryDesugaringEnabled = true' if kts else 'coreLibraryDesugaringEnabled true'
        if re.search(r'compileOptions\s*\{', t):
            t = re.sub(r'(compileOptions\s*\{)', lambda m: m.group(1) + '\n        ' + flag, t, count=1)
        else:
            t = re.sub(r'(android\s*\{)', lambda m: m.group(1) + '\n    compileOptions {\n        ' + flag + '\n    }', t, count=1)
        dep = ('coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")' if kts
               else "coreLibraryDesugaring 'com.android.tools:desugar_jdk_libs:2.1.4'")
        t += '\ndependencies {\n    ' + dep + '\n}\n'
    g.write_text(t)
# Force compileSdk 36 sur tous les plugins (file_picker etc. sont compilés en 34,
# alors que flutter_plugin_android_lifecycle exige >= 36).
KTS = """
subprojects {
    afterEvaluate {
        if (project.name != "app") {
            extensions.findByName("android")?.withGroovyBuilder { "compileSdkVersion"(36) }
        }
    }
}
"""
GROOVY = """
subprojects {
    afterEvaluate { p ->
        if (p.name != 'app' && p.hasProperty('android')) { p.android.compileSdkVersion 36 }
    }
}
"""
for name, block in (('build.gradle.kts', KTS), ('build.gradle', GROOVY)):
    r = Path('android') / name
    if r.exists():
        t = r.read_text()
        if 'compileSdkVersion' not in t:
            # Doit être déclaré AVANT evaluationDependsOn(":app")
            i = t.find('subprojects {')
            t = t[:i] + block.lstrip('\n') + '\n' + t[i:] if i >= 0 else t + block
            r.write_text(t)
print('Android patché : com.bomoko.flutter')
