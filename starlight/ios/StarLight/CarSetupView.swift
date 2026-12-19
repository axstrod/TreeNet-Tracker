import SwiftUI

/// Connect to the controller, and see how Siri / CarPlay control works.
struct CarSetupView: View {
    @EnvironmentObject var store: LightStore
    @StateObject private var discovery = WLEDDiscovery()
    @State private var hostField = ""
    @State private var testing = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("IP address, e.g. 172.20.10.5", text: $hostField)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Button {
                        Task { await useHost(hostField) }
                    } label: {
                        Label(testing ? "Connecting…" : "Connect", systemImage: "antenna.radiowaves.left.and.right")
                    }
                    .disabled(testing || hostField.isEmpty)
                    Button {
                        hostField = "4.3.2.1"
                        Task { await useHost("4.3.2.1") }
                    } label: {
                        Label("Use the controller's own Wi-Fi (WLED-AP)", systemImage: "wifi")
                    }
                } header: {
                    Text("Controller")
                } footer: {
                    statusFooter
                }

                Section {
                    if discovery.found.isEmpty {
                        HStack {
                            Text(discovery.searching ? "Looking for controllers…" : "None found yet")
                                .foregroundStyle(.secondary)
                            Spacer()
                            if discovery.searching { ProgressView() }
                        }
                    }
                    ForEach(discovery.found) { item in
                        Button {
                            hostField = item.host
                            Task { await useHost(item.host) }
                        } label: {
                            VStack(alignment: .leading) {
                                Text(item.name)
                                Text(item.host).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                    Button("Search again") { discovery.start() }
                } header: {
                    Text("Found on this Wi-Fi")
                }

                Section {
                    PhraseRow(phrase: "Turn on StarLight")
                    PhraseRow(phrase: "Turn off StarLight")
                    PhraseRow(phrase: "StarLight \(store.looks.first?.name ?? "Galaxy")")
                    PhraseRow(phrase: "Next StarLight look")
                    PhraseRow(phrase: "Speed up StarLight / Slow down StarLight")
                    PhraseRow(phrase: "Brighten StarLight / Dim StarLight")
                } header: {
                    Text("Siri & CarPlay")
                } footer: {
                    Text("Say \"Hey Siri\" or hold the voice button on your steering wheel while on CarPlay. Every saved look works by name. The same actions are in the Shortcuts app if you want to build your own. Open StarLight once after each install so iOS asks for Local Network access; say Allow.")
                }

                Section("How it connects") {
                    Text("""
                    StarLight sends commands over Wi-Fi to an ESP32 running WLED in your car. Two ways to link them:

                    1. Personal Hotspot (best with CarPlay): in WLED's Wi-Fi settings, join your iPhone's hotspot. Turn on Personal Hotspot and Maximize Compatibility on the phone.

                    2. Controller's own Wi-Fi: join the "WLED-AP" network on the phone and tap the button above. Simple, but the phone may drop it for a network with internet, and wireless CarPlay may not like it.

                    If your car has its own Wi-Fi hotspot, putting both the controller and the phone on it works too.
                    """)
                    .font(.footnote)
                }
            }
            .navigationTitle("Car setup")
            .onAppear {
                hostField = store.host
                discovery.start()
            }
            .onDisappear { discovery.stop() }
        }
    }

    @ViewBuilder private var statusFooter: some View {
        if store.connected {
            Text("Connected to \(store.deviceName ?? "WLED")\(store.ledCount.map { ", \($0) LEDs" } ?? "")\(store.firmware.map { ", WLED \($0)" } ?? "").")
                .foregroundStyle(.green)
        } else if let err = store.lastError {
            Text(err).foregroundStyle(.orange)
        } else {
            Text("Find the IP in the WLED app or on your router, or pick one found below.")
        }
    }

    private func useHost(_ host: String) async {
        testing = true
        store.host = WLEDClient(host: host).host
        await store.connect()
        testing = false
    }
}

struct PhraseRow: View {
    let phrase: String
    var body: some View {
        Label("\u{201C}\(phrase)\u{201D}", systemImage: "waveform")
            .font(.callout)
    }
}
