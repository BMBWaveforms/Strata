#!/bin/zsh
set -eu
cd "${0:A:h}"
dest="窗序.app"
args=()
if [[ "${1:-}" == "--test-ui" ]]; then
  dest=".build/Preview.app"
  args=(-D TEST_UI Tests/UITest.swift)
fi
mkdir -p "$dest/Contents/"{MacOS,Resources}
swiftc -O -swift-version 5 -target "$(uname -m)-apple-macos14.0" -whole-module-optimization Sources/*.swift "${args[@]}" -o "$dest/Contents/MacOS/ChuangXu"
cp Info.plist "$dest/Contents/"
if [[ "$dest" == ".build/Preview.app" ]]; then
  plutil -replace CFBundleIdentifier -string io.github.bmbwaveforms.strata.preview "$dest/Contents/Info.plist"
fi
if [[ ! -f .build/AppIcon.icns || Tests/Icon.swift -nt .build/AppIcon.icns ]]; then
  swift Tests/Icon.swift
  iconutil -c icns .build/AppIcon.iconset
fi
if [[ -f .build/AppIcon.icns ]]; then cp .build/AppIcon.icns "$dest/Contents/Resources/"; fi
codesign --force --sign - "$dest"
codesign --verify --strict "$dest"
