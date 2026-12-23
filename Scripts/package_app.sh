#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
args=(-c release --arch arm64 --arch x86_64)
swift build "${args[@]}"
bin=$(swift build "${args[@]}" --show-bin-path)
app="build/Full Bucket Downloader.app"
mkdir -p build
work=$(mktemp -d build/.package.XXXXXX)
trap 'rm -rf "$work"' EXIT
contents="$work/FullBucket.app/Contents"
res="$contents/Resources"
mkdir -p "$contents/MacOS" "$res" "$work/AppIcon.iconset"
cp "$bin/FullBucket" "$contents/MacOS/"
# Remove local source and object paths before signing the distribution binary.
strip -S -x "$contents/MacOS/FullBucket"
sparkle=.build/artifacts/sparkle/Sparkle
framework="$contents/Frameworks/Sparkle.framework"
ditto "$sparkle/Sparkle.xcframework/macos-arm64_x86_64/Sparkle.framework" "$framework"
cp "$sparkle/LICENSE" "$res/Sparkle-LICENSE.txt"
install_name_tool -add_rpath '@executable_path/../Frameworks' "$contents/MacOS/FullBucket"
sign() {
    codesign --force --options runtime --sign "${APP_IDENTITY:--}" "$1"
}
for helper in "$framework"/Versions/B/{XPCServices/*.xpc,Autoupdate,Updater.app}; do
    sign "$helper"
done
sign "$framework"
cp Catalog.json PackagePins.json PackagePins.sig "$res/"
cp LICENSE "$res/"
magick -size 1024x1024 xc:none -fill '#17252f' -draw 'roundrectangle 76,76 948,948 204,204' \
    -fill none -stroke '#69e4c8' -strokewidth 54 \
    -draw 'path "M220,450 L292,774 L732,774 L804,450 M220,470 L804,470"' \
    -stroke '#ffbf73' -draw 'path "M512,188 L512,620 M370,484 L512,626 L654,484"' "$work/icon.png"
for size in 16 32 128 256 512; do
    for scale in 1 2; do
        suffix=''
        if [[ "$scale" == 2 ]]; then suffix='@2x'; fi
        magick "$work/icon.png" -resize "$((size*scale))" "$work/AppIcon.iconset/icon_${size}x${size}${suffix}.png"
    done
done
iconutil -c icns "$work/AppIcon.iconset" -o "$res/AppIcon.icns"
cat > "$contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>FullBucket</string>
<key>CFBundleIdentifier</key><string>de.vanille-media.FullBucketDownloader</string>
<key>CFBundleName</key><string>Full Bucket Downloader</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundleDevelopmentRegion</key><string>en</string>
<key>CFBundleShortVersionString</key><string>1.1.0</string>
<key>CFBundleVersion</key><string>9</string>
<key>SUFeedURL</key><string>https://github.com/mickeyl/FullBucket/releases/latest/download/appcast.xml</string>
<key>SUPublicEDKey</key><string>X6BHbvA+EKZZB4DVd5MScHoD1mVTO9iWi/4IIttNEu8=</string>
<key>SUEnableAutomaticChecks</key><true/>
<key>SURequireSignedFeed</key><true/>
<key>SURequireFeedBundleIdentifier</key><true/>
<key>SUVerifyUpdateBeforeExtraction</key><true/>
<key>SUAllowsPackageUpdates</key><false/>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>LSFileQuarantineEnabled</key><true/>
<key>NSDownloadsFolderUsageDescription</key><string>Full Bucket Downloader saves plug-in packages in the Full Bucket Music folder in Downloads.</string>
</dict></plist>
PLIST
plutil -lint "$contents/Info.plist"
sign "$work/FullBucket.app"
codesign --verify --strict --deep "$work/FullBucket.app"
rm -rf "$app"
mv "$work/FullBucket.app" "$app"
file "$app/Contents/MacOS/FullBucket"
