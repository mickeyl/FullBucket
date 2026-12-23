import SwiftUI

@main
struct DownloaderApp: App {
    @State private var info: InfoPage?
    private let updates = AppUpdates()

    init() {
        _ = updates.updater
    }

    var body: some Scene {
        Window("Full Bucket Downloader", id: "library") {
            LibraryView(model: updates.library)
                .sheet(item: $info) { page in DownloaderInfo(page: page) }
                .onAppear {
                    if let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String,
                       UserDefaults.standard.string(forKey: "newsVersion") != version {
                        info = .news
                    }
                }
                .frame(minWidth: 790, minHeight: 540)
                .preferredColorScheme(.dark)
        }
        .defaultSize(width: 920, height: 760)
        .windowStyle(.hiddenTitleBar)
        .commands {
            CommandGroup(after: .appInfo) {
                UpdateCommand(updater: updates.updater)
                    .disabled(updates.library.job != nil || updates.library.review != nil)
            }
            CommandGroup(replacing: .appInfo) {
                Button(InfoPage.about.title) { info = .about }
                Button(InfoPage.news.title) { info = .news }
            }
        }
        Settings {
            Form {
                UpdateSettings(updater: updates.updater)
                FormatPicker()
                Text("This setting applies to all downloads. Unavailable formats are skipped. N formats have a fixed window size for older Macs and replace the regular build of the same format. SequencAir includes a standalone app in place of the Audio Unit.")
                    .foregroundStyle(.secondary)
                Link("Full Bucket Music installation guide", destination: Site.base.appending(path: "mac.html"))
            }.padding(24).frame(width: 440)
        }
    }
}

private enum Tab: String, CaseIterable {
    case all = "All", installed = "Installed", updates = "Updates", selected = "Selected"
}

private let mint = Color(red: 0.39, green: 0.89, blue: 0.79)
private let gold = Color(red: 1, green: 0.76, blue: 0.45)

struct LibraryView: View {
    let model: Library
    @State private var tab = Tab.all
    @State private var query = ""
    @State private var selected = Set<String>()
    @AppStorage("formats") private var formats = Formats.initial
    @Environment(\.scenePhase) private var phase

    private func matches(_ item: Product, _ filter: Tab) -> Bool {
        switch filter {
        case .all: return true
        case .installed: return model.inventory.status(item, formats) != nil
        case .selected: return selected.contains(item.id)
        case .updates: return model.inventory.status(item, formats)?.state == .update
        }
    }

    var body: some View {
        let rows = model.products.filter {
            matches($0, tab) && (query.isEmpty || $0.name.localizedCaseInsensitiveContains(query) || $0.id.localizedCaseInsensitiveContains(query))
        }
        let available = Set(rows.filter { !$0.downloads(formats, pins: model.pins).isEmpty }.map(\.id))
        let batch = model.products.filter { selected.contains($0.id) && !$0.downloads(formats, pins: model.pins).isEmpty }
        @Bindable var library = model
        VStack(spacing: 0) {
            header
            HStack {
                Picker("View", selection: $tab) {
                    ForEach(Tab.allCases, id: \.self) { filter in
                        Text("\(filter.rawValue)  \(model.products.filter { matches($0, filter) }.count)").tag(filter)
                    }
                }.pickerStyle(.segmented).labelsHidden().fixedSize()
                Spacer()
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Search plug-ins", text: $query).textFieldStyle(.plain).frame(width: 155)
                if !query.isEmpty {
                    Button("Clear", systemImage: "xmark.circle.fill") { query = "" }.labelStyle(.iconOnly)
                }
            }.padding(.horizontal, 22).padding(.bottom, 14)
            if !model.summary.isEmpty {
                HStack {
                    Text(model.summary).lineLimit(2)
                    Button("Dismiss", systemImage: "xmark.circle") { model.summary = "" }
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
                    ContentUnavailableView(model.checking ? "Loading catalog" : "No matches", systemImage: "waveform")
                }
            }
            Divider()
            HStack(spacing: 14) {
                if let progress = model.progress {
                    VStack(spacing: 5) {
                        HStack {
                            Text(progress.label).lineLimit(1).truncationMode(.middle)
                            Spacer()
                            Text("\(progress.percent)%").foregroundStyle(mint)
                        }
                        .monospacedDigit()
                        ProgressView(value: Double(progress.units), total: Double(progress.total))
                            .progressViewStyle(.linear)
                            .accessibilityLabel(progress.label)
                    }
                    if !model.installing { Button("Cancel") { model.job?.cancel() } }
                } else {
                    Button("Select All Visible") { selected.formUnion(available) }.disabled(available.isEmpty)
                    Button("Clear Selection") { selected.removeAll() }.disabled(selected.isEmpty)
                    Spacer()
                    let updates = rows.filter { matches($0, .updates) }
                    let targets = batch.isEmpty ? updates : batch
                    Menu {
                        Button("Download Only") { model.load(targets, formats: formats) }
                    } label: {
                        Text(batch.isEmpty ? "Install Updates (\(updates.count))" : "Install Selected (\(batch.count))")
                    } primaryAction: {
                        model.prepare(targets, formats: formats)
                    }
                    .fixedSize().disabled(targets.isEmpty || model.busy)
                }
                Button("Downloads", systemImage: "folder") { model.showFolder() }.labelStyle(.iconOnly)
            }.padding(.horizontal, 18).frame(height: 62)
        }
        .background(Color(red: 0.076, green: 0.083, blue: 0.10))
        .tint(mint)
        .sheet(item: $library.review) { review in
            ReviewView(review: review) {
                review.cleanUp()
                model.review = nil
                model.summary = "Installation canceled"
            } install: {
                model.install(review) { selected.subtract($0) }
            }
        }
        .task { await model.refresh(force: false) }
        .onChange(of: formats) { selected.removeAll() }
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
                FormatPicker().disabled(model.busy).frame(width: 260)
                Text(formats.variants.count == 1 ? formats.variants[0].description : "\(formats.variants.count) packages per plug-in").font(.caption).foregroundStyle(.secondary)
            }
            if model.checking {
                ProgressView().controlSize(.small)
            } else {
                Button("Refresh", systemImage: "arrow.clockwise") {
                    Task { await model.refresh(force: true) }
                }.labelStyle(.iconOnly).keyboardShortcut("r").disabled(model.busy)
            }
            SettingsLink().labelStyle(.iconOnly)
        }.padding(.horizontal, 22).padding(.top, 13).padding(.bottom, 20)
    }

    private func row(_ item: Product) -> some View {
        let downloads = item.downloads(formats, pins: model.pins)
        let package = downloads.first?.package
        let label = downloads.map(\.label).joined(separator: " · ")
        let files = downloads.compactMap { model.saved[$0.package.key] }
        let reviewed = downloads.contains { model.metadata.reviewedPin($0) != nil }
        let status = model.inventory.status(item, formats)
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
                    if item.prototype { Text("PROTOTYPE").foregroundStyle(gold).font(.caption.bold()) }
                    if downloads.contains(where: \.package.beta) { Text("BETA").foregroundStyle(gold).font(.caption.bold()) }
                }
                if let package {
                    Text(update || status?.state == .current ? label : "v\(model.pins[package.key]?.primaryVersion ?? package.version)   ·   \(label)").foregroundStyle(.secondary).monospacedDigit()
                    ForEach(downloads, id: \.package.key) { download in
                        if let error = model.errors[download.package.key] {
                            Text(download.label + " · " + error).font(.caption).foregroundStyle(gold)
                        }
                    }
                } else {
                    Text(item.packages.isEmpty ? "Couldn’t load package details" : "Selected formats unavailable").foregroundStyle(.secondary)
                }
            }
            Spacer()
            if let status {
                VStack(alignment: .trailing, spacing: 4) {
                    Text(status.versionText).font(.system(size: 13, weight: .semibold, design: .monospaced))
                    Text(status.label).font(.callout.weight(.medium))
                        .foregroundStyle(update || status.versions.count > 1 ? gold : mint)
                    if status.versions.count > 1 {
                        Text("Installed: " + status.versions.joined(separator: ", "))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                .multilineTextAlignment(.trailing)
                .accessibilityElement(children: .combine)
            }
            ZStack {
                if !files.isEmpty {
                    Button("Show in Finder", systemImage: "checkmark.circle.fill") {
                        NSWorkspace.shared.activateFileViewerSelecting(files)
                    }
                    .labelStyle(.iconOnly).buttonStyle(.plain).foregroundStyle(mint)
                    .help("Show downloaded package in Finder")
                }
            }
            .frame(width: 18)
            ZStack {
                if package != nil {
                    if let status, status.canOpen, status.missing.isEmpty {
                        Menu {
                            if reviewed {
                                Button(status.state == .newer ? "Install Older Version…" : "Reinstall…") {
                                    model.prepare([item], formats: formats)
                                }
                            }
                            Button("Download Only") { model.load([item], formats: formats) }
                        } label: {
                            Text(status.application == nil ? "Show in Finder" : "Open")
                        } primaryAction: {
                            if let app = status.application {
                                if !NSWorkspace.shared.open(app) {
                                    model.notice = "Couldn’t open " + item.name
                                }
                            } else {
                                NSWorkspace.shared.activateFileViewerSelecting(status.plugins)
                            }
                        }
                    } else if !reviewed {
                        Button("Download Only") { model.load([item], formats: formats) }
                            .help("This package is awaiting review. Refresh to check for new verification data.")
                    } else {
                        Menu {
                            Button("Download Only") { model.load([item], formats: formats) }
                        } label: {
                            Text(update ? "Update" : "Install")
                        } primaryAction: {
                            model.prepare([item], formats: formats)
                        }
                    }
                }
            }
            .frame(width: 128)
            .disabled(model.busy)
        }.padding(.vertical, 11)
    }
}

private enum InfoPage: String, Identifiable {
    case about, news
    var id: String { rawValue }
    static let de = Locale.preferredLanguages.first?.hasPrefix("de") == true
    var title: String {
        self == .about ? (Self.de ? "Über Full Bucket Downloader" : "About Full Bucket Downloader")
                       : (Self.de ? "Was ist neu?" : "What’s New")
    }
}

private struct DownloaderInfo: View {
    @State var page: InfoPage
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        let de = InfoPage.de
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "–"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "–"
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 16) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 86, height: 86)
                VStack(alignment: .leading) {
                    Text("Full Bucket Downloader").font(.title.bold())
                    Text("Version \(version) (\(build))").foregroundStyle(.secondary)
                }
            }
            Divider()
            if page == .news {
                Text(page.title).font(.title2.bold()).foregroundStyle(.cyan)
                Text(de ? "FB Subverb ist jetzt in allen angebotenen macOS-Formaten installierbar." : "You can now install FB Subverb in all available macOS formats.")
                Text(de ? "Neu geprüfte Pakete kannst du ohne App-Update installieren. Die signierte Liste wird beim Start und mit ⌘R aktualisiert." : "Install newly reviewed packages without updating the app. The signed list refreshes at launch and when you press ⌘R.")
                Text(de ? "Offline verwendet die App die letzte geprüfte Liste." : "Offline, the app uses the last verified list.")
            } else {
                Text(de ? "Inoffizielles Installationsprogramm. Björn Arlt (fullbucket.de) bietet dafür keinen Support." : "This is an unofficial installer. Björn Arlt (fullbucket.de) does not provide support for it.")
                HStack {
                    Link("mickeyl", destination: URL(string: "https://github.com/mickeyl")!)
                    Link("GitHub issue", destination: URL(string: "https://github.com/mickeyl/FullBucket/issues/new")!)
                }
            }
            HStack {
                Button(page == .about ? InfoPage.news.title : InfoPage.about.title) { page = page == .about ? .news : .about }
                Spacer()
                Button(de ? "Fertig" : "Done") { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }.padding(28).frame(width: 480).fixedSize(horizontal: false, vertical: true)
            .background(Color.cyan.opacity(0.06))
            .onAppear { if page == .news { UserDefaults.standard.set(version, forKey: "newsVersion") } }
    }
}
