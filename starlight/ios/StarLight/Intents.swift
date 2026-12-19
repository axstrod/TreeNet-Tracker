import AppIntents
import Foundation

// Siri & Shortcuts actions. These need no special Apple entitlement, so they work in a
// sideloaded build, and Siri can run them by voice while the iPhone is on CarPlay.

struct LookEntity: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Starlight Look"
    static var defaultQuery = LookQuery()

    var id: UUID
    var name: String

    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }

    init(_ look: Look) {
        id = look.id
        name = look.name
    }
}

struct LookQuery: EntityStringQuery {
    @MainActor
    func entities(for identifiers: [UUID]) async throws -> [LookEntity] {
        LightStore.shared.looks.filter { identifiers.contains($0.id) }.map(LookEntity.init)
    }

    @MainActor
    func entities(matching string: String) async throws -> [LookEntity] {
        let q = string.lowercased()
        return LightStore.shared.looks
            .filter { $0.name.lowercased().contains(q) || q.contains($0.name.lowercased()) }
            .map(LookEntity.init)
    }

    @MainActor
    func suggestedEntities() async throws -> [LookEntity] {
        LightStore.shared.looks.map(LookEntity.init)
    }
}

struct ApplyLookIntent: AppIntent {
    static var title: LocalizedStringResource = "Set Starlight Look"
    static var description = IntentDescription("Switches the starlight headliner to one of your saved looks.")
    static var openAppWhenRun = false

    @Parameter(title: "Look")
    var look: LookEntity

    static var parameterSummary: some ParameterSummary { Summary("Set starlights to \(\.$look)") }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let store = LightStore.shared
        guard let found = store.looks.first(where: { $0.id == look.id }) else {
            return .result(dialog: "I couldn't find that look.")
        }
        try await store.apply(found)
        return .result(dialog: "\(found.name) is on.")
    }
}

struct NextLookIntent: AppIntent {
    static var title: LocalizedStringResource = "Next Starlight Look"
    static var description = IntentDescription("Cycles to the next saved look.")
    static var openAppWhenRun = false

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let look = try await LightStore.shared.nextLook() else {
            return .result(dialog: "You don't have any saved looks yet.")
        }
        return .result(dialog: "\(look.name).")
    }
}

struct TurnOnIntent: AppIntent {
    static var title: LocalizedStringResource = "Turn Starlights On"
    static var openAppWhenRun = false

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        try await LightStore.shared.setPower(true)
        return .result(dialog: "Starlights on.")
    }
}

struct TurnOffIntent: AppIntent {
    static var title: LocalizedStringResource = "Turn Starlights Off"
    static var openAppWhenRun = false

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        try await LightStore.shared.setPower(false)
        return .result(dialog: "Starlights off.")
    }
}

struct SpeedUpIntent: AppIntent {
    static var title: LocalizedStringResource = "Speed Up Starlights"
    static var openAppWhenRun = false

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let v = try await LightStore.shared.nudgeSpeed(40)
        return .result(dialog: "Speed \(v * 100 / 255) percent.")
    }
}

struct SlowDownIntent: AppIntent {
    static var title: LocalizedStringResource = "Slow Down Starlights"
    static var openAppWhenRun = false

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let v = try await LightStore.shared.nudgeSpeed(-40)
        return .result(dialog: "Speed \(v * 100 / 255) percent.")
    }
}

struct BrighterIntent: AppIntent {
    static var title: LocalizedStringResource = "Brighten Starlights"
    static var openAppWhenRun = false

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let v = try await LightStore.shared.nudgeBrightness(50)
        return .result(dialog: "Brightness \(v * 100 / 255) percent.")
    }
}

struct DimmerIntent: AppIntent {
    static var title: LocalizedStringResource = "Dim Starlights"
    static var openAppWhenRun = false

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let v = try await LightStore.shared.nudgeBrightness(-50)
        return .result(dialog: "Brightness \(v * 100 / 255) percent.")
    }
}

/// Voice phrases Siri knows without any setup. Every phrase must include the app name.
struct StarLightShortcuts: AppShortcutsProvider {
    static var shortcutTileColor: ShortcutTileColor = .purple

    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: ApplyLookIntent(), phrases: [
            "Set \(.applicationName) to \(\.$look)",
            "Switch \(.applicationName) to \(\.$look)",
            "\(.applicationName) \(\.$look)",
        ], shortTitle: "Set Look", systemImageName: "sparkles")
        AppShortcut(intent: NextLookIntent(), phrases: [
            "Next \(.applicationName) look",
            "Change \(.applicationName)",
        ], shortTitle: "Next Look", systemImageName: "forward.fill")
        AppShortcut(intent: TurnOnIntent(), phrases: [
            "Turn on \(.applicationName)",
            "\(.applicationName) on",
        ], shortTitle: "Turn On", systemImageName: "lightbulb.fill")
        AppShortcut(intent: TurnOffIntent(), phrases: [
            "Turn off \(.applicationName)",
            "\(.applicationName) off",
        ], shortTitle: "Turn Off", systemImageName: "lightbulb.slash")
        AppShortcut(intent: SpeedUpIntent(), phrases: [
            "Speed up \(.applicationName)",
            "Faster \(.applicationName)",
        ], shortTitle: "Faster", systemImageName: "hare.fill")
        AppShortcut(intent: SlowDownIntent(), phrases: [
            "Slow down \(.applicationName)",
            "Slower \(.applicationName)",
        ], shortTitle: "Slower", systemImageName: "tortoise.fill")
        AppShortcut(intent: BrighterIntent(), phrases: [
            "Brighten \(.applicationName)",
            "Make \(.applicationName) brighter",
        ], shortTitle: "Brighter", systemImageName: "sun.max.fill")
        AppShortcut(intent: DimmerIntent(), phrases: [
            "Dim \(.applicationName)",
            "Make \(.applicationName) dimmer",
        ], shortTitle: "Dimmer", systemImageName: "moon.fill")
    }
}
