import SwiftUI

@main
struct TreeNetTrackerApp: App {
    private let db = TreeNetDB.load()

    var body: some Scene {
        WindowGroup {
            TabView {
                MapScreen(db: db)
                    .tabItem { Label("Map", systemImage: "map") }
                RankingsScreen(db: db)
                    .tabItem { Label("Rankings", systemImage: "list.number") }
                DatabaseScreen(db: db)
                    .tabItem { Label("Database", systemImage: "tray.full") }
                AboutScreen(db: db)
                    .tabItem { Label("Report", systemImage: "doc.text") }
            }
        }
    }
}

enum Palette {
    static func color(for category: Int) -> Color {
        switch category {
        case 1: return .green
        case 2: return .orange
        case 3: return .red
        default: return .gray
        }
    }
}

struct CategoryBadge: View {
    let candidate: Candidate
    var body: some View {
        Text(candidate.categoryName)
            .font(.caption2.bold())
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Palette.color(for: candidate.category).opacity(0.2))
            .foregroundStyle(Palette.color(for: candidate.category))
            .clipShape(Capsule())
    }
}
