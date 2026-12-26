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
    /// How far the small previews of an app have slid.
    @Published var slides: [pid_t: Int] = [:]
    /// One card per app instead of one per window.
    var isGrouped = true
    var showsHints = true
    var icons: [pid_t: NSImage] = [:]

    var selectedCard: Int? { layout.card(ofWindow: selected) }
    private func pid(ofCard card: Int) -> pid_t? {
        guard layout.cards.indices.contains(card) else { return nil }
        let first = layout.cards[card].windows.lowerBound
        return items.indices.contains(first) ? items[first].pid : nil
    }
    func slide(_ card: Int) -> Int { pid(ofCard: card).flatMap { slides[$0] } ?? 0 }
    func setSlide(_ slide: Int, _ card: Int) { if let pid = pid(ofCard: card) { slides[pid] = slide } }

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
                KeyHints(hasSeveral: model.selectedCard.map { model.layout.cards[$0].windows.count > 1 } ?? false)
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
                ForEach(cards) { card in
                    AppCard(model: model, index: card.index, card: card.card)
                        .frame(width: card.card.frame.width, height: card.card.frame.height)
                        .offset(x: card.card.frame.minX, y: card.card.frame.minY - model.scroll)
                }
            }
        }
    }

    private struct Entry: Identifiable {
        let id: WindowItem.ID
        let index: Int
        let card: CardLayout.Card
    }

    /// Skips cards for which the list and the layout don't match yet.
    private var cards: [Entry] {
        model.layout.cards.enumerated().compactMap { index, card in
            guard model.items.indices.contains(card.windows.upperBound - 1) else { return nil }
            return Entry(id: model.items[card.windows.lowerBound].id, index: index, card: card)
        }
    }
}

/// One line at the bottom that says what the keys do.
struct KeyHints: View {
    static let height: CGFloat = 28
    let hasSeveral: Bool

    private static let nextApp = ("Tab", "next app"), nextWindow = ("↓ or `", "next window"), pick = ("1–9", "pick"),
                       close = ("W", "close"), cancel = ("Esc", "cancel")

    var body: some View {
        // The longest version that fits on the panel.
        ViewThatFits(in: .horizontal) {
            if hasSeveral {
                line([Self.nextApp, Self.nextWindow, Self.pick, Self.close, Self.cancel])
                line([Self.nextApp, Self.nextWindow, Self.pick])
                line([Self.nextWindow, Self.pick])
                line([Self.nextWindow])
            } else {
                line([Self.nextApp, Self.close, Self.cancel])
                line([Self.nextApp, Self.cancel])
            }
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

/// One app: its last used window large, the others small beside it.
struct AppCard: View {
    @ObservedObject var model: SwitcherModel
    let index: Int
    let card: CardLayout.Card

    private var isSelected: Bool { card.windows.contains(model.selected) }
    private var hasSeveral: Bool { card.windows.count > 1 }
    /// The window the header is about.
    private var item: WindowItem { model.items[isSelected ? model.selected : card.windows.lowerBound] }
    private var icon: NSImage? { model.icons[item.pid] }

    private var windowTitle: String {
        if item.window == nil { return item.isElsewhere ? "Open on another desktop" : "No open window" }
        return CardLabels.windowTitle(item.title, app: item.appName)
    }
    private var position: CardLabels.Position? { item.window.flatMap { model.positions[$0] } }
    private var badge: String? {
        if hasSeveral { return "\(card.windows.count) windows" }
        return position.map { "\($0.number) of \($0.count)" }
    }
    /// The key that picks a window, shown on the highlighted card only.
    private func number(_ window: Int) -> Int? {
        let number = window - card.windows.lowerBound + 1
        return isSelected && hasSeveral && number <= 9 ? number : nil
    }
    private var spoken: String {
        [item.appName, position.map { "\($0.number) of \($0.count)" }, windowTitle].compactMap { $0 }.joined(separator: ", ")
    }

    @ViewBuilder
    var body: some View {
        // A window may close between two redraws, before the new layout arrives.
        if card.windows.upperBound <= model.items.count { content }
    }

    private var content: some View {
        ZStack(alignment: .topLeading) {
            header
            place(WindowPreview(item: model.items[card.windows.lowerBound], icon: icon,
                                image: model.images[model.items[card.windows.lowerBound].id], isSmall: false,
                                isSelected: hasSeveral && model.selected == card.windows.lowerBound,
                                number: number(card.windows.lowerBound)), card.large)
            ForEach(model.layout.tiles(in: index, first: model.slide(index)), id: \.window) { tile in
                place(WindowPreview(item: model.items[tile.window], icon: icon,
                                    image: model.images[model.items[tile.window].id], isSmall: true,
                                    isSelected: model.selected == tile.window, number: number(tile.window)), tile.frame)
            }
            if let more = model.layout.more(in: index) {
                place(Text("+\(more.count)")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(Color.primary.opacity(0.08))),
                      more.frame)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
            .fill(Color.primary.opacity(isSelected ? 0.14 : 0.05)))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
            .strokeBorder(isSelected && !hasSeveral ? Color.accentColor : .clear, lineWidth: 3))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    /// Puts a view exactly where the layout says, which is also where it is clicked.
    private func place(_ view: some View, _ frame: CGRect) -> some View {
        view.frame(width: frame.width, height: frame.height)
            .offset(x: frame.minX - card.frame.minX, y: frame.minY - card.frame.minY)
    }

    private var header: some View {
        HStack(spacing: 8) {
            // App first, then the window, so several windows of one app
            // are easy to tell from other apps and from each other.
            if let icon { Image(nsImage: icon).resizable().frame(width: 30, height: 30) }
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Text(item.appName).font(.system(size: 13, weight: .semibold))
                    if let badge {
                        Text(badge)
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1)
                            .background(Color.primary.opacity(0.1), in: Capsule())
                            .fixedSize()
                    }
                }
                Text(windowTitle)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
            }
            .lineLimit(1)
            .truncationMode(.tail)
            Spacer(minLength: 0)
            if isSelected, !hasSeveral, item.window != nil {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.secondary)
                    .frame(width: 16, height: 16)
            }
        }
        .padding(.horizontal, 10)
        .frame(height: CardLayout.headerHeight)
    }
}

/// The picture of one window, or its app icon.
struct WindowPreview: View {
    let item: WindowItem
    let icon: NSImage?
    let image: CGImage?
    let isSmall: Bool
    /// Outlined, with its own close button. Cards with one window do this themselves.
    let isSelected: Bool
    let number: Int?

    private var isAway: Bool { item.isMinimized || item.isHidden }
    private var radius: CGFloat { isSmall ? 4 : 5 }

    var body: some View {
        ZStack {
            if isSmall { RoundedRectangle(cornerRadius: radius, style: .continuous).fill(Color.primary.opacity(0.06)) }
            if let image {
                Image(decorative: image, scale: 1)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
                if let icon, !isSmall {
                    Image(nsImage: icon)
                        .resizable()
                        .frame(width: 36, height: 36)
                        .shadow(color: .black.opacity(0.35), radius: 3, y: 1)
                        .padding(5)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                }
            } else {
                if !isSmall { RoundedRectangle(cornerRadius: radius, style: .continuous).fill(Color.primary.opacity(0.06)) }
                VStack(spacing: 2) {
                    if let icon {
                        Image(nsImage: icon).resizable().aspectRatio(contentMode: .fit)
                            .frame(maxWidth: isSmall ? 26 : 64, maxHeight: isSmall ? 26 : 64)
                    }
                    // Without pictures, only the title tells small windows apart.
                    if isSmall, item.window != nil {
                        Text(CardLabels.windowTitle(item.title, app: item.appName))
                            .font(.system(size: 9))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .padding(.horizontal, 4)
                    }
                }
            }
            if isAway {
                // In a corner, so it covers little of the picture.
                Group {
                    if isSmall {
                        Image(systemName: item.isMinimized ? "minus" : "eye.slash").font(.system(size: 8, weight: .bold))
                            .frame(width: 15, height: 13)
                    } else {
                        Text(item.isMinimized ? "Minimized" : "Hidden").font(.system(size: 10, weight: .medium))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                    }
                }
                .background(.regularMaterial, in: Capsule())
                .padding(isSmall ? 3 : 6)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
            }
        }
        .overlay(alignment: .topLeading) {
            if let number {
                Text("\(number)")
                    .font(.system(size: 9.5, weight: .semibold))
                    .frame(width: 15, height: 15)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                    .padding(3)
            }
        }
        .overlay(alignment: .topTrailing) {
            if isSelected {
                Image(systemName: "xmark")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(.secondary)
                    .frame(width: 15, height: 15)
                    .background(.regularMaterial, in: Circle())
                    .frame(width: CardLayout.smallCloseSize, height: CardLayout.smallCloseSize)
            }
        }
        .overlay(RoundedRectangle(cornerRadius: radius + 2, style: .continuous)
            .inset(by: -2)
            .strokeBorder(isSelected ? Color.accentColor : .clear, lineWidth: 3))
    }
}
