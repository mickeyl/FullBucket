#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
Scripts/package_app.sh
app="build/Full Bucket Downloader.app"
version=$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")
number=$(plutil -extract CFBundleVersion raw "$app/Contents/Info.plist")
stage=$(mktemp -d build/.installer.XXXXXXXX)
trap 'rm -rf "$stage"' EXIT
mkdir "$stage/root" "$stage/resources"
ditto "$app" "$stage/root/Full Bucket Downloader.app"
pkgbuild --analyze --root "$stage/root" "$stage/components.plist"
plutil -replace 0.BundleIsRelocatable -bool NO "$stage/components.plist"
pkgbuild --root "$stage/root" --component-plist "$stage/components.plist" \
    --identifier de.vanille-media.FullBucketDownloader.pkg --version "$version.$number" \
    --install-location /Applications --ownership recommended "$stage/FullBucket.pkg"
cat > "$stage/resources/Welcome.html" <<'HTML'
<!doctype html>
<html lang="en"><head><meta charset="utf-8">
<style>body { font: 13px -apple-system, sans-serif; line-height: 1.45 } h1 { font-size: 19px }</style>
</head><body>
<h1>Full Bucket Downloader</h1>
<p>Find, install, and update Full Bucket Music plug-ins on your Mac.</p>
<p>This installer adds Full Bucket Downloader to your Applications folder. Open the app to choose which plug-ins to install. You can review each package and its license before authorizing the batch.</p>
<p>This is an unofficial installer. Björn Arlt (fullbucket.de) does not provide support for it. For help, contact <a href="https://github.com/mickeyl">mickeyl</a> or <a href="https://github.com/mickeyl/FullBucket/issues/new">open a GitHub issue</a>.</p>
</body></html>
HTML
cat > "$stage/Distribution.xml" <<'XML'
<installer-gui-script minSpecVersion="2">
    <title>Full Bucket Downloader</title>
    <welcome file="Welcome.html" mime-type="text/html"/>
    <options customize="never" hostArchitectures="arm64,x86_64"/>
    <domains enable_localSystem="true" enable_anywhere="false" enable_currentUserHome="false"/>
    <volume-check><allowed-os-versions><os-version min="14.0"/></allowed-os-versions></volume-check>
    <choices-outline><line choice="app"/></choices-outline>
    <choice id="app" title="Full Bucket Downloader" visible="false">
        <pkg-ref id="de.vanille-media.FullBucketDownloader.pkg"/>
    </choice>
    <pkg-ref id="de.vanille-media.FullBucketDownloader.pkg">FullBucket.pkg</pkg-ref>
</installer-gui-script>
XML
args=()
if [[ -n "${INSTALLER_IDENTITY:-}" ]]; then args=(--sign "$INSTALLER_IDENTITY" --timestamp); fi
productbuild --distribution "$stage/Distribution.xml" --resources "$stage/resources" \
    --package-path "$stage" ${args[@]+"${args[@]}"} "build/FullBucketDownloader-$version-build$number.pkg"
