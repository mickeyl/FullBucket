#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

account=de.vanille-media.FullBucketDownloader.metadata
tools=.build/artifacts/sparkle/Sparkle/bin
key=$("$tools/generate_keys" --account "$account" -p)
[[ -n "$key" ]] && grep -Fq "\"$key\"" Sources/FullBucket/PackageMetadata.swift || {
    echo 'Metadata signing key mismatch.' >&2
    exit 1
}
revision=1
if [[ -f PackagePins.sig ]]; then
    previous=$(sed -n '2p' PackagePins.sig)
    [[ "$previous" =~ ^[1-9][0-9]*$ ]] || exit 1
    revision=$((previous + 1))
fi
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
printf 'FullBucket-Pins-v1\n%d\n%s\n' "$revision" "$(shasum -a 256 PackagePins.json | cut -d' ' -f1)" > "$stage/manifest"
signature=$("$tools/sign_update" --account "$account" -p "$stage/manifest")
printf '%s\n' "$signature" > "$stage/signature"
cat "$stage/manifest" "$stage/signature" > "$stage/PackagePins.sig"
mv "$stage/PackagePins.sig" PackagePins.sig
