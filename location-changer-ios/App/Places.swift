import CoreLocation
import SwiftUI

struct Place: Codable, Identifiable, Equatable {
    static let unnamed = "Dropped pin"

    var id = UUID()
    var name: String
    var spot: Spot

    /// The nearest street or landmark, or nil when offline.
    static func lookUpName(of spot: Spot) async -> String? {
        let location = CLLocation(latitude: spot.latitude, longitude: spot.longitude)
        guard let found = try? await CLGeocoder().reverseGeocodeLocation(location).first else { return nil }
        return found.areasOfInterest?.first ?? found.name ?? found.locality
    }
}

/// The place of the latest move, where the map opens next time.
enum LastPlace {
    private static let key = "lastPlace"

    static func save(_ place: Place) {
        UserDefaults.standard.set(try? JSONEncoder().encode(place), forKey: key)
    }

    static var value: Place? {
        UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(Place.self, from: $0) }
    }
}

@MainActor
final class Places: ObservableObject {
    static let shared = Places()

    @Published private(set) var all: [Place]

    private static let key = "places"

    private init() {
        all = UserDefaults.standard.data(forKey: Self.key).flatMap { try? JSONDecoder().decode([Place].self, from: $0) } ?? []
        #if DEBUG
        if let demo = Demo.current { all = demo == .setup ? [] : Demo.saved }
        #endif
    }

    func add(_ name: String, _ spot: Spot) {
        all.removeAll { $0.spot == spot }
        all.insert(Place(name: name, spot: spot), at: 0)
        save()
    }

    func remove(at offsets: IndexSet) {
        all.remove(atOffsets: offsets)
        save()
    }

    func remove(_ place: Place) {
        all.removeAll { $0.id == place.id }
        save()
    }

    private func save() {
        UserDefaults.standard.set(try? JSONEncoder().encode(all), forKey: Self.key)
        Shortcuts.update(all)
    }
}
