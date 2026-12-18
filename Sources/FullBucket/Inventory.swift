import Foundation

struct Inventory {
    private var versions: [Variant: [String: String]] = [:]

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
                        if let old = versions[variant]?[key], old.compare(version, options: .numeric) == .orderedAscending { continue }
                        versions[variant, default: [:]][key] = version
                    }
                }
            }
        }
    }

    static func normalize(_ value: String) -> String {
        value.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .filter { $0.isASCII && ($0.isLetter || $0.isNumber) }
    }

    func installed(_ item: Product, _ variant: Variant) -> String? {
        let aliases = ["ragnarok": "ragnarok2", "deputy": "deputymkii", "tricent": "tricentmkiii",
                       "grainstrain": "grain", "fbdelay": "fbbrigade"]
        let names = [item.id, Self.normalize(item.name), aliases[item.id]].compactMap { $0 }
        return names.compactMap { versions[variant]?[$0] }.first
    }
}
