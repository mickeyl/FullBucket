# Full Bucket Downloader

I’m a big fan of [Björn Arlt’s plug-ins](https://www.fullbucket.de/music/vst.html). With so many fantastic instruments and effects to choose from, I ended up spending whole evenings comparing version numbers, downloading packages, and clicking through installers. I’d rather spend that time making music.

So I built a more convenient way to install and update Full Bucket Music plug-ins, at least on macOS. Full Bucket Downloader shows what’s installed, which updates are available, and exactly which version you’ll get. You can install a whole batch with one administrator prompt.

## Install Full Bucket Downloader

Requires macOS 14 or later on Apple silicon or Intel. Open the `.pkg` under **Assets** in the [latest release](https://github.com/mickeyl/FullBucket/releases/latest), or install from my Homebrew tap with

```sh
brew trust --cask mickeyl/formulae/fullbucket
brew install --cask mickeyl/formulae/fullbucket
```

## Update the downloader

**Coming from 0.9.0?** Run the [latest installer](https://github.com/mickeyl/FullBucket/releases/latest) once to enable self-updates.

From 0.9.1 onwards, [Sparkle](https://sparkle-project.org/) automatically checks for signed app updates and asks before installing them. Choose **Full Bucket Downloader → Check for Updates…** to check immediately. You can turn off automatic checks in **Settings**.

The **Updates** tab is for plug-ins. To see what's changed in the downloader itself, read the [changelog](CHANGELOG.md).

![Full Bucket Downloader 1.1.2 showing the plug-in catalog with VST2, VST3 and AU selected](Documentation/FullBucket.png)

## Install or update plug-ins

1. Choose the formats you want in the top-right corner: VST2, VST3, AU, VST2 N, AU N, CLAP or AAX. The app fetches the packages it needs and installs only those formats. The N builds use fixed-size windows for older Macs and replace the regular build of the same format, so you can pick only one of the two. Deselecting a format doesn’t remove installed plug-ins, but the app stops checking them for updates.
2. Close your DAW and any other plug-in hosts. Open **Updates** and choose **Install Updates** to update everything listed. To pick individual plug-ins, check their boxes and choose **Install Selected**. For a download without installation, open the arrow menu and choose **Download Only**.
3. Review the destination paths and license terms for each package. Once you accept the terms, macOS asks for administrator permission once for the batch. The app then checks the bundle ID and version of each installed component.

Packages are saved in `~/Downloads/Full Bucket Music`. The app can reuse a previous download if its checksum matches. It keeps existing downloads intact. Updating a plug-in also installs any selected formats you don’t have yet.

**This is an unofficial installer.** Björn Arlt (fullbucket.de) does not provide support for it. If you have trouble, contact [mickeyl](https://github.com/mickeyl) or [open a GitHub issue](https://github.com/mickeyl/FullBucket/issues/new).

## How package verification works

Packages come directly from Full Bucket Music. This project maintains a list of SHA-256 checksums and installation paths for reviewed packages. A matching checksum confirms that the file matches the reviewed copy. It does not authenticate the publisher. New or changed packages remain available for download while they await review. See also [Björn’s installation guide](https://www.fullbucket.de/music/mac.html).

On launch and when you press ⌘R, the app checks GitHub for a signed list of reviewed packages. New reviews can enable **Install** without a downloader update. The app verifies the Ed25519 signature, revision and SHA-256 digest before accepting a new list. If the network is unavailable or verification fails, it keeps the last verified list. A signed copy ships with the app for offline use.

The app checks each package before displaying its license and checks it again in a private temporary directory after authorization. The macOS quarantine flag stays in place. The macOS installer processes each package separately. If one fails, earlier successful installations remain in place.

At launch, the app checks the catalog and fetches the product pages for new or updated plug-ins. Press ⌘R to refresh all product pages. The app keeps the last complete catalog locally. It identifies installed plug-ins by bundle ID, name, and version in the standard plug-in folders under `/Library` and `~/Library`. Unusual names or multiple copies can affect detection.

## Build and test

You’ll need macOS 14 or later, Swift 6.2+, Xcode, and ImageMagick to generate the app icon. Swift Package Manager fetches the open-source Sparkle framework. Its license and third-party notices are included in the app bundle.

- `make run` builds and launches the universal app for Apple silicon and Intel Macs.
- `make app` creates the app bundle in `build/` with an ad hoc signature by default.
- `Scripts/package_installer.sh` builds a macOS installer package. Set `APP_IDENTITY` and `INSTALLER_IDENTITY` to sign the app and package for distribution. Notarization is a separate step.
- `make test` runs offline. The installation test uses stand-in commands and requires no administrator privileges.
- `FBM_LIVE=1 swift test` also checks the live catalog and downloads FB-7999 to a temporary directory.
- `FBM_LIVE=1 FBM_EXPORT="$PWD/Catalog.json" swift test` refreshes the bundled catalog.

### Publish a downloader update

Bump both version fields in `Scripts/package_app.sh`. Build the signed installer, notarize the PKG and the zipped app separately, and staple the tickets to the PKG and app. Run `Scripts/package_update.sh` to archive the stapled app and generate a signed feed in `build/updates/<version>/`. The script uses the Sparkle key in the macOS Keychain under the app bundle identifier. Keep a secure backup of that key.

Attach the PKG, ZIP and `appcast.xml` to the same GitHub release tagged `v<version>` before marking it latest. The latest release always needs the feed. Use that exact ZIP and its SHA-256 for the Homebrew cask. Forks distributing their own builds must replace the bundle identifier, feed and download URLs, and Sparkle public key.

### Review new packages

The [optional Docker monitor](Monitor/README.md) checks for updates every six hours and emails the maintainer. On macOS, run `make check-updates` to inspect new packages or `make approve-updates` to review, test, sign and publish them. Only the Mac holds the signing key.

Save original packages in a local directory as `<key>.pkg`, using each package’s key from the catalog. Run `python3 Scripts/audit_packages.py DIRECTORY > candidates.json` to inspect package structure, destinations, scripts, and bundle versions. Check the source, all reported exceptions, and the diff before updating `PackagePins.json`. Run `FBM_AUDIT_DIR=DIRECTORY swift test` to verify the local packages and read their license files. Run `FBM_CHOICES_DIR=DIRECTORY swift test` to check that macOS can install their formats separately. Neither test installs anything.

### Publish reviewed package metadata

Update the catalog snapshot and merge only reviewed entries into `PackagePins.json`. The file is a complete list, so preserve existing entries unless you intend to withdraw a package. Run `Scripts/sign_metadata.sh` from an up-to-date checkout of `master`. It increments the revision and signs a manifest containing the SHA-256 digest of the exact JSON bytes. Run `swift test`, then commit and push `PackagePins.sig`, `PackagePins.json` and `Catalog.json` together. Run `FBM_LIVE_METADATA=1 swift test --filter liveMetadata` to check GitHub after publication. If GitHub still serves an older copy, retry after its cache expires.

The metadata key is separate from the Sparkle app update key. Back up the Keychain entry for `de.vanille-media.FullBucketDownloader.metadata` securely. Forks publishing their own metadata should generate a separate key with Sparkle’s `generate_keys --account <account>`, update the account in the script and replace the public key and URL in `PackageMetadata.swift`. Never commit private keys.

## License

The source code is licensed under the [GNU General Public License, version 3](LICENSE) (SPDX `GPL-3.0-only`). The downloader contains no Full Bucket Music plug-ins. It fetches packages and thumbnails from [Full Bucket Music](https://www.fullbucket.de/music/vst.html). The plug-ins are subject to their own license terms. Their names and artwork, including the plug-in interfaces shown in the screenshot, remain the property of their respective owners and are outside the scope of this GPL license.
