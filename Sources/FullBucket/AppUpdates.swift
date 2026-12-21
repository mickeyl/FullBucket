import Sparkle
import SwiftUI

@MainActor
final class AppUpdates: NSObject, SPUUpdaterDelegate {
    let library = Library()
    private lazy var controller = SPUStandardUpdaterController(
        startingUpdater: true, updaterDelegate: self, userDriverDelegate: nil
    )

    var updater: SPUUpdater { controller.updater }

    func updaterShouldRelaunchApplication(_ updater: SPUUpdater) -> Bool {
        library.job == nil && library.review == nil
    }
}

struct UpdateCommand: View {
    let updater: SPUUpdater
    @State private var enabled = false

    var body: some View {
        Button("Check for Updates…") { updater.checkForUpdates() }
            .disabled(!enabled)
            .onReceive(updater.publisher(for: \.canCheckForUpdates)) { enabled = $0 }
    }
}

struct UpdateSettings: View {
    let updater: SPUUpdater
    @State private var automatic = false

    var body: some View {
        Toggle("Automatically check for downloader updates", isOn: Binding(
            get: { automatic },
            set: { updater.automaticallyChecksForUpdates = $0 }
        ))
        .onReceive(updater.publisher(for: \.automaticallyChecksForUpdates)) { automatic = $0 }
    }
}
