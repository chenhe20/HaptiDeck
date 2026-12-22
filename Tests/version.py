from pathlib import Path
import plistlib, re, sys

version = Path("VERSION").read_text().strip()
info = plistlib.loads(Path("Info.plist").read_bytes())
build = info["CFBundleVersion"]
assert re.fullmatch(r"\d+\.\d+\.\d+",version)
assert version == info["CFBundleShortVersionString"]
assert f"versionCode {build}" in Path("android/build.gradle").read_text()
rc = Path("windows/app.rc").read_text()
for field in ("PRODUCTVERSION", "FILEVERSION"):
    assert f"{field} {version.replace('.',',')},{build}" in rc
assert f'"{version}"' in rc and f'"{version}.{build}"' in rc
if len(sys.argv) > 1:
    assert sys.argv[1] == f"v{version}"
print(f"v{version} (build {build})")
