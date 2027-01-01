import SwiftUI

/// What a move needs, each marked ready or not, with a button that fixes it.
struct Checks: View {
    @EnvironmentObject private var engine: Engine
    var showSetup: (() -> Void)?

    var body: some View {
        VStack(spacing: 10) {
            if engine.isPaired {
                row("Paired with your PC", .ready)
            } else {
                row("Not paired with your PC", .wrong, showSetup == nil ? nil : "Show me how") { showSetup?() }
            }
            switch engine.isClashOn {
            case _ where engine.isConnected, true?: row("Clash Mi is on", .ready)
            case nil: row("Checking Clash Mi", .busy)
            default: row("Clash Mi is off", .wrong, "Turn on") { ClashMi.turnOn() }
            }
            switch engine.network {
            case _ where engine.isConnected: row("Connected", .ready)
            case .wifi: row("On Wi-Fi", .ready)
            case .none: row("No network (Airplane Mode)", .ready)
            case .mobileData: row("Mobile data only: turn on Airplane Mode", .wrong)
            }
            switch engine.files {
            case .saved: row("Apple's files are saved", .ready)
            case .downloading: row("Saving Apple's files", .busy)
            case .missing:
                row("Apple's files aren't saved", .wrong, "Download") { Task { try? await engine.saveFiles() } }
            }
        }
    }

    private enum State { case ready, busy, wrong }

    private func row(_ title: String, _ state: State, _ fix: String? = nil, _ action: @escaping () -> Void = {}) -> some View {
        HStack(spacing: 10) {
            Group {
                switch state {
                case .ready: Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.accent)
                case .busy: ProgressView().controlSize(.small)
                case .wrong: Image(systemName: "xmark.circle.fill").foregroundStyle(.red)
                }
            }
            .frame(width: 22)
            Text(title)
            Spacer()
            if let fix {
                Button(fix, action: action).buttonStyle(.bordered).controlSize(.small)
            }
        }
        .frame(minHeight: 30)
    }
}

extension Engine {
    /// Whether every check passes, so a move should work right away.
    var isReady: Bool {
        isConnected || (isPaired && isClashOn == true && network != .mobileData && files == .saved)
    }
}
