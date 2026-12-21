import Foundation
import Testing
@testable import FullBucket

@Test func liveCatalog() async throws {
    guard ProcessInfo.processInfo.environment["FBM_LIVE"] == "1" else { return }
    let items = try await Site.refresh(previous: [], force: true)
    #expect(items.count >= 37)
    for item in items {
        #expect(item.packages[.modern]?.version == item.version, "\(item.id)")
    }
    print(items.filter { $0.packages.isEmpty }.map(\.id))
    print(Variant.allCases.map { v in items.filter { $0.packages[v] != nil }.count })
    if let target = ProcessInfo.processInfo.environment["FBM_EXPORT"] {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try encoder.encode(items).write(to: URL(fileURLWithPath: target))
    }
}

@Test func downloadSample() async throws {
    guard ProcessInfo.processInfo.environment["FBM_LIVE"] == "1" else { return }
    let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let html = try await Site.html(Site.base.appending(path: "fb7999.html"))
    let package = try #require(Catalog.packages(html)[.modern])
    let updates = AsyncStream<Int>.makeStream()
    let output = try await Site.download(package, to: folder) { updates.continuation.yield($0) }
    updates.continuation.finish()
    var last = 0
    for await percent in updates.stream {
        #expect(percent >= last && percent <= 100)
        last = percent
    }
    #expect(last == 100)
    #expect(output.lastPathComponent == package.filename)
    #expect(getxattr(output.path, "com.apple.quarantine", nil, 0, 0, 0) > 0)
}

@Test func variantResolution() throws {
    let html = """
    <a href="dl.php?file=x_1_2_4_mac"><b>macOS VST2/AU Version 1.2.4.N</b></a>
    <a href="dl.php?file=x_1_3_3_mac"><b>macOS VST2/VST3/AU Version 1.3.3 BETA</b></a>
    <a href="dl.php?file=x_1_2_3_mac"><b>macOS VST2/AU Version 1.2.3</b></a>
    <a href="dl.php?file=x_1_3_3_win"><b>Windows VST2 Version 1.3.3</b></a>
    """
    let packages = Catalog.packages(html)
    #expect(packages.count == 2)
    #expect(packages[.modern]?.beta == true)
    #expect(packages[.legacy]?.version == "1.2.4")
    #expect(packages[.clap] == nil)
    #expect(packages[.modern]?.url.absoluteString == "https://fullbucket.de/music/dl.php?file=x_1_3_3_mac")
}

@Test func snapshot() throws {
    let file = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().appending(path: "Catalog.json")
    let items = try JSONDecoder().decode([Product].self, from: Data(contentsOf: file))
    #expect(Set(items.map(\.id)).count == items.count)
    #expect(items.count >= 37)
    for item in items {
        #expect(item.packages[.modern]?.version == item.version)
    }
    #expect(items.first { $0.id == "ragnarok" }?.packages[.modern]?.key.hasPrefix("ragnarok2_") == true)
    #expect(items.first { $0.id == "matriqsix" }?.packages[.legacy] == nil)
}

@Test func safeDownloads() throws {
    #expect(!Site.allowed(URL(string: "https://fullbucket.de.example.org/music/evil.pkg")))
    #expect(!Site.allowed(URL(string: "http://fullbucket.de/music/evil.pkg")))
    let dir = URL.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    let temp = dir.appending(path: "temp")
    try Data(repeating: 1, count: 100).write(to: temp)
    #expect(throws: Failure.self) { try Site.validate(temp, length: 100) }
    let first = try Site.store(temp, named: "test.pkg", in: dir)
    try Data().write(to: temp)
    let second = try Site.store(temp, named: "test.pkg", in: dir)
    #expect(second.lastPathComponent == "test (2).pkg")
    #expect(try Data(contentsOf: first).count == 100)
}

@Test func detectInstalledVariants() throws {
    let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    for (folder, identifier, version) in [("VST3/FB7999.vst3", "de.fullbucket.vst3.FB7999", "1.1.7"),
                                          ("Components/FB7999.component", "com.fullbucket.audiounit.FB7999", "1.0.2")] {
        let path = root.appending(path: "Audio/Plug-Ins/\(folder)/Contents")
        try FileManager.default.createDirectory(at: path, withIntermediateDirectories: true)
        let info = ["CFBundleIdentifier": identifier, "CFBundleShortVersionString": version]
        try PropertyListEncoder().encode(info).write(to: path.appending(path: "Info.plist"))
    }
    let inventory = Inventory(roots: [root])
    var product = Product(id: "fb7999", name: "FB-7999", version: "1.1.7", image: "", prototype: false)
    #expect(inventory.status(product, .modern)?.versionText == "1.1.7")
    #expect(inventory.status(product, .legacy)?.versionText == "1.0.2")
    #expect(inventory.status(product, .clap) == nil)
    product.packages[.modern] = PackageInfo(key: "fb7999_1_1_7_mac", version: "1.1.7", formats: "VST2/VST3/AU", beta: false)
    product.packages[.legacy] = PackageInfo(key: "fb7999_1_0_3_N_mac", version: "1.0.3", formats: "VST2/AU", beta: false)
    let current = try #require(inventory.status(product, .modern))
    #expect(current.state == .current)
    #expect(current.canOpen && current.application == nil)
    #expect(current.plugins.map(\.lastPathComponent) == ["FB7999.vst3"])
    #expect(inventory.status(product, .legacy)?.canOpen == false)
    #expect(inventory.status(product, .legacy)?.versionText == "1.0.2 → 1.0.3")
}

@Test func updateStatus() throws {
    let update = try #require(VersionStatus(local: ["1.1.5"], target: "1.1.7"))
    #expect(update.state == .update)
    #expect(update.label == "Update available")
    #expect(update.versionText == "1.1.5 → 1.1.7")
    let mixed = try #require(VersionStatus(local: ["1.1.10", "1.1.9"], target: "1.1.10"))
    #expect(mixed.versionText == "1.1.9 → 1.1.10")
    #expect(mixed.versions == ["1.1.9", "1.1.10"])
    #expect(VersionStatus(local: ["1.1.7"], target: "1.1.7")?.state == .current)
    #expect(VersionStatus(local: ["1.1.8"], target: "1.1.7")?.state == .newer)
    #expect(VersionStatus(local: ["1.1.5"], target: nil)?.state == .unavailable)
    #expect(VersionStatus(local: [], target: "1.1.7") == nil)
}

@Test func standaloneRequiresMatchingBundle() throws {
    let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let target = PackagePin.Target(path: "/Applications/SequencAir.app", identifier: "de.fullbucket.app.SequencAir", version: "1.2.1")
    let pin = PackagePin(product: "sequencair", version: target.version, sha256: "", license: "", targets: [target])
    var item = Product(id: pin.product, name: "SequencAir", version: pin.version, image: "", prototype: false)
    item.packages[.modern] = PackageInfo(key: "test", version: pin.version, formats: "VST3/App", beta: false)
    func write(_ path: String, _ id: String) throws {
        let dir = root.appending(path: path).appending(path: "Contents")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let info = ["CFBundleIdentifier": id, "CFBundleShortVersionString": target.version]
        try PropertyListEncoder().encode(info).write(to: dir.appending(path: "Info.plist"))
    }
    func scan() -> VersionStatus? {
        Inventory(roots: [root], applicationRoot: root, pins: ["test": pin]).status(item, .modern)
    }
    try write("Audio/Plug-Ins/VST3/SequencAir.vst3", "de.fullbucket.vst3.SequencAir")
    try write(target.path, "com.fullbucket.standalone.SequencAir")
    #expect(scan()?.application == nil)
    try write(target.path, target.identifier)
    #expect(scan()?.application?.lastPathComponent == "SequencAir.app")
}
