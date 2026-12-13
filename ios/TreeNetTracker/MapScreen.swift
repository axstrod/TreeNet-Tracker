import SwiftUI
import MapKit

struct MapScreen: View {
    let db: TreeNetDB

    @State private var showVerified = true
    @State private var showStrong = true
    @State private var showUnconfirmed = true
    @State private var showOutside = true
    @State private var rankedOnly = false
    @State private var selected: Candidate?
    @State private var showFilters = false
    @State private var position: MapCameraPosition = .region(
        MKCoordinateRegion(center: CLLocationCoordinate2D(latitude: 37.25, longitude: -122.05),
                           span: MKCoordinateSpan(latitudeDelta: 1.6, longitudeDelta: 1.6)))

    private var mapped: [Candidate] {
        db.candidates.filter { c in
            guard c.location.coordinate != nil else { return false }
            switch c.category {
            case 1: if !showVerified { return false }
            case 2: if !showStrong { return false }
            case 3: if !showUnconfirmed { return false }
            default: return false
            }
            if !showOutside && c.inRadius != true { return false }
            if rankedOnly && db.overallRank(of: c.id) == nil { return false }
            return true
        }
    }

    var body: some View {
        NavigationStack {
            Map(position: $position) {
                Annotation("San Jose City Hall", coordinate: db.reference.coordinate) {
                    Image(systemName: "star.circle.fill")
                        .font(.title2)
                        .foregroundStyle(.blue, .white)
                }
                MapCircle(center: db.reference.coordinate, radius: db.radiusMi * 1609.344)
                    .foregroundStyle(.blue.opacity(0.04))
                    .stroke(.blue, style: StrokeStyle(lineWidth: 2, dash: [8, 6]))

                ForEach(mapped) { c in
                    MapCircle(center: center(c), radius: (c.location.radiusKm ?? 1) * 1000)
                        .foregroundStyle(Palette.color(for: c.category).opacity(0.18))
                        .stroke(Palette.color(for: c.category),
                                style: StrokeStyle(lineWidth: 2, dash: c.category == 1 ? [] : [5, 4]))
                }
                ForEach(mapped) { c in
                    Annotation(c.id, coordinate: center(c)) {
                        Button { selected = c } label: {
                            VStack(spacing: 0) {
                                Image(systemName: "circle.dashed.inset.filled")
                                    .font(.title3)
                                    .foregroundStyle(Palette.color(for: c.category))
                                    .background(Circle().fill(.white))
                                Text("~approx")
                                    .font(.system(size: 8))
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            .mapStyle(.hybrid(elevation: .realistic))
            .mapControls {
                MapCompass()
                MapScaleView()
                MapUserLocationButton()
            }
            .safeAreaInset(edge: .bottom) {
                Text("Every circle is an APPROXIMATE triangulated search area. No exact net coordinates are known. Tap a centre marker for details.")
                    .font(.caption2)
                    .padding(8)
                    .frame(maxWidth: .infinity)
                    .background(.ultraThinMaterial)
            }
            .navigationTitle("TreeNets near San Jose")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Menu("Region") {
                        Button("South Bay + Santa Cruz") { zoom(37.15, -121.95, 1.2) }
                        Button("Santa Cruz / UCSC") { zoom(37.0, -122.07, 0.2) }
                        Button("Peninsula") { zoom(37.45, -122.25, 0.5) }
                        Button("Marin (supplement)") { zoom(37.95, -122.62, 0.4) }
                        Button("Whole Bay Area") { zoom(37.55, -122.2, 2.0) }
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showFilters = true } label: { Image(systemName: "line.3.horizontal.decrease.circle") }
                }
            }
            .sheet(item: $selected) { c in
                NavigationStack { DetailView(db: db, candidate: c) }
            }
            .sheet(isPresented: $showFilters) {
                NavigationStack {
                    Form {
                        Section("Verification") {
                            Toggle("Verified", isOn: $showVerified)
                            Toggle("Strong evidence", isOn: $showStrong)
                            Toggle("Unconfirmed", isOn: $showUnconfirmed)
                        }
                        Section("Layers") {
                            Toggle("Outside 30 mi / Marin layer", isOn: $showOutside)
                            Toggle("Ranked locations only", isOn: $rankedOnly)
                        }
                        Section {
                            Text("Private and unlocated candidates are never mapped. See the Database tab.")
                                .font(.footnote)
                        }
                    }
                    .navigationTitle("Filters")
                    .toolbar { Button("Done") { showFilters = false } }
                }
                .presentationDetents([.medium])
            }
        }
    }

    private func center(_ c: Candidate) -> CLLocationCoordinate2D {
        c.location.coordinate ?? db.reference.coordinate
    }

    private func zoom(_ lat: Double, _ lon: Double, _ span: Double) {
        withAnimation {
            position = .region(MKCoordinateRegion(
                center: CLLocationCoordinate2D(latitude: lat, longitude: lon),
                span: MKCoordinateSpan(latitudeDelta: span, longitudeDelta: span)))
        }
    }
}
