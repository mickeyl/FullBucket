import SwiftUI

struct ReviewView: View {
    let review: Review
    let cancel: () -> Void
    let install: () -> Void
    @State private var accepted = false
    @State private var selection: String?

    private var current: Prepared? {
        review.packages.first { $0.id == selection } ?? review.packages.first
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("Installation prüfen", systemImage: "shippingbox").font(.title2.bold())
            Text("Die Pakete von fullbucket.de haben keine verifizierte Herausgebersignatur. Die Prüfsummen stimmen mit den im Downloader hinterlegten Dateien überein. Bitte schließe alle Audio-Hosts.")
                .fixedSize(horizontal: false, vertical: true)
            if !review.skipped.isEmpty {
                Text("Übersprungen: " + review.skipped.joined(separator: ", "))
                    .foregroundStyle(.orange).lineLimit(3).help(review.skipped.joined(separator: ", "))
            }
            HStack(spacing: 16) {
                List(review.packages, selection: $selection) { package in
                    VStack(alignment: .leading, spacing: 3) {
                        Text(package.name).fontWeight(.medium)
                        Text("v" + package.pin.primaryVersion).font(.caption)
                    }.padding(.vertical, 3)
                }.frame(width: 185)
                if let current {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(current.name).font(.headline)
                            ForEach(current.pin.targets, id: \.path) { target in
                                Text(target.path + " · " + target.version).font(.caption).foregroundStyle(.secondary)
                            }
                            Divider()
                            Text(verbatim: current.terms).font(.callout).textSelection(.enabled)
                        }.frame(maxWidth: .infinity, alignment: .leading)
                    }.id(current.id)
                }
            }
            Toggle("Ich akzeptiere die Lizenzbedingungen aller aufgeführten Pakete.", isOn: $accepted)
            HStack {
                Text("Eine macOS-Freigabe für die gesamte Auswahl").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Abbrechen", action: cancel).keyboardShortcut(.cancelAction)
                Button(review.packages.count == 1 ? "Installieren" : "\(review.packages.count) Pakete installieren", action: install)
                    .disabled(!accepted).keyboardShortcut(.defaultAction)
            }
        }
        .padding(22).frame(width: 730, height: 510)
        .onAppear { selection = review.packages.first?.id }
        .interactiveDismissDisabled()
    }
}
