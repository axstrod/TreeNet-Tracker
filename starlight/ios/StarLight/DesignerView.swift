import SwiftUI

/// Lay out the stars on the headliner, color them, preview twinkling, and send the design to the car.
/// The order stars are placed in is their LED number along the wiring chain.
struct DesignerView: View {
    @EnvironmentObject var store: LightStore

    enum Tool: String, CaseIterable, Identifiable {
        case add = "Add", paint = "Paint", move = "Move", erase = "Erase"
        var id: String { rawValue }
        var icon: String {
            switch self {
            case .add: return "plus"
            case .paint: return "paintbrush.pointed.fill"
            case .move: return "hand.draw"
            case .erase: return "eraser"
            }
        }
    }

    @State private var tool: Tool = .add
    @State private var brush: Color = .white
    @State private var preview = true
    @State private var showNumbers = false
    @State private var scatterCount = 100
    @State private var showScatter = false
    @State private var sending = false
    @State private var message: String?

    /// Roof seen from above, windshield at the top.
    private let roofAspect: CGFloat = 0.72

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                Picker("Tool", selection: $tool) {
                    ForEach(Tool.allCases) { t in Label(t.rawValue, systemImage: t.icon).tag(t) }
                }
                .pickerStyle(.segmented)

                roof
                    .aspectRatio(roofAspect, contentMode: .fit)
                    .frame(maxWidth: .infinity)

                HStack {
                    ColorPicker("Brush", selection: $brush, supportsOpacity: false)
                        .fixedSize()
                    Spacer()
                    Text("\(store.stars.count) stars")
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                    if let leds = store.ledCount {
                        Text("/ \(leds) LEDs").monospacedDigit().foregroundStyle(store.stars.count > leds ? .orange : .secondary)
                    }
                }

                Button {
                    Task { await send() }
                } label: {
                    Label(sending ? "Sending…" : "Send design to car", systemImage: "paperplane.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .disabled(sending || store.stars.isEmpty)

                if let message {
                    Text(message).font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                }
            }
            .padding()
            .navigationTitle("Design")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(preview ? "Stop preview" : "Preview") { preview.toggle() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button { showScatter = true } label: { Label("Scatter stars…", systemImage: "sparkles") }
                        Button { paintAll() } label: { Label("Paint all with brush", systemImage: "paintbrush") }
                        Button { randomColors() } label: { Label("Random star colors", systemImage: "dice") }
                        Toggle(isOn: $showNumbers) { Label("Show LED numbers", systemImage: "number") }
                        Button(role: .destructive) { store.stars.removeAll() } label: { Label("Clear all", systemImage: "trash") }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                }
            }
            .sheet(isPresented: $showScatter) { scatterSheet }
        }
    }

    // MARK: Roof canvas

    private var roof: some View {
        GeometryReader { geo in
            let size = geo.size
            ZStack {
                RoundedRectangle(cornerRadius: 36, style: .continuous)
                    .fill(LinearGradient(colors: [Color(red: 0.04, green: 0.04, blue: 0.10), Color(red: 0.08, green: 0.06, blue: 0.16)],
                                         startPoint: .top, endPoint: .bottom))
                    .overlay(
                        RoundedRectangle(cornerRadius: 36, style: .continuous)
                            .stroke(Color.white.opacity(0.15), lineWidth: 1)
                    )
                    .contentShape(Rectangle())
                    .onTapGesture { location in
                        guard tool == .add else { return }
                        let star = Star(x: Double(location.x / size.width), y: Double(location.y / size.height), color: RGB(brush))
                        store.stars.append(star)
                    }

                Text("WINDSHIELD")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.25))
                    .position(x: size.width / 2, y: 14)
                    .allowsHitTesting(false)

                TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !preview)) { timeline in
                    let t = timeline.date.timeIntervalSinceReferenceDate
                    let rate = 0.6 + Double(store.current.speed) / 255 * 4
                    ZStack {
                        ForEach(Array(store.stars.enumerated()), id: \.element.id) { index, star in
                            let glow = preview ? 0.3 + 0.7 * (0.5 + 0.5 * sin(t * rate + star.phase)) : 1
                            starDot(star, index: index, glow: glow)
                                .position(x: star.x * size.width, y: star.y * size.height)
                                .gesture(starGesture(index: index, size: size))
                        }
                    }
                }
            }
        }
    }

    private func starDot(_ star: Star, index: Int, glow: Double) -> some View {
        ZStack {
            Circle()
                .fill(star.color.color.opacity(0.35 * glow))
                .frame(width: 18, height: 18)
                .blur(radius: 4)
            Circle()
                .fill(star.color.color.opacity(glow))
                .frame(width: 6, height: 6)
            if showNumbers {
                Text("\(index)")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(.white.opacity(0.8))
                    .offset(y: -11)
            }
        }
        .frame(width: 28, height: 28)
        .contentShape(Circle())
    }

    private func starGesture(index: Int, size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                guard index < store.stars.count else { return }
                switch tool {
                case .move:
                    store.stars[index].x = Double(min(max(value.location.x / size.width, 0.02), 0.98))
                    store.stars[index].y = Double(min(max(value.location.y / size.height, 0.02), 0.98))
                case .paint:
                    store.stars[index].color = RGB(brush)
                default:
                    break
                }
            }
            .onEnded { _ in
                guard index < store.stars.count else { return }
                if tool == .erase { store.stars.remove(at: index) }
            }
    }

    // MARK: Actions

    private var scatterSheet: some View {
        NavigationStack {
            Form {
                Section {
                    Stepper("\(scatterCount) stars", value: $scatterCount, in: 10...600, step: 10)
                } footer: {
                    Text("Replaces the current layout with evenly spread stars, numbered in a snake pattern front to back so the wiring chain stays short.")
                }
                Button("Scatter") {
                    scatter(scatterCount)
                    showScatter = false
                }
            }
            .navigationTitle("Scatter stars")
            .navigationBarTitleDisplayMode(.inline)
        }
        .presentationDetents([.medium])
    }

    /// Jittered grid, ordered in rows that alternate direction (a "snake"), like a real LED run.
    private func scatter(_ count: Int) {
        let cols = max(1, Int((Double(count) * Double(roofAspect)).squareRoot().rounded()))
        let rows = max(1, Int(ceil(Double(count) / Double(cols))))
        var result: [Star] = []
        let color = RGB(brush)
        for r in 0..<rows {
            var row: [Star] = []
            for c in 0..<cols where result.count + row.count < count {
                let x = (Double(c) + Double.random(in: 0.15...0.85)) / Double(cols)
                let y = (Double(r) + Double.random(in: 0.15...0.85)) / Double(rows)
                row.append(Star(x: 0.04 + x * 0.92, y: 0.06 + y * 0.9, color: color))
            }
            if r % 2 == 1 { row.reverse() }
            result.append(contentsOf: row)
        }
        store.stars = result
    }

    private func paintAll() {
        let c = RGB(brush)
        for i in store.stars.indices { store.stars[i].color = c }
    }

    private func randomColors() {
        for i in store.stars.indices {
            store.stars[i].color = RGB(Color(hue: Double.random(in: 0...1), saturation: Double.random(in: 0.3...1), brightness: 1))
        }
    }

    private func send() async {
        sending = true
        defer { sending = false }
        do {
            try await store.sendDesign()
            message = "Sent \(store.stars.count) star colors. Pick any Look to go back to effects."
        } catch {
            message = error.localizedDescription
        }
    }
}
