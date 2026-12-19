import SwiftUI

/// Live controls: power, brightness, colors, effect, speed, density and how many stars are lit.
struct ControlView: View {
    @EnvironmentObject var store: LightStore
    @State private var naming = false
    @State private var newName = ""

    private func binding(_ keyPath: WritableKeyPath<Look, Int>) -> Binding<Double> {
        Binding(
            get: { Double(store.current[keyPath: keyPath]) },
            set: { store.current[keyPath: keyPath] = Int($0); store.sendCurrentSoon() }
        )
    }

    private func colorBinding(_ index: Int) -> Binding<Color> {
        Binding(
            get: { index < store.current.colors.count ? store.current.colors[index].color : .black },
            set: { newValue in
                while store.current.colors.count <= index { store.current.colors.append(.black) }
                store.current.colors[index] = RGB(newValue)
                store.sendCurrentSoon()
            }
        )
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle(isOn: Binding(
                        get: { store.current.on },
                        set: { store.current.on = $0; store.sendCurrentSoon() }
                    )) {
                        Label("Starlights", systemImage: store.current.on ? "lightbulb.fill" : "lightbulb")
                    }
                    SliderRow(title: "Brightness", icon: "sun.max", value: binding(\.brightness))
                } header: {
                    ConnectionBadge()
                }

                Section("Colors") {
                    ColorPicker("Main color", selection: colorBinding(0), supportsOpacity: false)
                    ColorPicker("Second color", selection: colorBinding(1), supportsOpacity: false)
                    ColorPicker("Third color", selection: colorBinding(2), supportsOpacity: false)
                    Picker("Palette", selection: Binding(
                        get: { store.current.palette },
                        set: { store.current.palette = $0; store.sendCurrentSoon() }
                    )) {
                        ForEach(store.sortedPalettes, id: \.id) { p in Text(p.name).tag(p.id) }
                    }
                }

                Section {
                    Picker("Effect", selection: Binding(
                        get: { store.current.effect },
                        set: { store.current.effect = $0; store.sendCurrentSoon() }
                    )) {
                        ForEach(store.sortedEffects, id: \.id) { fx in Text(fx.name).tag(fx.id) }
                    }
                    SliderRow(title: "Speed", icon: "hare", value: binding(\.speed))
                    SliderRow(title: "Density / amount", icon: "sparkle", value: binding(\.intensity))
                } header: {
                    Text("Motion")
                } footer: {
                    Text("For twinkle effects, Density sets how many stars sparkle at once.")
                }

                Section {
                    Picker("Stars lit", selection: Binding(
                        get: { store.current.starsLit },
                        set: { store.current.starsLit = $0; store.sendCurrentSoon() }
                    )) {
                        ForEach(StarsLit.allCases) { s in Text(s.label).tag(s) }
                    }
                    .pickerStyle(.segmented)
                } header: {
                    Text("How many turn on")
                } footer: {
                    Text("Skips LEDs along the chain. Needs addressable LEDs (see the parts list).")
                }

                Section {
                    Button {
                        newName = ""
                        naming = true
                    } label: {
                        Label("Save as a Look", systemImage: "plus.circle.fill")
                    }
                } footer: {
                    if let err = store.lastError { Text(err).foregroundStyle(.orange) }
                }
            }
            .navigationTitle("StarLight")
            .alert("Name this look", isPresented: $naming) {
                TextField("e.g. Date Night", text: $newName)
                Button("Save") {
                    let name = newName.trimmingCharacters(in: .whitespaces)
                    if !name.isEmpty { store.saveCurrent(as: name) }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Siri can switch to it by name: \"StarLight \(newName.isEmpty ? "Date Night" : newName)\".")
            }
            .refreshable { await store.connect() }
        }
    }
}

struct SliderRow: View {
    let title: String
    let icon: String
    @Binding var value: Double

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Label(title, systemImage: icon)
                Spacer()
                Text("\(Int(value * 100 / 255))%").monospacedDigit().foregroundStyle(.secondary)
            }
            Slider(value: $value, in: 0...255, step: 1)
        }
    }
}
