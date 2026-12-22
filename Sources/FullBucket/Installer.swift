import AppKit
import CryptoKit

struct PackagePin: Decodable, Sendable {
    struct Target: Decodable, Sendable {
        let path: String
        let identifier: String
        let version: String

        func matches(root: URL) -> Bool {
            let url = root.appending(path: path).appending(path: "Contents/Info.plist")
            guard let info = NSDictionary(contentsOf: url) else { return false }
            return info["CFBundleIdentifier"] as? String == identifier &&
                info["CFBundleShortVersionString"] as? String == version
        }
    }

    let product: String
    let version: String
    let sha256: String
    let license: String
    let targets: [Target]

    static let bundled: [String: PackagePin] = {
        guard let url = Bundle.main.url(forResource: "PackagePins", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let pins = try? JSONDecoder().decode([String: PackagePin].self, from: data) else { return [:] }
        return pins
    }()

    var primaryVersion: String { targets.first?.version ?? version }

    func accepts(_ data: Data) -> Bool {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() == sha256
    }
}

extension PackageInfo {
    var installedVersion: String { PackagePin.bundled[key]?.primaryVersion ?? version }
}

struct Prepared: Identifiable, Sendable {
    let name: String
    let id: String
    let file: URL
    let pin: PackagePin
    let terms: String
    var excludedChoices: [String] = []
}

struct Review: Identifiable, Sendable {
    let id = UUID()
    let directory: URL
    let packages: [Prepared]
    let skipped: [Download]

    var skippedNames: String { skipped.map(\.name).joined(separator: ", ") }

    func completedProducts(failures: [String: String]) -> Set<String> {
        var incomplete = Set(skipped.map(\.item.id))
        for package in packages where failures[package.id] != nil {
            incomplete.insert(package.pin.product)
        }
        return Set(packages.map(\.pin.product)).subtracting(incomplete)
    }

    func cleanUp() { try? FileManager.default.removeItem(at: directory) }
}

struct InstallError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
    init(_ message: String) { self.message = message }
}

enum Installer {
    static func prepare(_ item: Product, package: PackageInfo, pin: PackagePin, source: URL,
                        directory: URL, targets: [PackagePin.Target]? = nil, name: String? = nil) async throws -> Prepared {
        guard pin.product == item.id, pin.version == package.version, !pin.targets.isEmpty,
              ["license.txt", "license.rtf"].contains(pin.license) else { throw Failure.package }
        let targets = targets ?? pin.targets
        guard !targets.isEmpty else { throw Failure.package }
        for target in targets {
            let path = URL(filePath: target.path).appending(path: "Contents/Info.plist")
            if let info = NSDictionary(contentsOf: path),
               let installed = info["CFBundleShortVersionString"] as? String,
               installed.compare(target.version, options: .numeric) == .orderedDescending {
                throw InstallError("A newer version is already installed at " + target.path + " (" + installed + ")")
            }
        }
        let bytes = try Data(contentsOf: source)
        guard pin.accepts(bytes) else {
            throw InstallError("The SHA-256 checksum does not match the reviewed package.")
        }
        let file = directory.appending(path: UUID().uuidString + ".pkg")
        try bytes.write(to: file, options: .withoutOverwriting)
        try Site.quarantine(file)
        let expanded = directory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: expanded) }
        _ = try run("/usr/sbin/pkgutil", ["--expand", file.path, expanded.path])
        let license = try Data(contentsOf: expanded.appending(path: "Resources/en.lproj/" + pin.license))
        let terms: String?
        if pin.license == "license.rtf" {
            terms = NSAttributedString(rtf: license, documentAttributes: nil)?.string
        } else {
            terms = String(data: license, encoding: .utf8) ?? String(data: license, encoding: .isoLatin1)
        }
        guard let terms, !terms.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw InstallError("Couldn’t read the license.")
        }
        let excluded = targets.count == pin.targets.count ? [] :
            try excludedChoices(expanded, wanted: Set(targets.map(\.path)), all: Set(pin.targets.map(\.path)))
        let selection = PackagePin(product: pin.product, version: pin.version, sha256: pin.sha256,
                                   license: pin.license, targets: targets)
        return Prepared(name: name ?? item.name, id: package.key, file: file, pin: selection, terms: terms,
                        excludedChoices: excluded)
    }

    // Choices without plug-ins, such as FBVC's shared WAV files, stay selected.
    static func excludedChoices(_ expanded: URL, wanted: Set<String>, all: Set<String>) throws -> [String] {
        func xml(_ path: String) throws -> XMLDocument {
            try XMLDocument(contentsOf: expanded.appending(path: path), options: .nodeLoadExternalEntitiesNever)
        }
        let distribution = try xml("Distribution")
        var files = [String: String]()
        for case let ref as XMLElement in try distribution.nodes(forXPath: "/*/pkg-ref") {
            guard let id = ref.attribute(forName: "id")?.stringValue,
                  let file = ref.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines).removingPercentEncoding,
                  file.hasPrefix("#") else { continue }
            files[id] = String(file.dropFirst())
        }
        var excluded = [String]()
        var remaining = all.subtracting(wanted)
        for case let choice as XMLElement in try distribution.nodes(forXPath: "//choice") {
            var paths = Set<String>()
            for ref in choice.elements(forName: "pkg-ref") {
                guard let id = ref.attribute(forName: "id")?.stringValue, let file = files[id],
                      let info = try xml(file + "/PackageInfo").rootElement(),
                      let location = info.attribute(forName: "install-location")?.stringValue else { throw Failure.package }
                for node in try info.nodes(forXPath: "bundle/@path | bundle-version/bundle/@path") {
                    paths.insert(URL(filePath: location).appending(path: node.stringValue ?? "").standardized.path)
                }
            }
            let unwanted = paths.intersection(all).subtracting(wanted)
            if unwanted.isEmpty { continue }
            guard paths.isDisjoint(with: wanted), let id = choice.attribute(forName: "id")?.stringValue else {
                throw InstallError("This package can’t install the selected formats separately.")
            }
            excluded.append(id)
            remaining.subtract(unwanted)
        }
        guard remaining.isEmpty else { throw InstallError("This package can’t install the selected formats separately.") }
        return excluded
    }

    static func choiceChanges(_ excluded: [String]) throws -> String {
        let entries = try excluded.map { id in
            guard id.wholeMatch(of: /[A-Za-z0-9_.-]+/) != nil else { throw Failure.package }
            return "<dict><key>choiceIdentifier</key><string>\(id)</string><key>choiceAttribute</key><string>selected</string><key>attributeSetting</key><integer>0</integer></dict>"
        }
        return "<plist version=\"1.0\"><array>" + entries.joined() + "</array></plist>"
    }

    // Only the generated staging path, a validated digest and validated choice IDs enter the shell.
    // Product names, licenses and server-supplied filenames never enter it.
    static func script(_ packages: [Prepared], channel: InstallationChannel = InstallationChannel()) throws -> String {
        var lines = [#"""
        set -eu
        set -o pipefail
        channel='\#(channel.name)'
        report() {
            /usr/bin/notifyutil -z 0 -s "$channel" "$1" -p "$channel" >/dev/null 2>&1 || :
        }
        report_percentages() {
            last=0
            while IFS= read -r line; do
                case "$line" in
                    installer:%*) percent=${line#installer:%}; percent=${percent%%.*} ;;
                    *) continue ;;
                esac
                case "$percent" in ''|*[!0-9]*) continue ;; esac
                if [ "$percent" -gt "$last" ] && [ "$percent" -lt 100 ]; then
                    report "$(($1 + percent))"
                    last=$percent
                fi
            done
        }
        umask 077
        export PATH=/usr/bin:/bin:/usr/sbin:/sbin
        unset PERL5LIB PERL5OPT PERLLIB
        stage=$(/usr/bin/mktemp -d /private/tmp/FullBucket.XXXXXXXX)
        trap '/bin/rm -rf "$stage"' EXIT
        cd "$stage"
        """#]
        for (index, package) in packages.enumerated() {
            let path = package.file.path
            guard path.wholeMatch(of: #/\/private\/tmp\/FullBucket-[A-F0-9-]+\/[A-F0-9-]+\.pkg/#) != nil,
                  package.pin.sha256.wholeMatch(of: /[0-9a-f]{64}/) != nil else { throw Failure.package }
            let choices = package.excludedChoices.isEmpty ? "" : " -applyChoiceChangesXML \"$stage/\(index).xml\""
            let changes = try package.excludedChoices.isEmpty ? "" :
                " &&\n   /usr/bin/printf '%s' '\(choiceChanges(package.excludedChoices))' > '\(index).xml'"
            lines.append("""
            report '\(index * 100)'
            if /bin/cp '\(path)' '\(index).pkg' &&
               /usr/bin/xattr -p com.apple.quarantine '\(index).pkg' >/dev/null &&
               echo '\(package.pin.sha256)  \(index).pkg' | /usr/bin/shasum -a 256 -c - >/dev/null\(changes)
            then
                if /usr/sbin/installer -pkg "$stage/\(index).pkg" -target / -verboseR\(choices) 2>&1 | report_percentages '\(index * 100)'
                then echo '\(index) ok'
                else echo '\(index) install'
                fi
            else echo '\(index) integrity'
            fi
            """)
        }
        return lines.joined(separator: "\n")
    }

    static func install(_ packages: [Prepared],
                        progress: @escaping @MainActor @Sendable (Int) -> Void) async throws -> [String: String] {
        let channel = InstallationChannel()
        let token = try channel.observe(progress)
        defer { InstallationChannel.stop(token) }
        let authorization = """
        on run argv
            do shell script (item 1 of argv) with administrator privileges with prompt "Full Bucket Downloader needs your permission to install the selected packages."
        end run
        """
        let output = try run("/usr/bin/osascript", ["-e", authorization, try script(packages, channel: channel)])
        return verify(packages, output: output, root: URL(filePath: "/"))
    }

    static func verify(_ packages: [Prepared], output: String, root: URL) -> [String: String] {
        var errors: [String: String] = [:]
        let results = Set(output.split(whereSeparator: \.isNewline).map(String.init))
        for (i, package) in packages.enumerated() {
            guard results.contains("\(i) ok") else {
                errors[package.id] = results.contains("\(i) integrity") ? "File verification failed." :
                    "Installation failed. See /var/log/install.log for details."
                continue
            }
            let missing = package.pin.targets.filter { !$0.matches(root: root) }
            if !missing.isEmpty {
                errors[package.id] = "Check the version or bundle ID of " + missing.map { URL(filePath: $0.path).lastPathComponent }.joined(separator: ", ")
            }
        }
        return errors
    }

    static func run(_ executable: String, _ arguments: [String]) throws -> String {
        let process = Process()
        let pipe = Pipe()
        process.executableURL = URL(filePath: executable)
        process.arguments = arguments
        process.standardOutput = pipe
        process.standardError = pipe
        try process.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        let result = String(decoding: data, as: UTF8.self)
        guard process.terminationStatus == 0 else {
            if result.contains("(-128)") { throw CancellationError() }
            throw InstallError(String(result.prefix(350)))
        }
        return result
    }
}
