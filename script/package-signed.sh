#!/bin/bash
# Package the committed tree without touching local builds or previous releases.
set -euo pipefail
cd "$(dirname "$0")/.."
identity=${SAGRADA_SIGN_IDENTITY:-sagrada-codesign-certificate}
fingerprint=$(security find-identity -v -p codesigning | awk -v name="\"$identity\"" '$3 == name {print $2}')
if ! [[ $fingerprint =~ ^[0-9A-Fa-f]{40}$ ]]; then
    echo "Expected one valid code signing identity named $identity" >&2
    exit 1
fi
commit=$(git rev-parse HEAD)
version=$(git show "$commit:Sources/Common/versionGenerated.swift" | awk -F'"' '/let aeroSpaceAppVersion/ {print $2}')
[[ $version =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || exit 1
mkdir -p .release
out=$(mktemp -d "$PWD/.release/publish-$version.XXXXXX")
echo "Output: $out"
name="Sagrada-v$version"
pkg="$out/$name"
mkdir -p "$out/tree" "$pkg/bin" "$pkg/config" "$pkg/docs" "$pkg/source/script" "$pkg/source/vendor"
git archive "$commit" | tar -xf - -C "$out/tree"
cd "$out/tree"
printf '// Generated for release\npublic let gitHash = "%s"\npublic let gitShortHash = "%s"\n' "$commit" "${commit:0:8}" > Sources/Common/gitHashGenerated.swift
trap 'echo "Release stopped. See logs under $out" >&2' ERR
swift test > "$out/tests.log" 2>&1
args=(build -c release --arch arm64 --arch x86_64 --product sagrada)
swift "${args[@]}" > "$out/cli-build.log" 2>&1
cp "$(swift "${args[@]}" --show-bin-path)/sagrada" "$pkg/bin/sagrada"
codesign --force --sign "$fingerprint" --identifier com.sebastianstoecklin.sagrada.cli "$pkg/bin/sagrada"
xcodebuild -project xcode/sagrada.xcodeproj -scheme Sagrada -configuration Release -destination 'generic/platform=macOS' \
    -derivedDataPath "$out/DerivedData" MARKETING_VERSION="$version" CODE_SIGN_IDENTITY="$fingerprint" build > "$out/xcodebuild.log" 2>&1
ditto "$out/DerivedData/Build/Products/Release/Sagrada.app" "$pkg/Sagrada.app"
for target in "$pkg/Sagrada.app" "$pkg/bin/sagrada"; do
    codesign --verify --deep --strict --all-architectures "$target"
    prefix="$out/$(basename "$target").cert"
    codesign -d --extract-certificates="$prefix" "$target"
    test "$(shasum -a 1 "${prefix}0" | awk '{print toupper($1)}')" = "$fingerprint"
done
for binary in "$pkg/Sagrada.app/Contents/MacOS/Sagrada" "$pkg/bin/sagrada"; do
    archs=" $(lipo -archs "$binary") "
    [[ $archs == *' arm64 '* && $archs == *' x86_64 '* ]] || { echo "Not universal: $binary" >&2; exit 1; }
    LC_ALL=C grep -aqF "$commit" "$binary"
done
cmp .agents/skills/sagrada/SKILL.md "$pkg/Sagrada.app/Contents/Resources/SKILL.md"
cp README.md LICENSE.txt CONTRIBUTING.md "$pkg/"
mkdir -p "$pkg/website" "$pkg/docs/assets" "$pkg/resources/assets.xcassets/appicon.appiconset"
cp website/README.md "$pkg/website/"
cp -R docs/assets/screenshots "$pkg/docs/assets/"
cp resources/assets.xcassets/appicon.appiconset/sagrada-256.png "$pkg/resources/assets.xcassets/appicon.appiconset/"
cp "docs/release-notes/$version.md" "$pkg/RELEASE-NOTES.md"
cp docs/config-examples/default-config.toml script/workspace-layout.sh "$pkg/config/"
# Keep relative links intact without shipping the full branding artwork.
cp -R docs/*.md docs/config-examples docs/release-notes docs/reference "$pkg/docs/"
cp -R vendor/jankyborders "$pkg/source/vendor/"
cp script/build-borders.sh "$pkg/source/script/"
./script/bundle-legal.sh "$pkg/legal"
cd "$out"
ditto -c -k --norsrc --keepParent "$name" "$name.zip"
shasum -a 256 "$name.zip" > "$name.zip.sha256"
shasum -a 256 -c "$name.zip.sha256"
echo "Signed $commit with $identity: $out/$name.zip"
