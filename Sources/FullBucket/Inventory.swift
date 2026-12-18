import Foundation

struct Inventory {
    private var versions: [Variant: [String: Set<String>]] = [:]

    init(roots: [URL] = [URL.libraryDirectory, URL(filePath: "/Library")]) {
        let directories = ["Audio/Plug-Ins/VST3", "Audio/Plug-Ins/Components", "Audio/Plug-Ins/VST",
                           "Audio/Plug-Ins/CLAP", "Application Support/Avid/Audio/Plug-Ins"]
        for root in roots {
            for directory in directories {
                let folder = root.appending(path: directory)
                let files = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
                for file in files ?? [] {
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
                        versions[variant, default: [:]][key, default: []].insert(version)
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
        let local = names.reduce(into: Set<String>()) { result, name in
            result.formUnion(versions[variant]?[name] ?? [])
        }
        return VersionStatus(local: local, target: item.packages[variant]?.installedVersion)
    }
}

struct VersionStatus {
    enum State { case update, current, newer, unavailable }

    let state: State
    let versions: [String]
    let versionText: String

    init?(local: Set<String>, target: String?) {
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
