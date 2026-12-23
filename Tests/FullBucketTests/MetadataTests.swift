import Foundation
import Testing
@testable import FullBucket

private let resources = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    .deletingLastPathComponent()

@Test func signedMetadata() async throws {
    let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    let cache = directory.appending(path: "pins.plist")
    let empty = PackageMetadata.local(resources: directory, cache: cache)
    #expect(empty.pins.isEmpty)
    let manifest = try Data(contentsOf: resources.appending(path: "PackagePins.sig"))
    let json = try Data(contentsOf: resources.appending(path: "PackagePins.json"))
    let installed = try await empty.refreshed(cache: cache) { file in
        file == "PackagePins.sig" ? manifest : json
    }
    let catalog = try JSONDecoder().decode([Product].self, from: Data(contentsOf: resources.appending(path: "Catalog.json")))
    let subverb = try #require(catalog.first { $0.id == "fbsubverb" })
    let downloads = subverb.downloads([.modern, .clap, .aax], pins: installed.pins)
        + subverb.downloads(.legacy, pins: installed.pins)
    #expect(downloads.count == 4)
    for download in downloads {
        #expect(empty.reviewedPin(download) == nil)
        #expect(installed.reviewedPin(download) != nil)
    }
    #expect(PackageMetadata.local(resources: directory, cache: cache).revision == installed.revision)
    // An unchanged manifest needs no second request.
    _ = try await installed.refreshed(cache: cache) { name in
        #expect(name == "PackagePins.sig")
        return manifest
    }
    var changed = manifest
    let index = "FullBucket-Pins-v1\n".utf8.count
    changed[index] = changed[index] == 57 ? 56 : 57
    #expect(throws: Failure.self) {
        try PackageMetadata(.init(manifest: changed, json: json))
    }
    await #expect(throws: Failure.self) {
        _ = try await empty.refreshed(cache: cache) { name in
            name == "PackagePins.sig" ? manifest : json + Data([32])
        }
    }
    #expect(PackageMetadata.local(resources: directory, cache: cache).revision == installed.revision)
    try Data("invalid".utf8).write(to: cache)
    #expect(PackageMetadata.local(resources: directory, cache: cache).pins.isEmpty)
    #expect(PackageMetadata.local(resources: resources, cache: cache).revision == installed.revision)
}

@Test func liveMetadata() async throws {
    guard ProcessInfo.processInfo.environment["FBM_LIVE_METADATA"] == "1" else { return }
    let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    let cache = directory.appending(path: "pins.plist")
    let live = try await PackageMetadata.local(resources: directory, cache: cache).refreshed(cache: cache)
    #expect(live.revision >= PackageMetadata.local(resources: resources, cache: cache).revision)
    #expect(live.pins.values.contains { $0.product == "fbsubverb" })
}
