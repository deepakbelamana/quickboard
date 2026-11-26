import SwiftUI
import Combine
struct ContentView: View {
    @EnvironmentObject var store: ClipboardStore
    @State private var query = ""
    @State private var hoveredID: UUID?

    private var filtered: [ClipItem] {
        query.isEmpty ? store.items
                      : store.items.filter { $0.text.localizedCaseInsensitiveContains(query) }
    }

    var body: some View {
        VStack(spacing: 0) {
            TextField("Search clipboard", text: $query)
                .textFieldStyle(.roundedBorder)
                .padding(10)

            Divider()

            if filtered.isEmpty {
                Text(store.items.isEmpty ? "Copy something to get started" : "No matches")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(filtered) { item in
                            row(item)
                        }
                    }
                    .padding(6)
                }
            }

            Divider()

            HStack {
                Button("Clear All") { store.clearAll() }
                    .disabled(store.items.isEmpty)
                Spacer()
                Button("Quit") { NSApplication.shared.terminate(nil) }
                    .keyboardShortcut("q")
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
        .frame(width: 340, height: 440)
    }

    private func row(_ item: ClipItem) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text(item.text)
                .lineLimit(3)
                .font(.system(size: 12))
                .frame(maxWidth: .infinity, alignment: .leading)

            if hoveredID == item.id {
                Button { store.delete(item) } label: {
                    Image(systemName: "xmark.circle.fill")
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
            }
        }
        .padding(8)
        .background(
            RoundedRectangle(cornerRadius: 6)
                .fill(hoveredID == item.id ? Color.primary.opacity(0.1) : .clear)
        )
        .contentShape(Rectangle())
        .onHover { hoveredID = $0 ? item.id : nil }
        .onTapGesture { store.copyBack(item) }
    }
}
