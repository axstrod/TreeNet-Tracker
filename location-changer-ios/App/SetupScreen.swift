import SwiftUI
import UniformTypeIdentifiers

/// The App Store app that carries the loopback VPN. A sideloaded app can't run one itself on a free Apple ID.
enum ClashMi {
    static let store = URL(string: "https://apps.apple.com/app/clash-mi/id6744321968")!
    static let open = URL(string: "clashmi://connect")!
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
                Section {
                    if engine.isPaired {
                        Label("Paired", systemImage: "checkmark.circle.fill").foregroundStyle(Color("Accent"))
                    } else {
                        Text("Plug in to your PC, open Location Changer there and choose **Set up the iPhone app**.")
                    }
                } header: {
                    Text("1. Pair with your PC, once")
                } footer: {
                    Text("Changing your passcode undoes this. Then do it again.")
                }

                Section {
                    Link("Get Clash Mi from the App Store", destination: ClashMi.store)
                    Link("Add the loopback profile", destination: ClashMi.addProfile)
                } header: {
                    Text("2. Add the loopback VPN")
                } footer: {
                    Text("iOS only lets the app talk to your iPhone's own developer connection through a VPN. This profile sends nothing to a server. In Clash Mi, select loopback.yaml and turn it on.")
                }

                Section("When you use it") {
                    Text("Turn on Clash Mi before you change your location, and leave it on.")
                    Text("With no Wi-Fi around, turn on Airplane Mode, change your location, then turn Airplane Mode off.")
                    Text("Leave this app in the background. Swiping it away brings your real location back.")
                    Text("After restarting your iPhone, do the first change on Wi-Fi.")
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
