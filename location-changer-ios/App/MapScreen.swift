import MapKit
import SwiftUI

struct MapScreen: View {
    @EnvironmentObject private var engine: Engine
    @EnvironmentObject private var places: Places

    @State private var camera: MapCameraPosition = .region(
        MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: 37.3382, longitude: -121.8863),
            span: MKCoordinateSpan(latitudeDelta: 0.3, longitudeDelta: 0.3)))
    @State private var chosen: Place?
    @State private var sheet: Sheet?
    @AppStorage("satellite") private var isSatellite = true

    private enum Sheet: String, Identifiable {
        case search, setup
        var id: String { rawValue }
    }

    var body: some View {
        MapReader { reader in
            Map(position: $camera) {
                if let chosen, chosen.spot != engine.target?.spot {
                    Marker(chosen.name, coordinate: chosen.spot.coordinate)
                }
                if let target = engine.target {
                    Marker("Your iPhone", systemImage: "iphone", coordinate: target.spot.coordinate)
                        .tint(engine.phase == .on ? Color.accent : .gray)
                }
            }
            .mapStyle(isSatellite ? .hybrid : .standard)
            .mapControls { MapCompass() }
            .onTapGesture { point in
                guard let place = reader.convert(point, from: .local) else { return }
                choose(Place(name: Place.unnamed, spot: Spot(latitude: place.latitude, longitude: place.longitude)))
            }
        }
        .safeAreaInset(edge: .top) { topBar }
        .safeAreaInset(edge: .bottom) { panel }
        .sheet(item: $sheet) { sheet in
            switch sheet {
            case .search: SearchScreen(near: camera.region) { go(to: $0) }
            case .setup: SetupScreen()
            }
        }
        .onAppear(perform: begin)
        .onChange(of: engine.target) { _, target in
            if let target { go(to: target) }  // also for moves from Siri or the app's icon
        }
    }

    private var topBar: some View {
        HStack(spacing: 10) {
            Button { sheet = .search } label: {
                Label("Search for a place", systemImage: "magnifyingglass")
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 14)
                    .frame(height: 46)
            }
            .background(.regularMaterial, in: .rect(cornerRadius: 12))
            Button { isSatellite.toggle() } label: {
                Image(systemName: isSatellite ? "map" : "globe.americas.fill").frame(width: 46, height: 46)
            }
            .background(.regularMaterial, in: .rect(cornerRadius: 12))
            .accessibilityLabel(isSatellite ? "Show the plain map" : "Show satellite view")
            Button { sheet = .setup } label: {
                Image(systemName: "gearshape").frame(width: 46, height: 46)
            }
            .background(.regularMaterial, in: .rect(cornerRadius: 12))
            .accessibilityLabel("Setup")
        }
        .foregroundStyle(.primary)
        .padding(.horizontal)
        .padding(.top, 6)
    }

    private var panel: some View {
        VStack(alignment: .leading, spacing: 14) {
            status
            if engine.phase == .off, !engine.isReady {
                Checks { sheet = .setup }
            }
            if !places.all.isEmpty { favorites }
            if let chosen, chosen.spot != engine.target?.spot {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(chosen.name).font(.headline).lineLimit(1)
                            Text(chosen.spot.text).font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
                        }
                        Spacer()
                        if !places.all.contains(where: { $0.spot == chosen.spot }) { SaveButton(place: chosen) }
                    }
                    Button { engine.move(to: chosen) } label: {
                        Text("Move my iPhone here")
                            .fontWeight(.semibold)
                            .foregroundStyle(Color(uiColor: .systemBackground))
                            .frame(maxWidth: .infinity, minHeight: 34)
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
            if engine.target != nil {
                Button { engine.restore() } label: {
                    Text("Go back to my real location").frame(maxWidth: .infinity, minHeight: 34)
                }
                .buttonStyle(.bordered)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.regularMaterial, in: .rect(topLeadingRadius: 20, topTrailingRadius: 20))
        .background(alignment: .bottom) { Color.clear.background(.regularMaterial).ignoresSafeArea().frame(height: 1) }
    }

    /// Saved places. One tap moves the phone.
    private var favorites: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(places.all) { place in
                    let isHere = engine.phase == .on && place.spot == engine.target?.spot
                    Button { engine.move(to: place) } label: {
                        Label(place.name, systemImage: isHere ? "checkmark" : "mappin")
                            .lineLimit(1)
                            .padding(.horizontal, 14)
                            .frame(height: 40)
                            .foregroundStyle(isHere ? Color(uiColor: .systemBackground) : .primary)
                            .background(isHere ? Color.accent : Color(uiColor: .tertiarySystemFill), in: .capsule)
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Moves your iPhone there")
                    .contextMenu {
                        Button("Show on the map", systemImage: "map") { go(to: place) }
                        Button("Remove", systemImage: "trash", role: .destructive) { places.remove(place) }
                    }
                }
            }
        }
        .scrollIndicators(.hidden)
        .scrollClipDisabled()
    }

    @ViewBuilder private var status: some View {
        switch engine.phase {
        case .off:
            line("Real location showing", "location.fill", engine.isReady ? "Ready. Tap a place to move your iPhone." : nil)
        case .working(let what):
            HStack(spacing: 10) {
                ProgressView()
                Text(what).font(.title3.bold())
            }
        case .on:
            line(
                "Fake location on: \(engine.target?.name ?? "")", "checkmark.circle.fill",
                "Keep this app in the background. Swiping it away brings your real location back.", Color.accent)
        case .failed(let problem):
            line(problem.title, "exclamationmark.triangle.fill", problem.detail)
            Button(problem.fix.label) { fix(problem) }.buttonStyle(.bordered)
        }
    }

    private func line(_ title: String, _ icon: String, _ detail: String?, _ color: Color = .primary) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(title, systemImage: icon).font(.title3.bold()).foregroundStyle(color).lineLimit(2)
            if let detail { Text(detail).font(.subheadline).foregroundStyle(.secondary) }
        }
        .accessibilityElement(children: .combine)
    }

    private func fix(_ problem: Problem) {
        switch problem.fix {
        case .setup: sheet = .setup
        case .clashMi: ClashMi.turnOn()
        case .retry: engine.tryNow()
        }
    }

    private func choose(_ place: Place) {
        chosen = place
        guard place.name == Place.unnamed else { return }
        Task {
            guard let name = await Place.lookUpName(of: place.spot), chosen?.id == place.id else { return }
            chosen?.name = name
        }
    }

    private func go(to place: Place) {
        choose(place)
        show(place.spot)
    }

    private func show(_ spot: Spot) {
        camera = .region(
            MKCoordinateRegion(center: spot.coordinate, latitudinalMeters: 1500, longitudinalMeters: 1500))
    }

    private func begin() {
        #if DEBUG
        if let demo = Demo.current {
            engine.show(demo)
            if demo == .setup { sheet = .setup } else { go(to: Demo.place) }
            return
        }
        #endif
        if let last = engine.target ?? LastPlace.value { go(to: last) }
        if !engine.isPaired { sheet = .setup }
    }
}

private struct SaveButton: View {
    @EnvironmentObject private var places: Places
    let place: Place
    @State private var isNaming = false
    @State private var name = ""

    var body: some View {
        Button("Save") {
            name = place.name == Place.unnamed ? "" : place.name
            isNaming = true
        }
        .buttonStyle(.bordered)
        .alert("Save this place", isPresented: $isNaming) {
            TextField("Name", text: $name)
            Button("Save") { places.add(name.isEmpty ? place.spot.text : name, place.spot) }
            Button("Cancel", role: .cancel) {}
        }
    }
}

extension Spot {
    var coordinate: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: latitude, longitude: longitude) }
    var text: String { String(format: "%.5f, %.5f", latitude, longitude) }
}
