import CryptoKit
import Foundation

/// The signed manifest binds the revision and the exact bytes of PackagePins.json.
/// The catalog from fullbucket.de provides discovery only, never installation authority.
struct PackageMetadata: Sendable {
    private static let key = "wd+UKSKxJC2z7VdrqtDNfbXqMvZFiai63e2tHiCv6uM="
    private static let base = URL(string: "https://raw.githubusercontent.com/mickeyl/FullBucket/master/")!
    static let cache = URL.applicationSupportDirectory
        .appending(path: "de.vanille-media.FullBucketDownloader/PackagePins.plist")

    let revision: Int
    let pins: [String: PackagePin]

    func reviewedPin(_ download: Download) -> PackagePin? {
        guard let pin = pins[download.package.key], pin.product == download.item.id,
              pin.version == download.package.version else { return nil }
        return pin
    }

    struct Snapshot: Codable {
        let manifest: Data
        let json: Data
    }

    private struct Manifest {
        let revision: Int
        let digest: String

        init(_ data: Data) throws {
            let lines = data.split(separator: 10, omittingEmptySubsequences: false)
            guard lines.count == 5, lines[0] == Data("FullBucket-Pins-v1".utf8), lines[4].isEmpty,
                  let number = Int(String(decoding: lines[1], as: UTF8.self)), number > 0,
                  let signature = Data(base64Encoded: lines[3]),
                  let bytes = Data(base64Encoded: PackageMetadata.key),
                  try Curve25519.Signing.PublicKey(rawRepresentation: bytes)
                    .isValidSignature(signature, for: data[..<lines[3].startIndex])
            else { throw Failure.package }
            revision = number
            digest = String(decoding: lines[2], as: UTF8.self)
        }
    }

    init(_ snapshot: Snapshot) throws {
        let manifest = try Manifest(snapshot.manifest)
        guard SHA256.hash(data: snapshot.json).map({ String(format: "%02x", $0) }).joined() == manifest.digest
        else { throw Failure.package }
        revision = manifest.revision
        pins = try JSONDecoder().decode([String: PackagePin].self, from: snapshot.json)
        guard !pins.isEmpty, pins.values.allSatisfy({
            !$0.targets.isEmpty && ["license.txt", "license.rtf"].contains($0.license)
                && $0.sha256.wholeMatch(of: /[0-9a-f]{64}/) != nil
        }) else { throw Failure.package }
    }

    private init() { revision = 0; pins = [:] }

    static func local(resources: URL = Bundle.main.resourceURL ?? Bundle.main.bundleURL, cache: URL = cache) -> Self {
        let bundled = try? Self(Snapshot(
            manifest: Data(contentsOf: resources.appending(path: "PackagePins.sig")),
            json: Data(contentsOf: resources.appending(path: "PackagePins.json"))))
        let cached = try? Self(PropertyListDecoder().decode(Snapshot.self, from: Data(contentsOf: cache)))
        if let cached, cached.revision > (bundled?.revision ?? 0) { return cached }
        return bundled ?? Self()
    }

    static func fetch(_ name: String) async throws -> Data {
        let url = base.appending(path: name)
        let request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 8)
        let (data, response) = try await URLSession.shared.data(for: request)
        guard response.url == url, (response as? HTTPURLResponse)?.statusCode == 200,
              data.count <= 2_000_000 else { throw Failure.package }
        return data
    }

    func refreshed(cache: URL = cache, load: @Sendable (String) async throws -> Data = fetch) async throws -> Self {
        let manifest = try await load("PackagePins.sig")
        guard try Manifest(manifest).revision > revision else { return self }
        let snapshot = Snapshot(manifest: manifest, json: try await load("PackagePins.json"))
        let updated = try Self(snapshot)
        try FileManager.default.createDirectory(at: cache.deletingLastPathComponent(), withIntermediateDirectories: true)
        try PropertyListEncoder().encode(snapshot).write(to: cache, options: .atomic)
        return updated
    }
}
