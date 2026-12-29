import Foundation
import CryptoKit
import Testing
@testable import FullBucket

private let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

private func read<T: Decodable>(_ name: String, as type: T.Type) throws -> T {
    try JSONDecoder().decode(type, from: Data(contentsOf: root.appending(path: name)))
}

@Test func formatSelection() throws {
    #expect(Formats.modern.toggling(.auN) == [.vst, .vst3, .auN])
    #expect(Formats.legacy.toggling(.vst) == [.vst, .auN])
    #expect(Formats.modern.toggling(.vst) == [.vst3, .au])
    let products = try read("Catalog.json", as: [Product].self)
    let pins = try read("PackagePins.json", as: [String: PackagePin].self)
    let blooo = try #require(products.first { $0.id == "blooo" })
    let downloads = blooo.downloads([.vst3, .au, .clap], pins: pins)
    #expect(downloads.map(\.variant) == [.modern, .clap])
    #expect(downloads.map(\.formats) == [[.vst3, .au], .clap])
    #expect(blooo.downloads([], pins: pins).isEmpty)
    let sequencair = try #require(products.first { $0.id == "sequencair" })
    #expect(sequencair.downloads([.vst3, .au], pins: pins).map(\.name) == ["SequencAir · VST3 · App (no AU)"])
    #expect(sequencair.downloads(.vst3, pins: pins).map(\.label) == ["VST3"])
    #expect(blooo.downloads(.au, pins: pins).map(\.label) == ["AU"])
    let pin = try #require(pins[downloads[0].package.key])
    #expect(pin.targets(downloads[0].formats, .modern).map(\.path).allSatisfy { !$0.hasSuffix(".vst") })
    // every pinned bundle must belong to exactly one selectable format
    for product in products {
        for (variant, package) in product.packages {
            let pin = try #require(pins[package.key])
            #expect(pin.targets(variant.formats, variant).count == pin.targets.count, "\(package.key)")
        }
    }
}

@Test func missingFormatIsReported() throws {
    let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let pins = try read("PackagePins.json", as: [String: PackagePin].self)
    let item = try #require(try read("Catalog.json", as: [Product].self).first { $0.id == "blooo" })
    let version = try #require(item.packages[.modern]?.version)
    let contents = folder.appending(path: "Audio/Plug-Ins/VST3/Blooo.vst3/Contents")
    try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
    try PropertyListEncoder().encode(["CFBundleIdentifier": "de.fullbucket.vst3.Blooo", "CFBundleShortVersionString": version])
        .write(to: contents.appending(path: "Info.plist"))
    let inventory = Inventory(roots: [folder], applicationRoot: folder, pins: pins)
    #expect(inventory.status(item, .vst3)?.missing.isEmpty == true)
    #expect(inventory.status(item, [.vst3, .clap])?.missing == .clap)
    #expect(inventory.status(item, .clap) == nil)
}

@Test func choicesFollowFormats() throws {
    let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    func write(_ path: String, _ text: String) throws {
        let file = folder.appending(path: path)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: file)
    }
    try write("Distribution", """
    <installer-gui-script>
    <choice id="au"><pkg-ref id="a"/></choice><choice id="vst"><pkg-ref id="v"/></choice><choice id="wav"><pkg-ref id="w"/></choice>
    <pkg-ref id="a">#X%20AU.pkg</pkg-ref><pkg-ref id="v">#V.pkg</pkg-ref><pkg-ref id="w">#W.pkg</pkg-ref>
    </installer-gui-script>
    """)
    try write("X AU.pkg/PackageInfo", #"<pkg-info install-location="/"><bundle path="./Library/X.component"/></pkg-info>"#)
    try write("V.pkg/PackageInfo", #"<pkg-info install-location="/Library"><bundle path="./X.vst"/></pkg-info>"#)
    try write("W.pkg/PackageInfo", #"<pkg-info install-location="/"/>"#)
    let all: Set = ["/Library/X.component", "/Library/X.vst"]
    #expect(try Installer.excludedChoices(folder, wanted: ["/Library/X.component"], all: all) == ["vst"])
    // refuse rather than install an unwanted format
    #expect(throws: InstallError.self) {
        try Installer.excludedChoices(folder, wanted: ["/Library/X.vst"], all: all.union(["/Library/Y.vst3"]))
    }
    #expect(throws: Failure.self) { try Installer.choiceChanges(["x' ; id"]) }
}

@Test func scriptStagesChoices() throws {
    let folder = URL(filePath: "/private/tmp/FullBucket-" + UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: folder) }
    let file = folder.appending(path: UUID().uuidString + ".pkg")
    let data = Data("fixture".utf8)
    try data.write(to: file)
    try Site.quarantine(file)
    let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    let pin = PackagePin(product: "test", version: "1", sha256: digest, license: "license.txt", targets: [])
    let item = Prepared(name: "Test", id: "test", file: file, pin: pin, terms: "Terms", excludedChoices: ["choice_1"])
    let command = "/usr/sbin/installer -pkg \"$stage/0.pkg\" -target / -verboseR -applyChoiceChangesXML \"$stage/0.xml\""
    let original = try Installer.script([item])
    try #require(original.contains(command))
    let script = original.replacing(command, with: "/usr/bin/plutil -extract 0.choiceIdentifier raw \"$stage/0.xml\" | /usr/bin/grep -qx choice_1")
    try #require(!script.contains("/usr/sbin/installer"))
    let output = try Installer.run("/usr/bin/osascript", ["-e", "on run argv\n do shell script (item 1 of argv)\nend run", script])
    #expect(output.contains("0 ok"))
}

// asks the real installer to evaluate the choices, WITHOUT installing
@Test(arguments: [Formats.vst, .vst3, .au, [.vst3, .au], .vstN, .auN, .clap, .aax])
func installerHonorsChoices(formats: Formats) async throws {
    guard let path = ProcessInfo.processInfo.environment["FBM_CHOICES_DIR"] else { return }
    let pins = try read("PackagePins.json", as: [String: PackagePin].self)
    for product in try read("Catalog.json", as: [Product].self) {
        for item in product.downloads(formats, pins: pins) {
            let source = URL(filePath: path).appending(path: item.package.key + ".pkg")
            guard FileManager.default.fileExists(atPath: source.path) else { continue }
            let folder = URL(filePath: "/private/tmp/FullBucket-" + UUID().uuidString)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
            defer { try? FileManager.default.removeItem(at: folder) }
            let pin = try #require(pins[item.package.key])
            let targets = pin.targets(item.formats, item.variant)
            let prepared: Prepared
            do {
                prepared = try await Installer.prepare(product, package: item.package, pin: pin, source: source, directory: folder, targets: targets)
            } catch let error as InstallError where error.message.hasPrefix("A newer version") {
                if ProcessInfo.processInfo.environment["FBM_STRICT_REVIEW"] == "1" { throw error }
                continue
            }
            #expect(prepared.pin.targets.count == targets.count)
            _ = try Installer.script([prepared])
            if prepared.excludedChoices.isEmpty { continue }
            let changes = folder.appending(path: "changes.xml")
            try Data(Installer.choiceChanges(prepared.excludedChoices).utf8).write(to: changes)
            let output = try Installer.run("/usr/sbin/installer", ["-pkg", prepared.file.path, "-target", "/",
                                                                    "-showChoicesAfterApplyingChangesXML", changes.path])
            let start = try #require(output.range(of: "<?xml"))
            let plist = try PropertyListSerialization.propertyList(from: Data(output[start.lowerBound...].utf8), format: nil)
            let deselected = try #require(plist as? [[String: Any]]).filter {
                $0["choiceAttribute"] as? String == "selected" && $0["attributeSetting"] as? Int == 0
            }.compactMap { $0["choiceIdentifier"] as? String }
            #expect(Set(deselected) == Set(prepared.excludedChoices), "\(item.package.key)")
            print("CHECKED", item.package.key, formats.label, prepared.excludedChoices)
        }
    }
}

@Test func partialInstallationKeepsProductSelected() throws {
    let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
    let pins = try read("PackagePins.json", as: [String: PackagePin].self)
    let products = try read("Catalog.json", as: [Product].self)
    let item = try #require(products.first { $0.id == "blooo" })
    let downloads = item.downloads([.vst3, .clap], pins: pins)
    try #require(downloads.count == 2)
    let packages = try downloads.map { download in
        let key = download.package.key
        return try Prepared(name: download.name, id: key, file: folder, pin: #require(pins[key]), terms: "")
    }
    let partial = Review(directory: folder, packages: [packages[0]], skipped: [downloads[1]])
    #expect(partial.completedProducts(failures: [:]).isEmpty)
    let full = Review(directory: folder, packages: packages, skipped: [])
    #expect(full.completedProducts(failures: [packages[0].id: "Failed"]).isEmpty)
    #expect(full.completedProducts(failures: [:]) == [item.id])
}
