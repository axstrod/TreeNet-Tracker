import SwiftUI
import UniformTypeIdentifiers

/// The App Store app that carries the loopback VPN. A sideloaded app can't run one itself on a free Apple ID.
enum ClashMi {
    static let store = URL(string: "https://apps.apple.com/app/clash-mi/id6744321968")!
    /// Clash Mi turns itself on when this opens it.
    @MainActor
    static func turnOn() {
        #if DEBUG
        if Demo.current != nil { return }
        #endif
        UIApplication.shared.open(URL(string: "clashmi://connect")!) { isInstalled in
            if !isInstalled { UIApplication.shared.open(store) }
        }
    }

    static let addProfile: URL = {
        var link = URLComponents(string: "clashmi://install-config")!
        link.queryItems = [
            URLQueryItem(
                name: "url",
                value: "https://raw.githubusercontent.com/axstrod/treenet-tracker/2df68d4b0e03bbc8de09f738cae9a7bb6e3837bd/location-changer-ios/loopback.yaml"),
            URLQueryItem(name: "name", value: "loopback.yaml"),
        ]
        return link.url!
    }()
}

struct SetupScreen: View {
    @EnvironmentObject private var engine: Engine
    @Environment(\.dismiss) private var dismiss
    @State private var isImporting = false
    @State private var importError: String?

    var body: some View {
        NavigationStack {
            List {
                Section("Ready to move?") {
                    Checks()
                }

                if !engine.isPaired {
                    Section {
                        Text("Plug in to your PC, open Location Changer there and choose **Set up the iPhone app**.")
                    } header: {
                        Text("Pair with your PC, once")
                    } footer: {
                        Text("Changing your passcode undoes this. Then do it again.")
                    }
                }

                Section {
                    Link("Get Clash Mi from the App Store", destination: ClashMi.store)
                    Link("Add the loopback profile", destination: ClashMi.addProfile)
                } header: {
                    Text("Clash Mi, once")
                } footer: {
                    Text("Select loopback.yaml in Clash Mi. To stop turning it on yourself, open its **App Settings**, turn on **Always-on Connection**, then connect once more. This profile sends nothing to a server.")
                }

                Section("Shortcuts") {
                    Text("Say “Move me to Home with Location Changer”, using the name of a saved place.")
                    Text("Hold the app's icon on your Home Screen and pick a place.")
                }

                Section("Good to know") {
                    Text("With no Wi-Fi around, turn on Airplane Mode, change your location, then turn it off.")
                    Text("After restarting your iPhone, open this app on Wi-Fi once. It gets ready by itself.")
                    if let date = Expiry.date {
                        Text("This app works until \(date.formatted(date: .abbreviated, time: .shortened)). Sideload it again before then.")
                    }
                }

                Section {
                    Button("Import a pairing file") { isImporting = true }
                    if let importError { Text(importError).foregroundStyle(.red) }
                } footer: {
                    Text("Only needed if the PC app couldn't copy it for you.")
                }
            }
            .navigationTitle("Setup")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
            .fileImporter(isPresented: $isImporting, allowedContentTypes: [.propertyList, .data]) { result in
                do {
                    try engine.importPairing(from: result.get())
                    importError = nil
                } catch {
                    importError = "That isn't a pairing file from Location Changer."
                }
            }
        }
    }
}
