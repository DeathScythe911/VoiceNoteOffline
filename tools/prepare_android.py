from pathlib import Path
import os
from configure_project import configure_android
configure_android()
gradle = Path('android/app/build.gradle.kts')
gradle.write_text(gradle.read_text().replace('ndkVersion = flutter.ndkVersion','ndkVersion = "29.0.13113456"'))
cache = Path(os.environ.get('PUB_CACHE', Path.home()/'.pub-cache'))
plugin = cache/'hosted/pub.dev/receive_sharing_intent-1.8.1/android/build.gradle'
text = plugin.read_text()
if 'compileOptions {' not in text:
    plugin.write_text(text.replace('android {','''android {
    compileOptions {
        sourceCompatibility JavaVersion.VERSION_17
        targetCompatibility JavaVersion.VERSION_17
    }
    kotlinOptions { jvmTarget = "17" }''',1))
jni = cache/'hosted/pub.dev/jni-1.3.0/android/build.gradle'
if jni.exists():
    jni.write_text(jni.read_text().replace('ndkVersion = flutter.ndkVersion', 'ndkVersion = "29.0.13113456"'))
