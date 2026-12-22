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
                if let chosen, chosen.spot != engine.target {
                    Marker(chosen.name, coordinate: chosen.spot.coordinate)
                }
                if let target = engine.target {
                    Marker("Your iPhone", systemImage: "iphone", coordinate: target.coordinate)
                        .tint(engine.phase == .on ? Color.accent : .gray)
                }
            }
            .mapStyle(isSatellite ? .hybrid : .standard)
            .mapControls { MapCompass() }
            .onTapGesture { point in
                guard let place = reader.convert(point, from: .local) else { return }
                chosen = Place(name: "Dropped pin", spot: Spot(latitude: place.latitude, longitude: place.longitude))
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
    }

    private var topBar: some View {
        HStack(spacing: 10) {
            Button { sheet = .search } label: {
                Label("Search or saved places", systemImage: "magnifyingglass")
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
            if let chosen, chosen.spot != engine.target || !isBusyOrOn {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(chosen.name).font(.headline).lineLimit(1)
                            Text(chosen.spot.text).font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
                        }
                        Spacer()
                        SaveButton(place: chosen)
                    }
                    Button { engine.move(to: chosen.spot) } label: {
                        Text("Move my iPhone here").fontWeight(.semibold).foregroundStyle(Color(uiColor: .systemBackground)).frame(maxWidth: .infinity, minHeight: 34)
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

    @ViewBuilder private var status: some View {
        switch engine.phase {
        case .off:
            if !engine.isPaired {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Finish setup first").font(.headline)
                    Text("It takes your PC once. After that you don't need it.").foregroundStyle(.secondary)
                    Button("See the steps") { sheet = .setup }.buttonStyle(.bordered)
                }
            } else if chosen == nil {
                Text("Tap the map to choose a spot").font(.headline)
            }
        case .working(let what):
            HStack(spacing: 10) {
                ProgressView()
                Text(what).font(.headline)
            }
        case .on:
            VStack(alignment: .leading, spacing: 2) {
                Label("Fake location is on", systemImage: "checkmark.circle.fill")
                    .font(.headline)
                    .foregroundStyle(Color.accent)
                Text("Leave this app open in the background. Closing it brings your real location back.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        case .failed(let problem):
            VStack(alignment: .leading, spacing: 6) {
                Label(problem.title, systemImage: "exclamationmark.triangle.fill").font(.headline)
                Text(problem.steps).font(.subheadline).foregroundStyle(.secondary)
                HStack {
                    if problem == .vpn {
                        Link("Open Clash Mi", destination: ClashMi.open)
                    }
                    if let target = engine.target {
                        Button("Try again") { engine.move(to: target) }
                    }
                }
                .buttonStyle(.bordered)
                .padding(.top, 4)
            }
        }
    }

    private var isBusyOrOn: Bool {
        switch engine.phase {
        case .on, .working: true
        case .off, .failed: false
        }
    }

    private func go(to place: Place) {
        chosen = place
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
            if demo == .setup { sheet = .setup } else { show(Demo.spot) }
            return
        }
        #endif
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
            name = place.name == "Dropped pin" ? "" : place.name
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
