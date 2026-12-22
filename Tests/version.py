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

# Blender may export the original scene path in the PNG File field.
for image in Path("Resources/Pairing").glob("*.png"):
    data = image.read_bytes()
    assert not re.search(rb"tEXtFile\x00(?!<untitled>)|/Users/|/home/|[a-zA-Z]:\\Users\\", data), image
