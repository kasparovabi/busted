import AppKit
import SwiftUI
import BustedCore

/// "Wall of Shame", read-only gallery of recent events from EvidenceStore.
final class GalleryWindow: @unchecked Sendable {
    private var window: NSWindow?
    private let store: EvidenceStore
    init(store: EvidenceStore) { self.store = store }

    func show() {
        DispatchQueue.main.async { [self] in
            if let window { window.makeKeyAndOrderFront(nil); return }
            let events = store.loadEvents(limit: 50)
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 720, height: 520),
                             styleMask: [.titled, .closable, .resizable],
                             backing: .buffered, defer: false)
            w.title = "Busted: Wall of Shame"
            w.center()
            w.contentView = NSHostingView(rootView: GalleryView(events: events))
            w.makeKeyAndOrderFront(nil)
            window = w
        }
    }
}

private struct GalleryView: View {
    let events: [IntrusionEvent]
    private let cols = [GridItem(.adaptive(minimum: 200), spacing: 12)]

    var body: some View {
        ScrollView {
            if events.isEmpty {
                Text("No captures yet. Have a good one 👋")
                    .foregroundStyle(.secondary).padding(40)
            } else {
                LazyVGrid(columns: cols, spacing: 12) {
                    ForEach(Array(events.indices), id: \.self) { i in
                        let e = events[i]
                        VStack(alignment: .leading, spacing: 6) {
                            if let p = e.imagePath,
                               let img = NSImage(contentsOf:
                                  EvidenceDirectory.url.appendingPathComponent(p)) {
                                Image(nsImage: img).resizable().scaledToFill()
                                    .frame(height: 150).clipped().cornerRadius(8)
                            } else {
                                RoundedRectangle(cornerRadius: 8).fill(.gray.opacity(0.25))
                                    .frame(height: 150)
                                    .overlay(Text("no image").foregroundStyle(.secondary))
                            }
                            Text(e.timestamp.formatted(date: .abbreviated, time: .standard))
                                .font(.caption)
                            Text("Tetik: \(e.reason.rawValue)")
                                .font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                }.padding()
            }
        }.frame(minWidth: 600, minHeight: 400)
    }
}
