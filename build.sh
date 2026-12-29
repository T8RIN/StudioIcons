#!/bin/zsh
set -euo pipefail
cd "${0:A:h}"

out="$PWD/build"
app="$out/Studio Icons.app"
art="$app/Contents/Helpers/Studio Artwork.app"
mkdir -p "$out/modules" "$app/Contents/MacOS" "$art/Contents/MacOS"

compile() {
    local dest="$1" name="${1:t}" arch
    shift
    for arch in arm64 x86_64; do
        xcrun swiftc -O -warnings-as-errors -target "$arch-apple-macosx26.0" \
            -module-cache-path "$out/modules" "$@" -o "$out/$name-$arch"
    done
    xcrun lipo -create "$out/$name-arm64" "$out/$name-x86_64" -output "$dest"
}

catalog() {
    local resources="$1/Contents/Resources" icon="$2"
    mkdir -p "$resources"
    xcrun actool "$icon.icon" --compile "$resources" --platform macosx --target-device mac \
        --minimum-deployment-target 26.0 --app-icon "$icon" --output-partial-info-plist "$out/$icon.plist" \
        --output-format human-readable-text --warnings --errors --notices
}

cp src/Artwork/Info.plist "$art/Contents/"
compile "$art/Contents/MacOS/StudioArtwork" src/Render.swift src/Artwork/main.swift
catalog "$art" studio
codesign --force --sign - "$art"

cp Info.plist "$app/Contents/"
compile "$app/Contents/MacOS/StudioIcons" src/*.swift
catalog "$app" StudioIcons
previews="$out/Previews"
mkdir -p "$previews"
for style in RegularLight RegularDark; do
    "$art/Contents/MacOS/StudioArtwork" --preview "$previews/$style.png" -AppleIconAppearanceTheme "$style" \
        -AppleIconAppearanceTintColor Blue
done
ditto "$previews" "$app/Contents/Resources/Previews"
ditto Localizations "$app/Contents/Resources"
cp LICENSE.md NOTICE "$app/Contents/Resources/"
codesign --force --sign - "$app"
codesign --verify --deep --strict --verbose "$app"

if [[ ${1:-} == --dmg ]]; then
    stage=$(mktemp -d "$out/dmg.XXXXXXXX")
    trap 'rm -rf "$stage"' EXIT
    ditto "$app" "$stage/Studio Icons.app"
    hdiutil create -ov -volname "Studio Icons" -srcfolder "$stage" -fs HFS+ -format UDZO "$out/StudioIcons.dmg"
    hdiutil verify "$out/StudioIcons.dmg"
fi
