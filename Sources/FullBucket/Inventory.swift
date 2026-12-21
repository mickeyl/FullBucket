import Foundation

struct Inventory {
    private var files: [Variant: [String: [URL: String]]] = [:]
    private var applications: [String: URL] = [:]

    init(roots: [URL] = [URL.libraryDirectory, URL(filePath: "/Library")],
         applicationRoot: URL = URL(filePath: "/"), pins: [String: PackagePin] = PackagePin.bundled) {
        for (key, pin) in pins {
            for target in pin.targets where target.path.hasSuffix(".app") {
                let app = applicationRoot.appending(path: target.path)
                if let info = NSDictionary(contentsOf: app.appending(path: "Contents/Info.plist")),
                   info["CFBundleIdentifier"] as? String == target.identifier {
                    applications[key] = app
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
                    let variant: Variant
                    switch file.pathExtension.lowercased() {
                    case "clap": variant = .clap
                    case "aaxplugin": variant = .aax
                    case "vst3": variant = .modern
                    case "component", "vst": variant = identifier.hasPrefix("com.") ? .legacy : .modern
                    default: continue
                    }
                    let name = file.deletingPathExtension().lastPathComponent
                    for alias in [name, info["CFBundleName"] as? String, identifier.components(separatedBy: ".").last].compactMap({ $0 }) {
                        let key = Self.normalize(alias)
                        files[variant, default: [:]][key, default: [:]][file] = version
                    }
                }
            }
        }
    }

    static func normalize(_ value: String) -> String {
        value.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .filter { $0.isASCII && ($0.isLetter || $0.isNumber) }
    }

    func status(_ item: Product, _ variant: Variant) -> VersionStatus? {
        let aliases = ["deputy": "deputymkii", "tricent": "tricentmkiii",
                       "grainstrain": "grain", "fbdelay": "fbbrigade"]
        // Ragnarök 1 and 2 can coexist. Updating 2 never replaces the older product.
        let names = item.id == "ragnarok" ? ["ragnarok2"] :
            [item.id, Self.normalize(item.name), aliases[item.id]].compactMap { $0 }
        var local = [URL: String]()
        for name in names {
            if let matches = files[variant]?[name] { local.merge(matches) { first, _ in first } }
        }
        let package = item.packages[variant]
        return VersionStatus(local: Set(local.values), target: package?.installedVersion,
                             application: package.flatMap { applications[$0.key] },
                             plugins: local.keys.sorted { $0.path < $1.path })
    }
}

struct VersionStatus {
    enum State { case update, current, newer, unavailable }

    let state: State
    let versions: [String]
    let versionText: String

    let application: URL?
    let plugins: [URL]

    var canOpen: Bool { state == .current || state == .newer }

    init?(local: Set<String>, target: String?, application: URL? = nil, plugins: [URL] = []) {
        self.application = application
        self.plugins = plugins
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
        switch state {
        case .update: "Update available"
        case .current: versions.count > 1 ? "Check installed versions" : "Up to date"
        case .newer: "Newer version installed"
        case .unavailable: "Installed"
        }
    }
}
