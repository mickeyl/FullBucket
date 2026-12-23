import SwiftUI

@MainActor @Observable
final class Library {
    private(set) var metadata = PackageMetadata.local()
    var pins: [String: PackagePin] { metadata.pins }

    var products: [Product] = []
    var inventory = Inventory(roots: [])
    var checking = false
    var notice = ""
    var progress: BatchProgress?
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
        async let pending = metadata.refreshed()
        do {
            let updated = try await Site.refresh(previous: products, force: force)
            let failures = updated.filter { $0.packages.isEmpty }
            guard failures.count < updated.count else { throw Failure.catalog }
            products = updated
            notice = failures.isEmpty ? "" : "Couldn’t load · " + failures.map(\.name).joined(separator: ", ")
            if failures.isEmpty {
                UserDefaults.standard.set(try JSONEncoder().encode(updated), forKey: "catalog")
            }
        } catch { notice = "Refresh failed · " + error.localizedDescription }
        do {
            let updated = try await pending
            if updated.revision > metadata.revision {
                errors = errors.filter { updated.pins[$0.key]?.sha256 == pins[$0.key]?.sha256 }
                metadata = updated
            }
        } catch {
            if notice.isEmpty { notice = "Couldn’t refresh package verification data. Using the last verified list." }
        }
        await scan()
    }

    func scan() async {
        let current = metadata
        let result = await Task.detached(priority: .utility) { Inventory(pins: current.pins) }.value
        guard current.revision == metadata.revision else { return }
        inventory = result
        saved = saved.filter { FileManager.default.fileExists(atPath: $0.value.path) }
    }

    func load(_ products: [Product], formats: Formats) {
        let items = products.flatMap { $0.downloads(formats, pins: pins) }
        guard !busy, !items.isEmpty else { return }
        let meter = BatchProgress(names: items.map(\.name), phase: .downloading)
        progress = meter
        job = Task {
            summary = ""
            var completed = 0
            var failed = [String]()
            defer {
                let prefix = Task.isCancelled ? "Canceled · " : ""
                summary = prefix + "\(completed) of \(items.count) downloaded · " + formats.label
                if !failed.isEmpty { summary += " · Failed: " + failed.joined(separator: ", ") }
                progress = nil
                job = nil
            }
            for (index, item) in items.enumerated() {
                guard !Task.isCancelled else { break }
                let package = item.package
                meter.begin(index, phase: .downloading)
                errors[package.key] = nil
                do {
                    saved[package.key] = try await Site.download(package, to: folder, progress: meter.downloadCallback(for: index))
                    completed += 1
                } catch {
                    if Task.isCancelled { break }
                    failed.append(item.name)
                    errors[package.key] = error.localizedDescription
                }
            }
        }
    }

    func prepare(_ products: [Product], formats: Formats) {
        let items = products.flatMap { $0.downloads(formats, pins: pins) }
        guard !busy, !items.isEmpty else { return }
        let meter = BatchProgress(names: items.map(\.name), phase: .checking)
        progress = meter
        job = Task {
            defer { progress = nil; job = nil }
            summary = ""
            let directory = URL(filePath: "/private/tmp/FullBucket-" + UUID().uuidString)
            do {
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false,
                                                        attributes: [.posixPermissions: 0o700])
            } catch { summary = error.localizedDescription; return }
            var packages = [Prepared]()
            var skipped = [Download]()
            for (index, item) in items.enumerated() {
                guard !Task.isCancelled else { break }
                let package = item.package
                meter.begin(index, phase: .checking)
                errors[package.key] = nil
                do {
                    guard let pin = metadata.reviewedPin(item) else {
                        throw InstallError("This package hasn’t been reviewed yet. You can still download it.")
                    }
                    let candidate = saved[package.key] ?? folder.appending(path: package.filename)
                    let source: URL
                    if FileManager.default.fileExists(atPath: candidate.path) {
                        source = candidate
                    } else {
                        meter.begin(index, phase: .downloading)
                        source = try await Site.download(package, to: folder, progress: meter.downloadCallback(for: index))
                        meter.begin(index, phase: .checking)
                    }
                    saved[package.key] = source
                    packages.append(try await Installer.prepare(item.item, package: package, pin: pin, source: source, directory: directory,
                                                                  targets: pin.targets(item.formats, item.variant), name: item.name))
                } catch {
                    if Task.isCancelled { break }
                    skipped.append(item)
                    errors[package.key] = error.localizedDescription
                }
            }
            let batch = Review(directory: directory, packages: packages, skipped: skipped)
            if Task.isCancelled || packages.isEmpty {
                batch.cleanUp()
                summary = Task.isCancelled ? "Canceled" : "No packages are ready to install. See each plug-in for details."
            } else {
                review = batch
            }
        }
    }

    func install(_ batch: Review, onInstalled: @escaping ([String]) -> Void) {
        guard review?.id == batch.id, job == nil else { return }
        review = nil
        installing = true
        let meter = BatchProgress(names: batch.packages.map(\.name), phase: .waiting)
        progress = meter
        job = Task {
            defer { batch.cleanUp(); installing = false; progress = nil; job = nil }
            do {
                let failures = try await Installer.install(batch.packages) { value in
                    meter.installationAdvanced(to: value)
                }
                meter.finish()
                onInstalled(Array(batch.completedProducts(failures: failures)))
                errors.merge(failures) { _, latest in latest }
                let names = batch.packages.filter { failures[$0.id] != nil }.map(\.name)
                summary = "\(batch.packages.count - failures.count) of \(batch.packages.count) installed and verified"
                if !names.isEmpty { summary += " · Failed: " + names.joined(separator: ", ") }
                if !batch.skipped.isEmpty { summary += " · Skipped: " + batch.skippedNames }
            } catch is CancellationError {
                summary = "Installation canceled"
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
