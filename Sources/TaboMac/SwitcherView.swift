import SwiftUI
import TaboCore

@MainActor
final class SwitcherModel: ObservableObject {
    @Published var items: [WindowItem] = [] {
        didSet { positions = CardLabels.positions(items.compactMap { item in item.window.map { (id: $0, pid: item.pid) } }) }
    }
    /// Which window of how many, for apps with several.
    private(set) var positions: [CGWindowID: CardLabels.Position] = [:]
    @Published var selected = 0
    @Published var images: [WindowItem.ID: CGImage] = [:]
    @Published var layout = CardLayout()
    @Published var scroll: CGFloat = 0
    var showsHints = true
    let pointer = CardPointer()
    var icons: [pid_t: NSImage] = [:]

    var selectedItem: WindowItem? { items.indices.contains(selected) ? items[selected] : nil }
}

struct SwitcherView: View {
    @ObservedObject var model: SwitcherModel

    var body: some View {
        VStack(spacing: 0) {
            cardArea
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .clipped()
            if model.layout.footer > 0, !model.items.isEmpty {
                KeyHints()
                    .frame(maxWidth: .infinity)
                    .frame(height: model.layout.footer)
            }
        }
    }

    private var cardArea: some View {
        ZStack(alignment: .topLeading) {
            if model.items.isEmpty {
                Text("No open windows")
                    .font(.title3)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                // A quiet tint behind the windows of one app.
                ForEach(Array(model.layout.trays.enumerated()), id: \.offset) { _, tray in
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(Color.primary.opacity(0.07))
                        .frame(width: tray.width, height: tray.height)
                        .offset(x: tray.minX, y: tray.minY - model.scroll)
                }
                ForEach(cards) { card in
                    WindowCard(model: model, pointer: model.pointer, index: card.index)
                        .frame(width: card.frame.width, height: card.frame.height)
                        .offset(x: card.frame.minX, y: card.frame.minY - model.scroll)
                }
            }
        }
    }

    private struct Entry: Identifiable {
        let id: WindowItem.ID
        let index: Int
        let frame: CGRect
    }

    /// Skips cards for which the list and the layout don't match yet.
    private var cards: [Entry] {
        zip(model.items, model.layout.cards).enumerated().map { Entry(id: $1.0.id, index: $0, frame: $1.1) }
    }
}

/// One line at the bottom that says what the keys do.
struct KeyHints: View {
    static let height: CGFloat = 28

    private static let next = ("Tab", "next"), move = ("← ↑ ↓ →", "move"), close = ("W", "close"),
                       minimize = ("M", "minimize"), resize = ("F", "fill"), cancel = ("Esc", "cancel")

    var body: some View {
        // The longest version that fits on the panel.
        ViewThatFits(in: .horizontal) {
            line([Self.next, Self.move, Self.close, Self.minimize, Self.resize, Self.cancel])
            line([Self.next, Self.close, Self.cancel])
            line([Self.next, Self.cancel])
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 10)
        .accessibilityHidden(true)
    }

    private func line(_ hints: [(key: String, text: String)]) -> some View {
        HStack(spacing: 16) {
            ForEach(hints, id: \.key) { hint in
                HStack(spacing: 5) {
                    Text(hint.key).fontWeight(.semibold)
                    Text(hint.text)
                }
            }
        }
        .font(.system(size: 11))
        .foregroundStyle(.secondary)
        .lineLimit(1)
        .fixedSize()
    }
}

/// One window: app and title above, its picture below.
struct WindowCard: View {
    @ObservedObject var model: SwitcherModel
    @ObservedObject var pointer: CardPointer
    let index: Int

    @ViewBuilder
    var body: some View {
        // A window may close between two redraws, before the new layout arrives.
        if model.items.indices.contains(index) { content(model.items[index]) }
    }

    private func content(_ item: WindowItem) -> some View {
        let isSelected = model.selected == index
        let position = item.window.flatMap { model.positions[$0] }.map { "\($0.number) of \($0.count)" }
        let title = Self.title(of: item)
        let preview = model.layout.previewFrame
        return ZStack(alignment: .topLeading) {
            header(item, title, position)
            WindowPreview(item: item, icon: model.icons[item.pid], image: model.images[item.id])
                .frame(width: preview.width, height: preview.height)
                .offset(x: preview.minX, y: preview.minY)
            if isSelected {
                CardButtons(item: item, layout: model.layout, part: pointer.part, isStripOpen: pointer.strip == index)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
            .fill(Color.primary.opacity(isSelected ? 0.14 : 0.05)))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
            .strokeBorder(isSelected ? Color.accentColor : .clear, lineWidth: 3))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([item.appName, position, title].compactMap { $0 }.joined(separator: ", "))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    static func title(of item: WindowItem) -> String {
        if item.window == nil { return item.isElsewhere ? "Open on another desktop" : "No open window" }
        return CardLabels.windowTitle(item.title, app: item.appName)
    }

    private func header(_ item: WindowItem, _ title: String, _ position: String?) -> some View {
        HStack(spacing: 8) {
            // App first, then the window, so several windows of one app
            // are easy to tell from other apps and from each other.
            if let icon = model.icons[item.pid] { Image(nsImage: icon).resizable().frame(width: 30, height: 30) }
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Text(item.appName).font(.system(size: 13, weight: .bold)).minimumScaleFactor(0.8)
                    if let position {
                        Text(position)
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1)
                            .background(Color.primary.opacity(0.1), in: Capsule())
                            .fixedSize()
                    }
                }
                Text(title)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
            }
            .lineLimit(1)
            .truncationMode(.tail)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .frame(height: model.layout.headerHeight)
    }
}

/// The whole picture of one window, centred, or its app icon.
struct WindowPreview: View {
    let item: WindowItem
    let icon: NSImage?
    let image: CGImage?

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 5, style: .continuous).fill(Color.primary.opacity(0.06))
            if let image {
                Image(decorative: image, scale: 1)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
            } else if let icon {
                Image(nsImage: icon).resizable().aspectRatio(contentMode: .fit)
                    .frame(maxWidth: 64, maxHeight: 64)
            }
            if item.isAway {
                // In a corner, so it covers little of the picture.
                Text(item.isMinimized ? "Minimized" : "Hidden").font(.system(size: 10, weight: .medium))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(.regularMaterial, in: Capsule())
                    .padding(6)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
            }
        }
    }
}
