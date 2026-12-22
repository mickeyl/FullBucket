import SwiftUI

struct Formats: OptionSet, Hashable, Sendable {
    let rawValue: Int

    static let vst = Formats(rawValue: 1)
    static let vst3 = Formats(rawValue: 2)
    static let au = Formats(rawValue: 4)
    static let vstN = Formats(rawValue: 8)
    static let auN = Formats(rawValue: 16)
    static let clap = Formats(rawValue: 32)
    static let aax = Formats(rawValue: 64)
    static let modern: Formats = [.vst, .vst3, .au]
    static let legacy: Formats = [.vstN, .auN]

    static let names: [(format: Formats, name: String)] = [
        (.vst, "VST2"), (.vst3, "VST3"), (.au, "AU"), (.vstN, "VST2 N"), (.auN, "AU N"), (.clap, "CLAP"), (.aax, "AAX"),
    ]

    // migrates the single-package setting from older versions
    static var initial: Formats {
        UserDefaults.standard.string(forKey: "variant").flatMap(Variant.init)?.formats ?? .modern
    }

    // SequencAir ships a standalone app INSTEAD of an audio unit
    init?(path: String, variant: Variant) {
        switch URL(filePath: path).pathExtension.lowercased() {
        case "vst": self = variant == .legacy ? .vstN : .vst
        case "component", "app": self = variant == .legacy ? .auN : .au
        case "vst3": self = .vst3
        case "clap": self = .clap
        case "aaxplugin": self = .aax
        default: return nil
        }
    }

    init(rawValue: Int) { self.rawValue = rawValue }

    var each: [Formats] { Self.names.map(\.format).filter(contains) }
    var label: String { label(standalone: false) }
    func label(standalone: Bool) -> String {
        Self.names.filter { contains($0.format) }
            .map { standalone && [.au, .auN].contains($0.format) ? "App (no AU)" : $0.name }.joined(separator: " · ")
    }
    var variants: [Variant] { Variant.allCases.filter { !isDisjoint(with: $0.formats) } }

    // N and regular builds share the same file path, so only one can be installed
    func toggling(_ format: Formats) -> Formats {
        if contains(format) { return subtracting(format) }
        let rivals: [Formats: Formats] = [.vst: .vstN, .vstN: .vst, .au: .auN, .auN: .au]
        return subtracting(rivals[format] ?? []).union(format)
    }
}

extension Variant {
    var formats: Formats {
        switch self {
        case .modern: .modern
        case .legacy: .legacy
        case .clap: .clap
        case .aax: .aax
        }
    }
}

extension PackagePin {
    func targets(_ formats: Formats, _ variant: Variant) -> [Target] {
        targets.filter { Formats(path: $0.path, variant: variant).map(formats.contains) ?? false }
    }
    var standalone: Bool { targets.contains { $0.path.hasSuffix(".app") } }
}

struct Download {
    let item: Product
    let package: PackageInfo
    let variant: Variant
    let formats: Formats
    let standalone: Bool
    var label: String { formats.label(standalone: standalone) }
    var name: String { item.name + " · " + label }
}

extension Product {
    func downloads(_ formats: Formats, pins: [String: PackagePin] = PackagePin.bundled) -> [Download] {
        formats.variants.compactMap { variant in
            guard let package = packages[variant] else { return nil }
            var wanted = formats.intersection(variant.formats)
            if let pin = pins[package.key] {
                wanted = Formats(pin.targets(wanted, variant).compactMap { Formats(path: $0.path, variant: variant) })
            }
            return wanted.isEmpty ? nil : Download(item: self, package: package, variant: variant, formats: wanted,
                                                    standalone: pins[package.key]?.standalone == true)
        }
    }
}

struct FormatPicker: View {
    @AppStorage("formats") private var formats = Formats.initial
    var body: some View {
        LabeledContent("Formats") {
            Menu(formats.isEmpty ? "None" : formats.label) {
                ForEach(Formats.names, id: \.format) { option in
                    Toggle(option.name, isOn: Binding(get: { formats.contains(option.format) },
                                                      set: { _ in formats = formats.toggling(option.format) }))
                }
            }
        }
    }
}
