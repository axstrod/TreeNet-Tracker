import Foundation

struct Place: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var spot: Spot
}

@MainActor
final class Places: ObservableObject {
    @Published private(set) var all: [Place]

    private static let key = "places"

    init() {
        all = UserDefaults.standard.data(forKey: Self.key).flatMap { try? JSONDecoder().decode([Place].self, from: $0) } ?? []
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

    private func save() {
        UserDefaults.standard.set(try? JSONEncoder().encode(all), forKey: Self.key)
    }
}
