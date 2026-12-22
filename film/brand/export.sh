#!/bin/bash
set -eu
mkdir -p .build/mark/HaptiDeck.iconset
(
echo 'import AppKit'
sed -n '/^enum MenuGlyph {/,/^}/p' Sources/App.swift
cat film/brand/export.swift
) >.build/mark/export.swift
cd .build/mark
xcrun swift export.swift
for size in 16 32 128 256 512;do
  cp "App$size.png" "HaptiDeck.iconset/icon_${size}x${size}.png"
  cp "App$((size*2)).png" "HaptiDeck.iconset/icon_${size}x${size}@2x.png"
done
iconutil -c icns HaptiDeck.iconset -o ../../Resources/HaptiDeck.icns
cp Mark.png ../../film/brand/Mark.png
python3 - <<'PY'
from pathlib import Path
from struct import pack
sizes=[16,32,64,128,256]
head=pack('<HHH',0,1,len(sizes))
data=b''
for n in sizes:
    png=Path('App%d.png'%n).read_bytes()
    head+=pack('<BBBBHHII',n%256,n%256,0,0,1,32,len(png),6+16*len(sizes)+len(data))
    data+=png
Path('../../windows/app.ico').write_bytes(head+data)
PY
