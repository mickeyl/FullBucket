import Foundation
import Observation
import notify

@MainActor @Observable
final class BatchProgress {
    enum Phase: String {
        case waiting = "Waiting for authorization"
        case downloading = "Downloading"
        case checking = "Checking"
        case installing = "Installing"
        case refreshing = "Refreshing library"
    }

    private let names: [String]
    private(set) var phase: Phase
    private(set) var index = 0
    private(set) var units = 0

    init(names: [String], phase: Phase) {
        precondition(!names.isEmpty)
        self.names = names
        self.phase = phase
    }

    var total: Int { names.count * 100 }
    var percent: Int { units * 100 / total }
    var label: String {
        if units == total || phase == .waiting { return phase.rawValue }
        return "\(phase.rawValue) \(index + 1) of \(names.count) · \(names[index])"
    }

    func begin(_ index: Int, phase: Phase) {
        guard names.indices.contains(index), index >= self.index else { return }
        self.index = index
        self.phase = phase
        units = max(units, index * 100)
    }

    func downloadCallback(for index: Int) -> @Sendable (Int) -> Void {
        { [weak self] value in
            Task { @MainActor in
                guard let self, self.index == index, self.phase == .downloading else { return }
                self.units = max(self.units, index * 100 + min(99, value))
            }
        }
    }

    func installationAdvanced(to value: Int) {
        guard value >= units, value < total else { return }
        begin(value / 100, phase: .installing)
        units = value
    }

    func finish() {
        phase = .refreshing
        units = total
    }
}

// AppleScript returns stdout only when the entire privileged command finishes.
// Darwin notifications carry display-only progress, never installation results.
struct InstallationChannel: Sendable {
    private let id = UUID()
    var name: String { "FullBucket.progress." + id.uuidString }

    func observe(_ update: @escaping @MainActor @Sendable (Int) -> Void) throws -> Int32 {
        var token: Int32 = 0
        let result = notify_register_dispatch(name, &token, .main) { registration in
            var state: UInt64 = 0
            guard notify_get_state(registration, &state) == 0, let value = Int(exactly: state) else { return }
            MainActor.assumeIsolated { update(value) }
        }
        guard result == 0 else { throw InstallError("Could not start installation progress reporting.") }
        return token
    }

    static func stop(_ token: Int32) { notify_cancel(token) }
}
