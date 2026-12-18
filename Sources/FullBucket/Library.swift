import SwiftUI

@MainActor @Observable
final class Library {
    var products: [Product] = []
    var inventory = Inventory(roots: [])
    var checking = false
    var notice = ""
    var active = ""
    var summary = ""
    var saved: [String: URL] = [:]
    var errors: [String: String] = [:]
    var job: Task<Void, Never>?
    var busy: Bool { checking || job != nil }
    let folder = URL.downloadsDirectory.appending(path: "Full Bucket Music", directoryHint: .isDirectory)

    init() {
        let data = UserDefaults.standard.data(forKey: "catalog") ??
            Bundle.main.url(forResource: "Catalog", withExtension: "json").flatMap { try? Data(contentsOf: $0) }
        if let data { products = (try? JSONDecoder().decode([Product].self, from: data)) ?? [] }
    }

    func refresh(force: Bool) async {
        guard !busy else { return }
        checking = true
        defer { checking = false }
        await scan()
        do {
            let updated = try await Site.refresh(previous: products, force: force)
            let failures = updated.filter { $0.packages.isEmpty }
            guard failures.count < updated.count else { throw Failure.catalog }
            products = updated
            notice = failures.isEmpty ? "" : "Nicht abrufbar · " + failures.map(\.name).joined(separator: ", ")
            if failures.isEmpty {
                UserDefaults.standard.set(try JSONEncoder().encode(updated), forKey: "catalog")
            }
        } catch { notice = "Aktualisierung fehlgeschlagen · " + error.localizedDescription }
    }

    func scan() async {
        inventory = await Task.detached(priority: .utility) { Inventory() }.value
        saved = saved.filter { FileManager.default.fileExists(atPath: $0.value.path) }
    }

    func load(_ items: [Product], variant: Variant) {
        guard !busy, !items.isEmpty else { return }
        job = Task {
            summary = ""
            var completed = 0
            var failed = [String]()
            defer {
                let prefix = Task.isCancelled ? "Abgebrochen · " : ""
                summary = prefix + "\(completed) von \(items.count) geladen · " + variant.rawValue
                if !failed.isEmpty { summary += " · Fehlgeschlagen: " + failed.joined(separator: ", ") }
                active = ""
                job = nil
            }
            for (index, item) in items.enumerated() {
                guard !Task.isCancelled, let package = item.packages[variant] else { break }
                active = "\(index + 1) von \(items.count) · \(item.name)"
                errors[package.key] = nil
                do {
                    saved[package.key] = try await Site.download(package, to: folder)
                    completed += 1
                } catch {
                    if Task.isCancelled { break }
                    failed.append(item.name)
                    errors[package.key] = error.localizedDescription
                }
            }
        }
    }

    func showFolder() {
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            NSWorkspace.shared.open(folder)
        } catch { notice = error.localizedDescription }
    }
}
