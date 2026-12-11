import json
import os
import pathlib
import re

manifest = pathlib.Path('android/app/src/main/AndroidManifest.xml')
text = manifest.read_text()
for perm in ('CAMERA', 'ACCESS_COARSE_LOCATION', 'ACCESS_FINE_LOCATION'):
    if 'permission.' + perm not in text:
        text = text.replace(
            '</manifest>',
            '    <uses-permission android:name="android.permission.' + perm + '" />\n</manifest>'
        )
manifest.write_text(text)
print('manifest OK')

# Use the GitHub Actions run number so each generated APK can update an
# already-installed version instead of being rejected as the same versionCode.
gradle = pathlib.Path('android/app/build.gradle')
if gradle.exists():
    run_number = max(2, int(os.environ.get('GITHUB_RUN_NUMBER', '2')))
    gradle_text = gradle.read_text()
    updated, count = re.subn(r'(?m)(\bversionCode\s+)\d+', rf'\g<1>{run_number}', gradle_text, count=1)
    if count:
        gradle.write_text(updated)
        print(f'versionCode set to {run_number}')
    else:
        print('versionCode declaration not found; leaving Gradle file unchanged')

# versionName is taken from version.json so you only edit it in one place.
if gradle.exists():
    for vp in ('version.json', 'www/version.json'):
        vf = pathlib.Path(vp)
        if not vf.exists():
            continue
        name = str(json.loads(vf.read_text()).get('versionName', '')).strip()
        if not name:
            break
        t = gradle.read_text()
        t2, c = re.subn(r'(?m)(\bversionName\s+)"[^"]*"', lambda m: m.group(1) + '"' + name + '"', t, count=1)
        if c:
            gradle.write_text(t2)
            print('versionName set to ' + name)
        else:
            print('versionName declaration not found; leaving Gradle file unchanged')
        break
