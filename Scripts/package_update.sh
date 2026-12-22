#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

app="build/Full Bucket Downloader.app"
info="$app/Contents/Info.plist"
version=$(plutil -extract CFBundleShortVersionString raw "$info")
account=$(plutil -extract CFBundleIdentifier raw "$info")
tools=.build/artifacts/sparkle/Sparkle/bin
out="build/updates/$version"
zip="FullBucketDownloader-$version.zip"

codesign --verify --strict --deep "$app"
xcrun stapler validate "$app"
if [[ $("$tools/generate_keys" --account "$account" -p) != "$(plutil -extract SUPublicEDKey raw "$info")" ]]; then
    echo "The Sparkle signing key does not match this app." >&2
    exit 1
fi

mkdir -p build/updates
stage=$(mktemp -d build/updates/.stage.XXXXXXXX)
trap 'rm -rf "$stage"' EXIT
ditto -c -k --keepParent "$app" "$stage/$zip"
if [[ -f "Documentation/Updates/$version.html" ]]; then
    cp "Documentation/Updates/$version.html" "$stage/${zip%.zip}.html"
fi
"$tools/generate_appcast" --embed-release-notes --account "$account" --download-url-prefix \
    "https://github.com/mickeyl/FullBucket/releases/download/v$version/" "$stage"
"$tools/sign_update" --account "$account" --verify "$stage/appcast.xml"
signature=$(xmllint --xpath 'string(//enclosure/@*[local-name()="edSignature"])' "$stage/appcast.xml")
"$tools/sign_update" --account "$account" --verify "$stage/$zip" "$signature"

mkdir -p "$out"
mv "$stage/$zip" "$stage/appcast.xml" "$out/"
shasum -a 256 "$out/$zip"
