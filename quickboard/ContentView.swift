import SwiftUI
import Combine

struct ContentView: View {
    @EnvironmentObject var store: ClipboardStore
    @State private var query = ""
    @State private var hoveredID: UUID?
    @State private var showCopied = false
    @State private var hideTask: Task<Void, Never>?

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
            .padding(.horizontal, 13)
            .padding(.vertical, 8)
        }
        .frame(width: 640, height: 440)
        .overlay(alignment: .bottom) {
            if showCopied {
                Label("Copied", systemImage: "checkmark.circle.fill")
                    .font(.system(size: 13, weight: .medium))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(.regularMaterial, in: Capsule())
                    .shadow(radius: 4, y: 2)
                    .padding(.bottom, 56) // sits above the Clear All / Quit bar
                    .transition(.opacity.combined(with: .scale(scale: 0.9)))
                    .allowsHitTesting(false)
            }
        }
    }

    private func row(_ item: ClipItem) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text(item.text)
                .lineLimit(3)
                .font(.system(size: 12))
                .frame(maxWidth: .infinity, alignment: .leading)

            Text(item.date, format: .dateTime.month().day())
            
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
        .onTapGesture {
            store.copyBack(item)
            flashCopied()
        }
    }

    /// Shows the "Copied" toast for 0.5 seconds. Rapid taps restart the timer.
    private func flashCopied() {
        hideTask?.cancel()
        withAnimation(.easeOut(duration: 0.12)) { showCopied = true }
        hideTask = Task {
            try? await Task.sleep(nanoseconds: 500_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(.easeIn(duration: 0.12)) { showCopied = false }
        }
    }
}
