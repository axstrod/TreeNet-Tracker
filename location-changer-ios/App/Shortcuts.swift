import AppIntents
import UIKit

/// Ways to move without finding a button: Siri, the Shortcuts app, and holding the app's icon.
@MainActor
enum Shortcuts {
    private static let move = "move"
    private static let restore = "restore"

    /// iOS shows at most four of these.
    static func update(_ places: [Place]) {
        UIApplication.shared.shortcutItems = places.prefix(3).map {
            UIApplicationShortcutItem(
                type: move, localizedTitle: $0.name, localizedSubtitle: nil,
                icon: UIApplicationShortcutIcon(systemImageName: "mappin"),
                userInfo: ["id": $0.id.uuidString as NSString])
        } + [
            UIApplicationShortcutItem(
                type: restore, localizedTitle: "Real location", localizedSubtitle: nil,
                icon: UIApplicationShortcutIcon(systemImageName: "location"))
        ]
        PhraseShortcuts.updateAppShortcutParameters()
    }

    @discardableResult
    static func run(_ item: UIApplicationShortcutItem) -> Bool {
        if item.type == restore {
            Engine.shared.restore()
            return true
        }
        let id = item.userInfo?["id"] as? String
        guard let place = Places.shared.all.first(where: { $0.id.uuidString == id }) else { return false }
        Engine.shared.move(to: place)
        return true
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication, configurationForConnecting session: UISceneSession,
        options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name: nil, sessionRole: session.role)
        configuration.delegateClass = SceneDelegate.self
        return configuration
    }
}

final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        if let item = options.shortcutItem { Shortcuts.run(item) }
    }

    func windowScene(
        _ windowScene: UIWindowScene, performActionFor item: UIApplicationShortcutItem,
        completionHandler: @escaping (Bool) -> Void
    ) {
        completionHandler(Shortcuts.run(item))
    }
}

struct PlaceEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Saved place"
    static let defaultQuery = PlaceQuery()

    let id: UUID
    let name: String

    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }

    init(_ place: Place) {
        id = place.id
        name = place.name
    }
}

struct PlaceQuery: EntityStringQuery {
    @MainActor
    func entities(for identifiers: [UUID]) async throws -> [PlaceEntity] {
        Places.shared.all.filter { identifiers.contains($0.id) }.map(PlaceEntity.init)
    }

    @MainActor
    func entities(matching string: String) async throws -> [PlaceEntity] {
        Places.shared.all.filter { $0.name.localizedCaseInsensitiveContains(string) }.map(PlaceEntity.init)
    }

    @MainActor
    func suggestedEntities() async throws -> [PlaceEntity] {
        Places.shared.all.map(PlaceEntity.init)
    }
}

struct MoveIntent: AppIntent {
    static let title: LocalizedStringResource = "Move my iPhone"
    static let description = IntentDescription("Sets a fake location at one of your saved places.")
    /// iOS only lets an app start staying awake in the background while it is on the screen.
    static let openAppWhenRun = true

    @Parameter(title: "Place") var place: PlaceEntity

    @MainActor
    func perform() async throws -> some IntentResult {
        guard let saved = Places.shared.all.first(where: { $0.id == place.id }) else {
            throw $place.needsValueError("Which place?")
        }
        Engine.shared.move(to: saved)
        return .result()
    }
}

struct RestoreIntent: AppIntent {
    static let title: LocalizedStringResource = "Go back to my real location"
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        Engine.shared.restore()
        return .result()
    }
}

struct PhraseShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: MoveIntent(),
            phrases: [
                "Move me to \(\.$place) with \(.applicationName)",
                "Move me to \(\.$place) in \(.applicationName)",
                "Move me with \(.applicationName)",
            ],
            shortTitle: "Move my iPhone", systemImageName: "mappin")
        AppShortcut(
            intent: RestoreIntent(),
            phrases: [
                "Show my real location with \(.applicationName)",
                "Turn off \(.applicationName)",
            ],
            shortTitle: "Real location", systemImageName: "location")
    }
}
