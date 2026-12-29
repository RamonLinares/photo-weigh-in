#!/bin/bash
set -eu
cd "$(dirname "$0")"
app="Photo Weigh In.app"
mkdir -p "$app/Contents/MacOS"
cp Info.plist "$app/Contents/"
mkdir -p "$app/Contents/Resources"
cp Cities.tsv Cities-LICENSE.txt "$app/Contents/Resources/"
xcrun swiftc -module-cache-path "$TMPDIR/PhotoWeighInModules" -parse-as-library -target "$(uname -m)-apple-macosx27.0" -O Library.swift PlaceNames.swift Download.swift LogLUT.swift Playback.swift Zoom.swift VideoBrowser.swift PreviewWindow.swift LibrarySplit.swift App.swift -o "$app/Contents/MacOS/PhotoWeighIn"
codesign --force --sign - "$app"
codesign --verify --strict "$app"
