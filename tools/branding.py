from pathlib import Path
res=Path('android/app/src/main/res')
icon=res/'drawable'/'voice_mark.xml'
bars=''.join(f'<path android:pathData="M{x},{54-y} V{54+y}" android:strokeColor="#211836" android:strokeLineCap="round" android:strokeWidth="6"/>' for x,y in zip([34,44,54,64,74],[5,13,21,11,5]))
icon.write_text('<vector xmlns:android="http://schemas.android.com/apk/res/android" android:width="108dp" android:height="108dp" android:viewportWidth="108" android:viewportHeight="108"><path android:fillColor="#C8B6FF" android:pathData="M0,0 H108 V108 H0 Z"/>'+bars+'</vector>')
manifest=res.parent/'AndroidManifest.xml'
manifest.write_text(manifest.read_text().replace('@mipmap/ic_launcher','@drawable/voice_mark'))
for f in res.glob('drawable*/launch_background.xml'):
 f.write_text('<layer-list xmlns:android="http://schemas.android.com/apk/res/android"><item><shape android:shape="rectangle"><solid android:color="#101016"/></shape></item></layer-list>')
