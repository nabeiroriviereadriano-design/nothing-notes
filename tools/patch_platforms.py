"""Réglages appliqués aux dossiers générés par `flutter create`."""
import pathlib
import re
import sys

app = pathlib.Path(__file__).resolve().parent.parent / "app"


def edit(rel, fn):
    p = app / rel
    if not p.exists():
        print(f"(absent) {rel}")
        return
    s = p.read_text(encoding="utf-8")
    n = fn(s)
    if n != s:
        p.write_text(n, encoding="utf-8")
        print(f"modifié  {rel}")


# ---------------------------------------------------------------- Android
def manifest(s):
    if "android.permission.INTERNET" not in s:
        s = s.replace("<application", '<uses-permission android:name="android.permission.INTERNET"/>\n    <application', 1)
    s = re.sub(r'android:label="[^"]*"', 'android:label="Nothing Notes"', s, count=1)
    if "android.intent.action.VIEW" not in s.split("<queries>")[-1] if "<queries>" in s else True:
        q = ('        <intent>\n            <action android:name="android.intent.action.VIEW"/>\n'
             '            <data android:scheme="https"/>\n        </intent>\n')
        if "<queries>" in s:
            s = s.replace("<queries>", "<queries>\n" + q, 1)
        else:
            s = s.replace("</manifest>", "    <queries>\n" + q + "    </queries>\n</manifest>", 1)
    # Recevoir un texte ou un fichier Markdown partagé depuis une autre appli.
    if "android.intent.action.SEND" not in s:
        share = ('            <intent-filter>\n'
                 '                <action android:name="android.intent.action.SEND"/>\n'
                 '                <category android:name="android.intent.category.DEFAULT"/>\n'
                 '                <data android:mimeType="text/*"/>\n'
                 '            </intent-filter>\n')
        s = s.replace("        </activity>", share + "        </activity>", 1)
    # Mise à jour intégrée : installer l'APK téléchargé (l'utilisateur confirme).
    if "REQUEST_INSTALL_PACKAGES" not in s:
        s = s.replace("<application", '<uses-permission android:name="android.permission.REQUEST_INSTALL_PACKAGES"/>\n    <application', 1)
    # 3.3 : rappels (notifications programmées), micro (notes audio, dictée),
    # empreinte / visage (pages verrouillées).
    for perm in ("POST_NOTIFICATIONS", "RECEIVE_BOOT_COMPLETED", "RECORD_AUDIO", "USE_BIOMETRIC"):
        if f"android.permission.{perm}" not in s:
            s = s.replace("<application", f'<uses-permission android:name="android.permission.{perm}"/>\n    <application', 1)
    if "android.speech.RecognitionService" not in s:
        s = s.replace("<queries>", '<queries>\n        <intent>\n            <action android:name="android.speech.RecognitionService"/>\n        </intent>', 1)
    if "ScheduledNotificationReceiver" not in s:
        receivers = ('        <receiver android:exported="false" '
                     'android:name="com.dexterous.flutterlocalnotifications.ScheduledNotificationReceiver"/>\n'
                     '        <receiver android:exported="false" '
                     'android:name="com.dexterous.flutterlocalnotifications.ScheduledNotificationBootReceiver">\n'
                     '            <intent-filter>\n'
                     '                <action android:name="android.intent.action.BOOT_COMPLETED"/>\n'
                     '                <action android:name="android.intent.action.MY_PACKAGE_REPLACED"/>\n'
                     '                <action android:name="android.intent.action.QUICKBOOT_POWERON"/>\n'
                     '            </intent-filter>\n'
                     '        </receiver>\n')
        s = s.replace("    </application>", receivers + "    </application>", 1)
    if "androidx.core.content.FileProvider" not in s:
        provider = ('        <provider\n'
                    '            android:name="androidx.core.content.FileProvider"\n'
                    '            android:authorities="${applicationId}.updates"\n'
                    '            android:exported="false"\n'
                    '            android:grantUriPermissions="true">\n'
                    '            <meta-data\n'
                    '                android:name="android.support.FILE_PROVIDER_PATHS"\n'
                    '                android:resource="@xml/update_paths"/>\n'
                    '        </provider>\n')
        s = s.replace("    </application>", provider + "    </application>", 1)
    return s


edit("android/app/src/main/AndroidManifest.xml", manifest)

# Fichiers partagés avec l'installateur : uniquement le dossier des mises à jour téléchargées.
xml = app / "android/app/src/main/res/xml"
xml.mkdir(parents=True, exist_ok=True)
(xml / "update_paths.xml").write_text(
    '<?xml version="1.0" encoding="utf-8"?>\n<paths>\n    <cache-path name="updates" path="updates/"/>\n</paths>\n',
    encoding="utf-8")

# androidx.core (FileProvider) pour la mise à jour intégrée.
kts = app / "android/app/build.gradle.kts"
groovy = app / "android/app/build.gradle"
# Notifications programmées : « desugaring » des API Java récentes (exigé par flutter_local_notifications).
if kts.exists() and "isCoreLibraryDesugaringEnabled" not in kts.read_text(encoding="utf-8"):
    t = kts.read_text(encoding="utf-8")
    t = t.replace("compileOptions {", "compileOptions {\n        isCoreLibraryDesugaringEnabled = true", 1)
    t += '\ndependencies {\n    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")\n}\n'
    kts.write_text(t, encoding="utf-8")
elif groovy.exists() and "coreLibraryDesugaringEnabled" not in groovy.read_text(encoding="utf-8"):
    t = groovy.read_text(encoding="utf-8")
    t = t.replace("compileOptions {", "compileOptions {\n        coreLibraryDesugaringEnabled true", 1)
    t += "\ndependencies {\n    coreLibraryDesugaring 'com.android.tools:desugar_jdk_libs:2.1.4'\n}\n"
    groovy.write_text(t, encoding="utf-8")
if kts.exists() and "androidx.core:core" not in kts.read_text(encoding="utf-8"):
    kts.write_text(kts.read_text(encoding="utf-8") + '\ndependencies {\n    implementation("androidx.core:core:1.13.1")\n}\n', encoding="utf-8")
elif groovy.exists() and "androidx.core:core" not in groovy.read_text(encoding="utf-8"):
    groovy.write_text(groovy.read_text(encoding="utf-8") + "\ndependencies {\n    implementation 'androidx.core:core:1.13.1'\n}\n", encoding="utf-8")

# Activité principale : partage entrant et sortant (canal « nothing_notes/share »).
for kt in (app / "android/app/src/main").rglob("MainActivity.kt"):
    pkg = re.search(r"^package\s+([\w.]+)", kt.read_text(encoding="utf-8"), re.M).group(1)
    src = (pathlib.Path(__file__).resolve().parent / "android/MainActivity.kt").read_text(encoding="utf-8")
    kt.write_text(src.replace("PACKAGE_NAME", pkg), encoding="utf-8")
    print(f"remplacé {kt.relative_to(app)}")


def gradle(s):
    # minSdk 24 (Android 7.0) : exigé par certaines bibliothèques récentes
    s = s.replace("minSdk = flutter.minSdkVersion", "minSdk = maxOf(24, flutter.minSdkVersion)")
    s = s.replace("minSdkVersion flutter.minSdkVersion", "minSdkVersion Math.max(24, flutter.minSdkVersion)")
    return s


edit("android/app/build.gradle.kts", gradle)
edit("android/app/build.gradle", gradle)

# ---------------------------------------------------------------- Windows
edit("windows/runner/main.cpp", lambda s: s.replace('L"nothing_notes"', 'L"Nothing Notes"')
     .replace("Win32Window::Size size(1280, 720);", "Win32Window::Size size(1360, 860);"))


def rc(s):
    for key in ("FileDescription", "ProductName", "InternalName"):
        s = re.sub(r'(VALUE "%s", )"[^"]*"' % key, r'\1"Nothing Notes"', s)
    s = re.sub(r'(VALUE "CompanyName", )"[^"]*"', r'\1"Nothing Notes"', s)
    s = re.sub(r'(VALUE "OriginalFilename", )"[^"]*"', r'\1"NothingNotes.exe"', s)
    s = re.sub(r'(VALUE "LegalCopyright", )"[^"]*"', r'\1"Logiciel libre et gratuit"', s)
    return s


edit("windows/runner/Runner.rc", rc)
edit("windows/CMakeLists.txt", lambda s: re.sub(r'set\(BINARY_NAME "[^"]*"\)', 'set(BINARY_NAME "NothingNotes")', s))


# flutter_local_notifications_windows utilise <experimental/coroutine>, que le
# dernier Visual Studio refuse sans cette définition (sans effet sur le code).
def cmake_coroutines(s):
    flag = "add_compile_definitions(_SILENCE_EXPERIMENTAL_COROUTINE_DEPRECATION_WARNINGS)"
    if flag in s:
        return s
    return re.sub(r"(project\([^)]*\)\n)",
                  lambda m: m.group(1) + "\n# Nothing Notes : voir tools/patch_platforms.py\n" + flag + "\n", s, count=1)


edit("windows/CMakeLists.txt", cmake_coroutines)
print("ok")
sys.exit(0)
