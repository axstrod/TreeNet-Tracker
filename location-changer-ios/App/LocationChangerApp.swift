import SwiftUI

@main
struct LocationChangerApp: App {
    @StateObject private var engine = Engine()
    @StateObject private var places = Places()
    @Environment(\.scenePhase) private var scene

    var body: some Scene {
        WindowGroup {
            MapScreen()
                .environmentObject(engine)
                .environmentObject(places)
                .tint(Color("Accent"))
                .onChange(of: scene) { _, now in
                    // The Windows app may have just copied the pairing file in.
                    if now == .active { engine.checkPairing() }
                }
        }
    }
}
