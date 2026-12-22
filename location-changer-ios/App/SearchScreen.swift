import MapKit
import SwiftUI

struct SearchScreen: View {
    @EnvironmentObject private var places: Places
    @Environment(\.dismiss) private var dismiss
    let near: MKCoordinateRegion?
    let onPick: (Place) -> Void

    @State private var query = ""
    @State private var found: [Place] = []
    @State private var message = ""

    var body: some View {
        NavigationStack {
            List {
                if !message.isEmpty { Text(message).foregroundStyle(.secondary) }
                if !found.isEmpty {
                    Section("Results") { ForEach(found, content: row) }
                }
                if !places.all.isEmpty {
                    Section("Saved places") {
                        ForEach(places.all, content: row).onDelete(perform: places.remove)
                    }
                }
            }
            .overlay {
                if places.all.isEmpty, found.isEmpty, message.isEmpty {
                    ContentUnavailableView(
                        "No saved places yet", systemImage: "mappin.and.ellipse",
                        description: Text("Search for an address, or tap the map and save the spot."))
                }
            }
            .searchable(
                text: $query, placement: .navigationBarDrawer(displayMode: .always),
                prompt: "Address, city or 37.33, -121.88")
            .onSubmit(of: .search) { Task { await search() } }
            .navigationTitle("Places")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
        }
    }

    private func row(_ place: Place) -> some View {
        Button {
            onPick(place)
            dismiss()
        } label: {
            VStack(alignment: .leading) {
                Text(place.name)
                Text(place.spot.text).font(.caption).foregroundStyle(.secondary).monospacedDigit()
            }
        }
        .foregroundStyle(.primary)
    }

    private func search() async {
        if let spot = Spot(typed: query) {
            onPick(Place(name: "Dropped pin", spot: spot))
            dismiss()
            return
        }
        found = []
        message = "Searching…"
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = query
        if let near { request.region = near }
        do {
            found = try await MKLocalSearch(request: request).start().mapItems.map {
                let place = $0.placemark.coordinate
                return Place(name: $0.name ?? query, spot: Spot(latitude: place.latitude, longitude: place.longitude))
            }
            message = found.isEmpty ? "Nothing found. Try adding the city." : ""
        } catch {
            message = "Nothing found. Check that you're online, or type coordinates."
        }
    }
}

extension Spot {
    /// Reads "37.33, -121.88".
    init?(typed text: String) {
        let numbers = text.split(whereSeparator: { ", ()".contains($0) }).map { Double($0) }
        guard numbers.count == 2, let latitude = numbers[0], let longitude = numbers[1],
            abs(latitude) <= 90, abs(longitude) <= 180
        else { return nil }
        self.init(latitude: latitude, longitude: longitude)
    }
}
