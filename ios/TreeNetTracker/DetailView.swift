import SwiftUI

struct DetailView: View {
    let db: TreeNetDB
    let candidate: Candidate

    var body: some View {
        let c = candidate
        List {
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    Text(c.name).font(.headline)
                    Text(c.region).font(.subheadline).foregroundStyle(.secondary)
                    HStack {
                        CategoryBadge(candidate: c)
                        Text(c.radiusText).font(.caption)
                        Text("· \(c.distanceText)").font(.caption)
                    }
                    if let r = db.overallRank(of: c.id) {
                        Text("Overall rank #\(r)").font(.caption.bold())
                    } else {
                        Text("Not ranked").font(.caption).foregroundStyle(.secondary)
                    }
                }
            }

            Section("Location") {
                if let coord = c.location.coordinate {
                    Text("APPROXIMATE area centre \(String(format: "%.4f, %.4f", coord.latitude, coord.longitude)) ± \(String(format: "%.1f", c.location.radiusKm ?? 0)) km")
                        .font(.callout)
                    Text("Location confidence: \(c.location.confidence)").font(.caption)
                    Text(c.location.reasoning).font(.footnote)
                    if let apple = URL(string: "https://maps.apple.com/?daddr=\(coord.latitude),\(coord.longitude)") {
                        Link(destination: apple) { Label("Directions to area centre (Apple Maps)", systemImage: "car") }
                    }
                    if let g = URL(string: "https://www.google.com/maps/dir/?api=1&destination=\(coord.latitude),\(coord.longitude)") {
                        Link(destination: g) { Label("Directions (Google Maps)", systemImage: "arrow.triangle.turn.up.right.diamond") }
                    }
                } else {
                    Text(c.location.reasoning).font(.footnote)
                    Text("Not mapped").font(.caption).foregroundStyle(.secondary)
                }
            }

            Section("The net") {
                row("Height", c.heightFt.map { "\(Int($0)) ft" } ?? "Unknown")
                Text(c.heightNote).font(.footnote).foregroundStyle(.secondary)
                row("View type", c.viewType)
                Text(c.viewDescription).font(.footnote)
                row("Configuration", c.configuration)
                row("Environment", c.environment)
            }

            Section("Access") {
                row("Type", c.accessType)
                Text(c.access).font(.footnote)
            }

            if let s = c.scores {
                Section("Scores (0-10, confidence: \(c.confidence))") {
                    scoreRow("Height (20%)", s.height)
                    scoreRow("Views (35%)", s.views)
                    scoreRow("View distance (20%)", s.viewDistance)
                    scoreRow("Configuration (10%)", s.configuration)
                    scoreRow("Environment (10%)", s.environment)
                    scoreRow("Access (5%)", s.access)
                    if let r = c.score {
                        row("Weighted", r.weighted.map { String(format: "%.2f", $0) } ?? "Not ranked")
                        row("Evidence coverage", "\(Int(r.coverage * 100))%")
                        Text(r.note).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }

            Section("Confirmed") { bullets(c.confirmed, empty: "Nothing confirmed yet") }
            Section("Unknown") { bullets(c.unknowns, empty: "-") }
            Section("Next steps") { bullets(c.nextSteps, empty: "-") }
            if !c.possibleOverlap.isEmpty {
                Section("Possible duplicate of") { Text(c.possibleOverlap.joined(separator: ", ")) }
            }

            Section("Sources & photos (open original)") {
                ForEach(c.sources) { s in
                    if let url = URL(string: s.url) {
                        Link(destination: url) {
                            VStack(alignment: .leading) {
                                Text(s.title).font(.callout)
                                Text("\(s.platform) · \(s.date)").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle(c.id)
        .navigationBarTitleDisplayMode(.inline)
    }

    private func row(_ k: String, _ v: String) -> some View {
        HStack(alignment: .top) {
            Text(k).foregroundStyle(.secondary)
            Spacer()
            Text(v).multilineTextAlignment(.trailing)
        }.font(.callout)
    }

    private func scoreRow(_ k: String, _ v: Double?) -> some View {
        row(k, v.map { String(format: "%.0f", $0) } ?? "unknown (excluded)")
    }

    @ViewBuilder private func bullets(_ items: [String], empty: String) -> some View {
        if items.isEmpty {
            Text(empty).foregroundStyle(.secondary)
        } else {
            ForEach(items, id: \.self) { Text("• " + $0).font(.footnote) }
        }
    }
}
