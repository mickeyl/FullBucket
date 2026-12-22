import Foundation

struct Inventory {
    private var files: [Formats: [String: [URL: String]]] = [:]
    private var applications: [String: (url: URL, version: String)] = [:]
    private let pins: [String: PackagePin]

    init(roots: [URL] = [URL.libraryDirectory, URL(filePath: "/Library")],
         applicationRoot: URL = URL(filePath: "/"), pins: [String: PackagePin] = PackagePin.bundled) {
        self.pins = pins
        for (key, pin) in pins {
            for target in pin.targets where target.path.hasSuffix(".app") {
                let app = applicationRoot.appending(path: target.path)
                if let info = NSDictionary(contentsOf: app.appending(path: "Contents/Info.plist")),
                   info["CFBundleIdentifier"] as? String == target.identifier {
                    applications[key] = (app, info["CFBundleShortVersionString"] as? String ?? target.version)
                }
            }
        }
        let directories = ["Audio/Plug-Ins/VST3", "Audio/Plug-Ins/Components", "Audio/Plug-Ins/VST",
                           "Audio/Plug-Ins/CLAP", "Application Support/Avid/Audio/Plug-Ins"]
        for root in roots {
            for directory in directories {
                let folder = root.appending(path: directory)
                let entries = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
                for file in entries ?? [] {
                    guard let info = NSDictionary(contentsOf: file.appending(path: "Contents/Info.plist")),
                          let identifier = (info["CFBundleIdentifier"] as? String)?.lowercased(),
                          identifier.hasPrefix("de.fullbucket.") || identifier.hasPrefix("com.fullbucket."),
                          let version = info["CFBundleShortVersionString"] as? String else { continue }
                    guard let format = Formats(path: file.path, variant: identifier.hasPrefix("com.") ? .legacy : .modern)
                    else { continue }
                    let name = file.deletingPathExtension().lastPathComponent
                    for alias in [name, info["CFBundleName"] as? String, identifier.components(separatedBy: ".").last].compactMap({ $0 }) {
                        let key = Self.normalize(alias)
                        files[format, default: [:]][key, default: [:]][file] = version
                    }
                }
            }
        }
    }

    static func normalize(_ value: String) -> String {
        value.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .filter { $0.isASCII && ($0.isLetter || $0.isNumber) }
    }

    func status(_ item: Product, _ formats: Formats) -> VersionStatus? {
        let aliases = ["deputy": "deputymkii", "tricent": "tricentmkiii",
                       "grainstrain": "grain", "fbdelay": "fbbrigade"]
        // Ragnarök 1 and 2 can coexist. Updating 2 never replaces the older product.
        let names = item.id == "ragnarok" ? ["ragnarok2"] :
            [item.id, Self.normalize(item.name), aliases[item.id]].compactMap { $0 }
        // Regular and N builds can have different versions, so compare each against its own target.
        var groups = [String?: Set<String>]()
        var plugins = Set<URL>()
        var missing = Formats()
        var application: URL?
        var standalone = false
        for variant in formats.variants {
            let package = item.packages[variant]
            let pin = package.flatMap { pins[$0.key] }
            if pin?.standalone == true { standalone = true }
            for format in formats.intersection(variant.formats).each {
                var local = [URL: String]()
                for name in names {
                    if let matches = files[format]?[name] { local.merge(matches) { first, _ in first } }
                }
                let target = pin?.targets(format, variant).first
                if target?.path.hasSuffix(".app") == true, let app = package.flatMap({ applications[$0.key] }) {
                    application = app.url
                    local[app.url] = app.version
                }
                if local.isEmpty {
                    if target != nil { missing.insert(format) }
                    continue
                }
                groups[target?.version ?? package?.installedVersion, default: []].formUnion(local.values)
                plugins.formUnion(local.keys)
            }
        }
        let statuses = groups.sorted { ($0.key ?? "") < ($1.key ?? "") }.compactMap {
            VersionStatus(local: $0.value, target: $0.key, application: application,
                          plugins: plugins.sorted { $0.path < $1.path }, missing: missing, standalone: standalone)
        }
        for state in [VersionStatus.State.update, .unavailable, .newer] {
            if let status = statuses.first(where: { $0.state == state }) { return status }
        }
        return statuses.first
    }
}

struct VersionStatus {
    enum State { case update, current, newer, unavailable }

    let state: State
    let versions: [String]
    let versionText: String

    let application: URL?
    let plugins: [URL]
    let missing: Formats
    let standalone: Bool

    var canOpen: Bool { state == .current || state == .newer }

    init?(local: Set<String>, target: String?, application: URL? = nil, plugins: [URL] = [], missing: Formats = [],
          standalone: Bool = false) {
        self.application = application
        self.plugins = plugins
        self.missing = missing
        self.standalone = standalone
        versions = local.sorted { $0.compare($1, options: .numeric) == .orderedAscending }
        guard let oldest = versions.first else { return nil }
        guard let target else {
            state = .unavailable
            versionText = oldest
            return
        }
        switch oldest.compare(target, options: .numeric) {
        case .orderedAscending:
            state = .update
            versionText = "\(oldest) → \(target)"
        case .orderedSame:
            state = .current
            versionText = oldest
        case .orderedDescending:
            state = .newer
            versionText = oldest
        }
    }

    var label: String {
        if canOpen, !missing.isEmpty { return "Not installed: " + missing.label(standalone: standalone) }
        return switch state {
        case .update: "Update available"
        case .current: versions.count > 1 ? "Check installed versions" : "Up to date"
        case .newer: "Newer version installed"
        case .unavailable: "Installed"
        }
    }
}
