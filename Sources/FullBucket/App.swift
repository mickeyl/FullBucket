import SwiftUI

@main
struct DownloaderApp: App {
    var body: some Scene {
        Window("Full Bucket Downloader", id: "library") {
            LibraryView()
                .frame(minWidth: 790, minHeight: 540)
                .preferredColorScheme(.dark)
        }
        .defaultSize(width: 920, height: 760)
        .windowStyle(.hiddenTitleBar)
        Settings {
            Form {
                VariantPicker()
                Text("Die Auswahl gilt für alle Downloads. Nicht angebotene Varianten werden übersprungen. SequencAir enthält eine App anstelle der Audio Unit.")
                    .foregroundStyle(.secondary)
                Link("Installationshinweise von Full Bucket Music", destination: Site.base.appending(path: "mac.html"))
            }.padding(24).frame(width: 440)
        }
    }
}

struct VariantPicker: View {
    @AppStorage("variant") private var variant = Variant.modern
    var body: some View {
        Picker("Paket", selection: $variant) {
            ForEach(Variant.allCases, id: \.self) { option in
                Text(option.rawValue).tag(option)
            }
        }
    }
}

private enum Tab: String, CaseIterable {
    case all = "Alle", installed = "Installiert", updates = "Updates", selected = "Auswahl"
}

private let mint = Color(red: 0.39, green: 0.89, blue: 0.79)
private let gold = Color(red: 1, green: 0.76, blue: 0.45)

struct LibraryView: View {
    @State private var model = Library()
    @State private var tab = Tab.all
    @State private var query = ""
    @State private var selected = Set<String>()
    @AppStorage("variant") private var variant = Variant.modern
    @Environment(\.scenePhase) private var phase

    private func matches(_ item: Product, _ filter: Tab) -> Bool {
        switch filter {
        case .all: return true
        case .installed: return model.inventory.status(item, variant) != nil
        case .selected: return selected.contains(item.id)
        case .updates: return model.inventory.status(item, variant)?.state == .update
        }
    }

    var body: some View {
        let rows = model.products.filter {
            matches($0, tab) && (query.isEmpty || $0.name.localizedCaseInsensitiveContains(query) || $0.id.localizedCaseInsensitiveContains(query))
        }
        let available = Set(rows.filter { $0.packages[variant] != nil }.map(\.id))
        let batch = model.products.filter { selected.contains($0.id) && $0.packages[variant] != nil }
        VStack(spacing: 0) {
            header
            HStack {
                Picker("Ansicht", selection: $tab) {
                    ForEach(Tab.allCases, id: \.self) { filter in
                        Text("\(filter.rawValue)  \(model.products.filter { matches($0, filter) }.count)").tag(filter)
                    }
                }.pickerStyle(.segmented).labelsHidden().fixedSize()
                Spacer()
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Plug-ins suchen", text: $query).textFieldStyle(.plain).frame(width: 155)
                if !query.isEmpty {
                    Button("Leeren", systemImage: "xmark.circle.fill") { query = "" }.labelStyle(.iconOnly)
                }
            }.padding(.horizontal, 22).padding(.bottom, 14)
            if !model.summary.isEmpty {
                HStack {
                    Text(model.summary).lineLimit(2)
                    Button("Schließen", systemImage: "xmark.circle") { model.summary = "" }
                        .buttonStyle(.plain).labelStyle(.iconOnly)
                }.padding(.horizontal).padding(.bottom, 8)
            }
            if !model.notice.isEmpty {
                Text(model.notice).foregroundStyle(gold).padding(.bottom, 8)
            }
            Divider()
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(rows) { item in
                        row(item)
                        Divider().padding(.leading, 146)
                    }
                }.padding(.horizontal, 22)
            }
            .overlay {
                if rows.isEmpty {
                    ContentUnavailableView(model.checking ? "Katalog wird geladen" : "Keine Treffer", systemImage: "waveform")
                }
            }
            Divider()
            HStack(spacing: 14) {
                if model.job != nil {
                    ProgressView().controlSize(.small)
                    Text(model.active)
                    Spacer()
                    Button("Abbrechen") { model.job?.cancel() }
                } else {
                    if tab == .updates && !available.isEmpty {
                        Button("Updates laden") { model.load(rows, variant: variant) }.disabled(model.busy)
                    }
                    Button("Alle sichtbaren auswählen") { selected.formUnion(available) }.disabled(available.isEmpty)
                    Button("Auswahl aufheben") { selected.removeAll() }.disabled(selected.isEmpty)
                    Spacer()
                    Button(batch.count == 1 ? "1 Paket laden" : "\(batch.count) Pakete laden", systemImage: "arrow.down.circle.fill") {
                        model.load(batch, variant: variant)
                    }.buttonStyle(.borderedProminent).tint(mint).foregroundStyle(.black)
                        .disabled(batch.isEmpty || model.busy)
                }
                Button("Downloads", systemImage: "folder") { model.showFolder() }.labelStyle(.iconOnly)
            }.padding(18)
        }
        .background(Color(red: 0.076, green: 0.083, blue: 0.10))
        .tint(mint)
        .task { await model.refresh(force: false) }
        .onChange(of: variant) { selected.removeAll() }
        .onChange(of: phase) { if phase == .active { Task { await model.scan() } } }
    }

    private var header: some View {
        HStack(spacing: 15) {
            Image(systemName: "waveform").font(.system(size: 36)).foregroundStyle(mint)
            VStack(alignment: .leading, spacing: 3) {
                Text("FULL BUCKET MUSIC").font(.caption.bold()).tracking(2.5).foregroundStyle(gold)
                Text("Plug-in Downloader").font(.title.bold())
            }
            Spacer()
            VStack(alignment: .trailing) {
                VariantPicker().frame(width: 230)
                Text(variant.description).font(.caption).foregroundStyle(.secondary)
            }
            if model.checking {
                ProgressView().controlSize(.small)
            } else {
                Button("Aktualisieren", systemImage: "arrow.clockwise") {
                    Task { await model.refresh(force: true) }
                }.labelStyle(.iconOnly).keyboardShortcut("r").disabled(model.busy)
            }
            SettingsLink().labelStyle(.iconOnly)
        }.padding(.horizontal, 22).padding(.top, 13).padding(.bottom, 20)
    }

    private func row(_ item: Product) -> some View {
        let package = item.packages[variant]
        let status = model.inventory.status(item, variant)
        let update = status?.state == .update
        return HStack(spacing: 15) {
            Toggle(item.name, isOn: Binding(get: { selected.contains(item.id) }, set: { value in
                if value { selected.insert(item.id) } else { selected.remove(item.id) }
            })).toggleStyle(.checkbox).labelsHidden().disabled(package == nil)
            AsyncImage(url: item.artwork) { image in
                image.resizable().scaledToFit()
            } placeholder: { Image(systemName: "waveform").foregroundStyle(.secondary) }
                .frame(width: 102, height: 57).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Link(destination: item.page) { Text(item.name).font(.headline).foregroundStyle(.primary) }
                    if item.prototype { Text("PROTOTYP").foregroundStyle(gold).font(.caption.bold()) }
                    if package?.beta == true { Text("BETA").foregroundStyle(gold).font(.caption.bold()) }
                }
                if let package {
                    Text(update || status?.state == .current ? package.formats : "v\(package.version)   ·   \(package.formats)").foregroundStyle(.secondary).monospacedDigit()
                    if let error = model.errors[package.key] { Text(error).font(.caption).foregroundStyle(gold) }
                } else {
                    Text(item.packages.isEmpty ? "Abruf fehlgeschlagen" : "Variante nicht verfügbar").foregroundStyle(.secondary)
                }
            }
            Spacer()
            if let status {
                VStack(alignment: .trailing, spacing: 4) {
                    Text(status.versionText).font(.system(size: 13, weight: .semibold, design: .monospaced))
                    Text(status.label).font(.callout.weight(.medium))
                        .foregroundStyle(update || status.versions.count > 1 ? gold : mint)
                    if status.versions.count > 1 {
                        Text("Lokal: " + status.versions.joined(separator: ", "))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                .multilineTextAlignment(.trailing)
                .accessibilityElement(children: .combine)
            }
            if let package {
                if let file = model.saved[package.key] {
                    Button("Im Finder zeigen", systemImage: "checkmark.circle.fill") {
                        NSWorkspace.shared.activateFileViewerSelecting([file])
                    }.labelStyle(.iconOnly).buttonStyle(.plain).foregroundStyle(mint)
                }
                Button(update ? "Update laden" : "Laden", systemImage: "arrow.down") {
                    model.load([item], variant: variant)
                }
                    .frame(width: 128, alignment: .trailing)
                    .disabled(model.busy)
            }
        }.padding(.vertical, 11)
    }
}
