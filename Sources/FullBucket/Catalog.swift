import Foundation

enum Variant: String, Codable, CaseIterable {
    case modern = "VST2 · VST3 · AU"
    case legacy = "N · VST2 · AU"
    case clap = "CLAP"
    case aax = "AAX"

    var description: String {
        switch self {
        case .modern: "Resizable UI · Universal binary"
        case .legacy: "Older Macs · Fixed window size"
        case .clap, .aax: "Resizable UI · Separate package"
        }
    }
}

struct PackageInfo: Codable, Equatable {
    let key: String
    let version: String
    let formats: String
    let beta: Bool

    var url: URL { Site.base.appending(path: "dl.php").appending(queryItems: [.init(name: "file", value: key)]) }
    var filename: String { key.replacing(".", with: "_") + ".pkg" }
}

struct Product: Identifiable, Codable {
    let id: String
    let name: String
    let version: String
    let image: String
    let prototype: Bool
    var packages: [Variant: PackageInfo] = [:]
    var page: URL { Site.base.appending(path: id + ".html") }
    var artwork: URL { Site.base.appending(path: "images/" + image) }
}

enum Catalog {
    static func products(_ html: String) throws -> [Product] {
        let sections = html.components(separatedBy: #"<div class="overview">"#).dropFirst()
        var seen = Set<String>()
        return try sections.map { section in
            guard let title = section.firstMatch(of: /<i>([^<]+)<\/i>\s*<span class="released">[^<]*?v([0-9.]+)</),
                  let link = section.firstMatch(of: /href="([a-z0-9_-]+)\.html"[^>]*>\s*<img src="images\/([a-zA-Z0-9_.-]+)"/),
                  seen.insert(String(link.1)).inserted else { throw Failure.catalog }
            let name = String(title.1).replacing("&nbsp;", with: " ").replacing("&ouml;", with: "ö")
                .replacing("&sigmaf;", with: "ς").replacing("&nabla;", with: "∇")
            return Product(id: String(link.1), name: name, version: String(title.2),
                           image: String(link.2), prototype: section.contains("Prototype"))
        }
    }

    static func packages(_ html: String) -> [Variant: PackageInfo] {
        var result = [Variant: PackageInfo]()
        let link = /href="dl\.php\?file=([a-zA-Z0-9_.-]+_mac(?:clap|aax)?)"[^>]*>[^\r\n]*?<b>macOS ([A-Z0-9a-z\/]+) Version (\d+\.\d+\.\d+)([^<]*)<\/b>/
        for match in html.matches(of: link) {
            let (key, formats, version, suffix) = (String(match.1), String(match.2), String(match.3), match.4)
            let variant: Variant
            if key.hasSuffix("_N_mac") || suffix.contains(".N") {
                variant = .legacy
            } else if key.hasSuffix("_macclap") {
                variant = .clap
            } else if key.hasSuffix("_macaax") {
                variant = .aax
            } else {
                variant = .modern
            }
            if let previous = result[variant], previous.version.compare(version, options: .numeric) != .orderedAscending { continue }
            result[variant] = PackageInfo(key: key, version: version, formats: formats, beta: suffix.contains("BETA"))
        }
        return result
    }
}

enum Failure: LocalizedError {
    case catalog, package, origin
    var errorDescription: String? {
        switch self {
        case .catalog: "The catalog is incomplete or the website layout has changed."
        case .package: "The server did not return the expected macOS package."
        case .origin: "Unexpected download destination."
        }
    }
}

final class Site: NSObject, URLSessionDownloadDelegate {
    private let progress: (@Sendable (Int) -> Void)?

    private let completion: (@Sendable (URL, URLResponse) throws -> URL)?
    private let result: AsyncThrowingStream<URL, Error>.Continuation?

    init(progress: (@Sendable (Int) -> Void)? = nil,
         result: AsyncThrowingStream<URL, Error>.Continuation? = nil,
         completion: (@Sendable (URL, URLResponse) throws -> URL)? = nil) {
        self.result = result
        self.completion = completion
        self.progress = progress
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didWriteData bytesWritten: Int64, totalBytesWritten: Int64,
                    totalBytesExpectedToWrite expected: Int64) {
        guard expected > 0 else { return }
        let value = Int(min(1, Double(totalBytesWritten) / Double(expected)) * 100)
        let previous = Int(min(1, Double(totalBytesWritten - bytesWritten) / Double(expected)) * 100)
        if value > previous { progress?(value) }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didFinishDownloadingTo location: URL) {
        do {
            guard let response = downloadTask.response, let completion else { throw Failure.package }
            // Foundation removes the temporary file when this callback returns.
            result?.yield(try completion(location, response))
            result?.finish()
        } catch { result?.finish(throwing: error) }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let error { result?.finish(throwing: error) }
    }

    static let base = URL(string: "https://fullbucket.de/music/")!
    static let session = URLSession(configuration: .ephemeral, delegate: Site(), delegateQueue: nil)

    static func allowed(_ url: URL?) -> Bool {
        guard let url else { return false }
        return url.scheme == "https" && ["fullbucket.de", "www.fullbucket.de"].contains(url.host())
            && url.path.hasPrefix("/music/")
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(Self.allowed(request.url) ? request : nil)
    }

    static func html(_ url: URL) async throws -> String {
        let (data, response) = try await session.data(from: url)
        guard (response as? HTTPURLResponse)?.statusCode == 200,
              let html = String(data: data, encoding: .isoLatin1) else { throw Failure.catalog }
        return html
    }

    static func refresh(previous: [Product], force: Bool) async throws -> [Product] {
        let index = try await html(base.appending(path: "vst.html"))
        var items = try Catalog.products(index)
        guard !items.isEmpty else { throw Failure.catalog }
        for i in items.indices {
            if let cached = previous.first(where: { $0.id == items[i].id && $0.version == items[i].version }) {
                items[i].packages = cached.packages
            }
            if force || items[i].packages.isEmpty {
                do {
                    let packages = Catalog.packages(try await html(items[i].page))
                    guard packages[.modern]?.version == items[i].version else { throw Failure.catalog }
                    items[i].packages = packages
                } catch {
                    try Task.checkCancellation()
                    items[i].packages = [:]
                }
            }
        }
        return items
    }
}
