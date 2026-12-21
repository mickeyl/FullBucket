# Full Bucket Downloader

I’m a big fan of [Björn Arlt’s plug-ins](https://www.fullbucket.de/music/vst.html). With so many fantastic instruments and effects to choose from, I ended up spending whole evenings comparing version numbers, downloading packages, and clicking through installers. I’d rather spend that time making music.

So I built a more convenient way to install and update Full Bucket Music plug-ins, at least on macOS. Full Bucket Downloader shows what’s installed, which updates are available, and exactly which version you’ll get. You can install a whole batch with one administrator prompt.

[**Download the macOS installer**](https://github.com/mickeyl/FullBucket/releases/latest) for macOS 14 or later (Apple silicon and Intel). Download the `.pkg` under **Assets** and open it to install Full Bucket Downloader in Applications.

Or install it with Homebrew:

```sh
brew install --cask mickeyl/formulae/fullbucket
```

Starting with 0.9.1, the downloader checks for its own updates via [Sparkle](https://sparkle-project.org/). Choose **Check for Updates…** in the application menu to check now, or disable automatic checks in Settings. Version 0.9.0 requires one manual upgrade. The app checks for plug-in updates separately.

![Full Bucket Downloader showing installed plug-ins and available updates on macOS](Documentation/FullBucket.png)

*The screenshot shows an earlier German build. The current app is in English.*

## Install or update plug-ins

1. Choose a package in the top-right corner. The default VST2/VST3/AU package has a resizable interface. The N variant uses fixed-size windows for older Macs. CLAP and AAX come as separate packages.
2. Close your DAW and any other plug-in hosts. Open **Updates** and choose **Install Updates** to update everything listed. To pick individual plug-ins, check their boxes and choose **Install Selected**. For a download without installation, open the arrow menu and choose **Download Only**.
3. Review the destination paths and license terms for each package. Once you accept the terms, macOS asks for administrator permission once for the batch. The app then checks the bundle ID and version of each installed component.

Packages are saved in `~/Downloads/Full Bucket Music`. The app can reuse a previous download if its checksum matches. It keeps existing downloads intact. The modern and N variants can replace each other’s plug-in files, and a package may add formats you haven’t installed before.

**This is an unofficial installer.** Björn Arlt (fullbucket.de) does not provide support for it. If you have trouble, contact [mickeyl](https://github.com/mickeyl) or [open a GitHub issue](https://github.com/mickeyl/FullBucket/issues/new).

## How package verification works

Packages come directly from Full Bucket Music. This project maintains a list of SHA-256 checksums and installation paths for reviewed packages. A matching checksum confirms that the file matches the reviewed copy. It does not authenticate the publisher. New or changed packages remain available for download while they await review. See also [Björn’s installation guide](https://www.fullbucket.de/music/mac.html).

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

Save original packages in a local directory as `<key>.pkg`, using each package’s key from the catalog. Run `python3 Scripts/audit_packages.py DIRECTORY > candidates.json` to inspect package structure, destinations, scripts, and bundle versions. Check the source, all reported exceptions, and the diff before updating `PackagePins.json`. Run `FBM_AUDIT_DIR=DIRECTORY swift test` to verify the local packages and read their license files.

## License

The source code is licensed under the [GNU General Public License, version 3](LICENSE) (SPDX `GPL-3.0-only`). The downloader contains no Full Bucket Music plug-ins. It fetches packages and thumbnails from [Full Bucket Music](https://www.fullbucket.de/music/vst.html). The plug-ins are subject to their own license terms. Their names and artwork, including the plug-in interfaces shown in the screenshot, remain the property of their respective owners and are outside the scope of this GPL license.
