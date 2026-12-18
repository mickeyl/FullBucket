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
    var review: Review?
    var installing = false
    var busy: Bool { checking || job != nil || review != nil }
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

    func prepare(_ items: [Product], variant: Variant) {
        guard !busy, !items.isEmpty else { return }
        job = Task {
            defer { active = ""; job = nil }
            summary = ""
            let directory = URL(filePath: "/private/tmp/FullBucket-" + UUID().uuidString)
            do {
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false,
                                                        attributes: [.posixPermissions: 0o700])
            } catch { summary = error.localizedDescription; return }
            var packages = [Prepared]()
            var skipped = [String]()
            for (index, item) in items.enumerated() {
                guard !Task.isCancelled, let package = item.packages[variant] else { break }
                active = "Prüfe \(index + 1) von \(items.count) · \(item.name)"
                errors[package.key] = nil
                do {
                    guard let pin = PackagePin.bundled[package.key], pin.product == item.id, pin.version == package.version else {
                        throw InstallError("Noch keine geprüfte Paketversion. Nur Download verfügbar.")
                    }
                    let candidate = saved[package.key] ?? folder.appending(path: package.filename)
                    let source: URL
                    if FileManager.default.fileExists(atPath: candidate.path) {
                        source = candidate
                    } else {
                        source = try await Site.download(package, to: folder)
                    }
                    saved[package.key] = source
                    packages.append(try await Installer.prepare(item, package: package, pin: pin, source: source, directory: directory))
                } catch {
                    if Task.isCancelled { break }
                    skipped.append(item.name)
                    errors[package.key] = error.localizedDescription
                }
            }
            let batch = Review(directory: directory, packages: packages, skipped: skipped)
            if Task.isCancelled || packages.isEmpty {
                batch.cleanUp()
                summary = Task.isCancelled ? "Abgebrochen" : "Keine installierbaren Pakete. Details stehen in den betroffenen Zeilen."
            } else {
                review = batch
            }
        }
    }

    func install(_ batch: Review) {
        guard review?.id == batch.id, job == nil else { return }
        review = nil
        installing = true
        active = batch.packages.count == 1 ? "Installiere " + batch.packages[0].name : "Installiere \(batch.packages.count) Pakete"
        job = Task {
            defer { batch.cleanUp(); installing = false; active = ""; job = nil }
            do {
                let failures = try await Installer.install(batch.packages)
                errors.merge(failures) { _, latest in latest }
                let names = batch.packages.filter { failures[$0.id] != nil }.map(\.name)
                summary = "\(batch.packages.count - failures.count) von \(batch.packages.count) installiert und geprüft"
                if !names.isEmpty { summary += " · Fehlgeschlagen: " + names.joined(separator: ", ") }
                if !batch.skipped.isEmpty { summary += " · Übersprungen: " + batch.skipped.joined(separator: ", ") }
            } catch is CancellationError {
                summary = "Installation abgebrochen"
            } catch {
                summary = error.localizedDescription
            }
            await scan()
        }
    }

    func showFolder() {
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            NSWorkspace.shared.open(folder)
        } catch { notice = error.localizedDescription }
    }
}
