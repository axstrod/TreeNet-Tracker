import SwiftUI

@main
struct StarLightApp: App {
    @StateObject private var store = LightStore.shared
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(store)
                .preferredColorScheme(.dark)
                .tint(.purple)
                .task {
                    StarLightShortcuts.updateAppShortcutParameters()
                    await store.connect()
                }
                .onChange(of: scenePhase) { _, phase in
                    if phase == .active { Task { await store.connect() } }
                }
        }
    }
}

struct ContentView: View {
    @EnvironmentObject var store: LightStore

    var body: some View {
        TabView {
            ControlView()
                .tabItem { Label("Lights", systemImage: "slider.horizontal.3") }
            DesignerView()
                .tabItem { Label("Design", systemImage: "sparkles") }
            LooksView()
                .tabItem { Label("Looks", systemImage: "square.grid.2x2.fill") }
            CarSetupView()
                .tabItem { Label("Car", systemImage: "car.fill") }
        }
    }
}

/// Small connection badge used at the top of screens.
struct ConnectionBadge: View {
    @EnvironmentObject var store: LightStore

    var body: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(store.connected ? Color.green : Color.orange)
                .frame(width: 8, height: 8)
            Text(store.connected ? (store.deviceName ?? "Connected") : (store.host.isEmpty ? "Not set up" : "Not connected"))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}
