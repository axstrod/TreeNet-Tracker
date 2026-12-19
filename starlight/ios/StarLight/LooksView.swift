import SwiftUI

/// Saved looks (presets). Tap to apply. These are the names Siri recognizes.
struct LooksView: View {
    @EnvironmentObject var store: LightStore
    @State private var status: String?
    @State private var renaming: Look?
    @State private var newName = ""

    private let columns = [GridItem(.adaptive(minimum: 150), spacing: 12)]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    ConnectionBadge()
                    LazyVGrid(columns: columns, spacing: 12) {
                        ForEach(store.looks) { look in
                            LookTile(look: look,
                                     effectName: store.effectNames[look.effect] ?? "Effect \(look.effect)",
                                     active: look.id == store.lastLookID)
                                .onTapGesture { apply(look) }
                                .contextMenu {
                                    Button { apply(look) } label: { Label("Apply", systemImage: "play.fill") }
                                    Button {
                                        var updated = store.current
                                        updated.id = look.id
                                        updated.name = look.name
                                        store.updateLook(updated)
                                    } label: { Label("Replace with current settings", systemImage: "arrow.triangle.2.circlepath") }
                                    Button {
                                        newName = look.name
                                        renaming = look
                                    } label: { Label("Rename", systemImage: "pencil") }
                                    Button(role: .destructive) {
                                        store.looks.removeAll { $0.id == look.id }
                                    } label: { Label("Delete", systemImage: "trash") }
                                }
                        }
                    }
                    if let status {
                        Text(status).font(.footnote).foregroundStyle(.secondary)
                    }
                    Text("Tip: press and hold a look to rename, update or delete it. Make new looks on the Lights tab.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .padding()
            }
            .navigationTitle("Looks")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button { store.restoreDefaultLooks() } label: { Label("Add starter looks", systemImage: "sparkles") }
                    } label: { Image(systemName: "ellipsis.circle") }
                }
            }
            .alert("Rename look", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
                TextField("Name", text: $newName)
                Button("Save") {
                    if var look = renaming, !newName.trimmingCharacters(in: .whitespaces).isEmpty {
                        look.name = newName.trimmingCharacters(in: .whitespaces)
                        store.updateLook(look)
                    }
                    renaming = nil
                }
                Button("Cancel", role: .cancel) { renaming = nil }
            }
        }
    }

    private func apply(_ look: Look) {
        Task {
            do {
                try await store.apply(look)
                status = "\(look.name) is on."
            } catch {
                status = error.localizedDescription
            }
        }
    }
}

struct LookTile: View {
    let look: Look
    let effectName: String
    let active: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 4) {
                ForEach(Array(look.colors.prefix(3).enumerated()), id: \.offset) { _, c in
                    Circle().fill(c.color).frame(width: 14, height: 14)
                        .overlay(Circle().stroke(.white.opacity(0.2), lineWidth: 1))
                }
                Spacer()
                if active { Image(systemName: "checkmark.circle.fill").foregroundStyle(.green) }
            }
            Text(look.name).font(.headline).lineLimit(1)
            Text(effectName).font(.caption).foregroundStyle(.secondary).lineLimit(1)
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(LinearGradient(colors: [look.colors.first?.color.opacity(0.35) ?? .clear, Color(white: 0.1)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(active ? Color.purple : Color.white.opacity(0.1), lineWidth: active ? 2 : 1)
        )
    }
}
