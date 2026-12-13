import SwiftUI

struct CandidateRow: View {
    let db: TreeNetDB
    let c: Candidate
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(c.id).font(.caption.monospaced()).foregroundStyle(.secondary)
                CategoryBadge(candidate: c)
                Spacer()
                Text(c.distanceText).font(.caption).foregroundStyle(.secondary)
            }
            Text(c.name).font(.subheadline.bold())
            Text(c.region).font(.caption).foregroundStyle(.secondary)
        }
    }
}

struct RankingsScreen: View {
    let db: TreeNetDB
    @State private var mode = 0

    private var ids: [String] {
        switch mode {
        case 1: return db.rankings.views
        case 2: return db.rankings.height
        default: return db.rankings.overall
        }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Picker("Ranking", selection: $mode) {
                        Text("Overall").tag(0)
                        Text("Views").tag(1)
                        Text("Height").tag(2)
                    }.pickerStyle(.segmented)
                }
                Section {
                    Text("No location inside the 30-mile radius had enough evidence to be ranked. Ranked entries are the Marin supplement. Unknown criteria are excluded, not guessed; an entry needs ≥50% evidence coverage to rank.")
                        .font(.footnote)
                }
                Section("Ranked") {
                    ForEach(Array(ids.enumerated()), id: \.element) { i, id in
                        if let c = db.candidate(id) {
                            NavigationLink { DetailView(db: db, candidate: c) } label: {
                                HStack(alignment: .top) {
                                    Text("#\(i + 1)").font(.title3.bold()).frame(width: 40)
                                    VStack(alignment: .leading) {
                                        CandidateRow(db: db, c: c)
                                        Text(subtitle(c)).font(.caption)
                                    }
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("Rankings")
        }
    }

    private func subtitle(_ c: Candidate) -> String {
        switch mode {
        case 1: return "View: \(c.viewType) · score \(c.scores?.views.map { String(format: "%.0f", $0) } ?? "?")/10"
        case 2: return "Height: \(c.heightFt.map { "\(Int($0)) ft" } ?? "unknown")"
        default:
            let w = c.score?.weighted.map { String(format: "%.2f", $0) } ?? "-"
            return "Weighted \(w) · confidence \(c.confidence)"
        }
    }
}

struct DatabaseScreen: View {
    let db: TreeNetDB
    @State private var query = ""

    private func items(_ cat: Int) -> [Candidate] {
        db.candidates.filter { $0.category == cat && (query.isEmpty || ($0.name + $0.region).localizedCaseInsensitiveContains(query)) }
    }

    var body: some View {
        NavigationStack {
            List {
                ForEach(1...4, id: \.self) { cat in
                    let list = items(cat)
                    Section("Category \(cat) · \(db.categories[String(cat)] ?? "") (\(list.count))") {
                        ForEach(list) { c in
                            NavigationLink { DetailView(db: db, candidate: c) } label: { CandidateRow(db: db, c: c) }
                        }
                    }
                }
                Section("Checked and excluded (look-alikes)") {
                    ForEach(db.excluded) { e in
                        VStack(alignment: .leading) {
                            Text(e.name).font(.subheadline)
                            Text(e.why).font(.caption).foregroundStyle(.secondary)
                            if let u = URL(string: e.url) { Link("Source", destination: u).font(.caption) }
                        }
                    }
                }
            }
            .searchable(text: $query)
            .navigationTitle("Discovery database")
        }
    }
}

struct AboutScreen: View {
    let db: TreeNetDB
    var body: some View {
        NavigationStack {
            List {
                Section("Summary") {
                    Text("No publicly accessible TreeNet with a confirmed position exists inside 30 miles of San Jose City Hall. Every net inside the radius is either private or an unpermitted net whose builders keep the spot secret.")
                    Text("Best lead inside the radius: the UCSC / Cave Gulch cluster in Santa Cruz. Legit route in: free weaving lessons from @ucsc.nets.")
                    Text("Marin supplement: Mt. Tamalpais secret nets (up to 80 ft, Golden Gate views, unpermitted) and a bookable 20-ft redwood tree-net on Hipcamp in San Geronimo.")
                }
                Section("Counts") {
                    ForEach(1...4, id: \.self) { cat in
                        HStack {
                            Text(db.categories[String(cat)] ?? "")
                            Spacer()
                            Text("\(db.candidates.filter { $0.category == cat }.count)")
                        }
                    }
                }
                Section("Method") {
                    Text("Reference point: \(db.reference.name). Straight-line distances.")
                    Text("Weights: height 20%, views 35%, view distance 20%, configuration 10%, environment 10%, access 5%.")
                    Text("All map circles are triangulated approximations with stated reasoning and radius. Private homes are not triangulated.")
                }
                Section("Limitations") {
                    Text("TikTok, Instagram, Reddit and Facebook could not be browsed directly; content was seen through Google-indexed titles and snippets only, so comments were not read in full.")
                    Text("Photos are linked to original posts rather than copied.")
                    Text("Guerrilla nets are removed often; check before going.")
                }
                Section { Text("Data generated \(db.generated)").font(.caption) }
            }
            .navigationTitle("Report")
        }
    }
}
