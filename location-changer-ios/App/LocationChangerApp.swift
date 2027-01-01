import SwiftUI

@main
struct LocationChangerApp: App {
    @UIApplicationDelegateAdaptor private var delegate: AppDelegate
    @StateObject private var engine = Engine.shared
    @StateObject private var places = Places.shared
    @Environment(\.scenePhase) private var scene

    var body: some Scene {
        WindowGroup {
            MapScreen()
                .environmentObject(engine)
                .environmentObject(places)
                .tint(Color.accent)
                .onChange(of: scene, initial: true) { _, now in
                    switch now {
                    case .active:
                        engine.opened()
                        Expiry.scheduleReminder()
                        Shortcuts.update(places.all)
                    case .background: engine.closed()
                    default: break
                    }
                }
        }
    }
}
