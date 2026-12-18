import Foundation
import CryptoKit
import Testing
@testable import FullBucket

private let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

private func read<T: Decodable>(_ name: String, as type: T.Type) throws -> T {
    try JSONDecoder().decode(type, from: Data(contentsOf: root.appending(path: name)))
}

@Test func pinnedCatalog() throws {
    let products = try read("Catalog.json", as: [Product].self)
    let pins = try read("PackagePins.json", as: [String: PackagePin].self)
    #expect(pins.count == products.reduce(0) { $0 + $1.packages.count })
    for product in products {
        for package in product.packages.values {
            let pin = try #require(pins[package.key])
            #expect(pin.product == product.id)
            #expect(pin.version == package.version)
            #expect(pin.sha256.wholeMatch(of: /[0-9a-f]{64}/) != nil)
            #expect(!pin.targets.isEmpty)
            #expect(pin.targets.allSatisfy { $0.path.hasPrefix("/Library/") || $0.path == "/Applications/SequencAir.app" })
        }
    }
    #expect(pins["fb02_1.1.1_mac"]?.primaryVersion == "1.1.2")
    #expect(pins["modulair_1_2_4_mac"]?.primaryVersion == "1.2.3")
}

@Test func stagedBatchWithoutElevation() throws {
    let folder = URL(filePath: "/private/tmp/FullBucket-" + UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: folder) }
    let bytes = Data("test payload".utf8)
    let digest = SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
    let target = PackagePin.Target(path: "/Library/Test.vst3", identifier: "de.fullbucket.test", version: "1.0")
    let pin = PackagePin(product: "test", version: "1.0", sha256: digest, license: "license.txt", targets: [target])
    func fixture(_ key: String) throws -> Prepared {
        let url = folder.appending(path: UUID().uuidString + ".pkg")
        try bytes.write(to: url)
        try Site.quarantine(url)
        return Prepared(name: "Test", id: key, file: url, pin: pin, terms: "Terms")
    }
    let batch = try [fixture("ok"), fixture("changed"), fixture("failed")]
    try Data("tampered".utf8).write(to: batch[1].file)
    try Site.quarantine(batch[1].file)
    let script = try Installer.script(batch)
    let testScript = script.replacing("/usr/sbin/installer -pkg \"$stage/0.pkg\" -target /", with: "/usr/bin/true")
        .replacing("/usr/sbin/installer", with: "/usr/bin/false")
    #expect(!testScript.contains("/usr/sbin/installer"))
    let output = try Installer.run("/usr/bin/osascript", ["-e", "on run argv\n do shell script (item 1 of argv)\nend run", testScript])
    #expect(output.contains("0 ok"))
    #expect(output.contains("1 integrity"))
    #expect(output.contains("2 install"))
    #expect(Installer.verify(batch, output: output, root: folder).count == 3)
    let contents = folder.appending(path: "Library/Test.vst3/Contents")
    try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
    let plist = ["CFBundleIdentifier": target.identifier, "CFBundleShortVersionString": target.version]
    try PropertyListEncoder().encode(plist).write(to: contents.appending(path: "Info.plist"))
    let failures = Installer.verify(batch, output: output, root: folder)
    #expect(failures.count == 2)
    #expect(failures["ok"] == nil)
    #expect(failures["changed"]?.contains("File verification") == true)
    let invalid = Prepared(name: "", id: "", file: folder.appending(path: "'bad.pkg"), pin: pin, terms: "")
    #expect(throws: Failure.self) { try Installer.script([invalid]) }
}

@Test func inspectLocalPackages() async throws {
    guard let path = ProcessInfo.processInfo.environment["FBM_AUDIT_DIR"] else { return }
    let products = try read("Catalog.json", as: [Product].self)
    let pins = try read("PackagePins.json", as: [String: PackagePin].self)
    for product in products {
        for package in product.packages.values {
            let pin = try #require(pins[package.key])
            let folder = URL(filePath: "/private/tmp/FullBucket-" + UUID().uuidString)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
            defer { try? FileManager.default.removeItem(at: folder) }
            let source = URL(filePath: path).appending(path: package.key + ".pkg")
            let prepared = try await Installer.prepare(product, package: package, pin: pin, source: source, directory: folder)
            #expect(prepared.terms.count > 50)
            _ = try Installer.script([prepared])
        }
    }
}
