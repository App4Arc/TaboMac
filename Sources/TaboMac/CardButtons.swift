import SwiftUI
import TaboCore

/// What the pointer is on, for drawing the buttons. The strip opens after
/// resting on the green one.
@MainActor
final class CardPointer: ObservableObject {
    @Published private(set) var part: CardPart?
    /// The card whose strip is open.
    @Published private(set) var strip: Int?
    private(set) var card: Int?
    private var timer: Timer?

    func move(to card: Int?, _ part: CardPart?, canResize: Bool) {
        let isSame = card == self.card && part == self.part
        self.card = card
        if part != self.part { self.part = part }
        var staysOpen = false
        if case .snap = part { staysOpen = true }
        if part == .button(.resize) { staysOpen = true }
        if strip != nil, strip != card || !staysOpen { strip = nil }
        guard !isSame else { return }
        timer?.invalidate()
        timer = nil
        guard part == .button(.resize), canResize, strip == nil, let card else { return }
        let timer = Timer(timeInterval: 0.35, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.strip = card }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func reset() { move(to: nil, nil, canResize: false) }
}

/// The red, yellow and green buttons over a picture, and the strip below them.
struct CardButtons: View {
    let item: WindowItem
    let layout: CardLayout
    /// Nil when the pointer is not on this card.
    let part: CardPart?
    let isStripOpen: Bool

    private var shown: [WindowButton] {
        let shown = WindowActions.shown(item)
        return WindowButton.allCases.filter(shown.contains)
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            if let first = shown.first, let last = shown.last {
                let frame = layout.frame(of: first).union(layout.frame(of: last))
                place(Capsule().fill(.black.opacity(0.45)), frame)
                ForEach(shown, id: \.self) { button in place(dot(button), layout.frame(of: button)) }
            }
            if isStripOpen {
                let frame = Snap.allCases.map { layout.frame(of: $0) }.reduce(CGRect.null) { $0.union($1) }
                place(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(.black.opacity(0.7)), frame)
                ForEach(Snap.allCases, id: \.self) { snap in place(cell(snap), layout.frame(of: snap)) }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func place(_ view: some View, _ frame: CGRect) -> some View {
        view.frame(width: frame.width, height: frame.height).offset(x: frame.minX, y: frame.minY)
    }

    private func dot(_ button: WindowButton) -> some View {
        let isDimmed = button == .resize && !item.canResize
        let isOn = part == .button(button) && !isDimmed
        let (color, symbol, label): (Color, String, String) = switch button {
        case .close: (Color(red: 1, green: 0.37, blue: 0.34), "xmark", item.window == nil ? "Quit" : "Close")
        case .minimize: (Color(red: 1, green: 0.74, blue: 0.18), item.isMinimized ? "arrow.up" : "minus", item.isMinimized ? "Bring back" : "Minimize")
        case .resize: (Color(red: 0.16, green: 0.79, blue: 0.26), "arrow.up.left.and.arrow.down.right", "Fill the screen, or go back")
        }
        return ZStack {
            Circle().fill(isDimmed ? Color.gray : color)
            Image(systemName: symbol).font(.system(size: 7.5, weight: .heavy)).foregroundStyle(.black.opacity(isDimmed ? 0.35 : 0.65))
        }
        .frame(width: isOn ? 17 : 14, height: isOn ? 17 : 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityLabel(label)
    }

    private func cell(_ snap: Snap) -> some View {
        let (symbol, label) = switch snap {
        case .leftHalf: ("rectangle.lefthalf.filled", "Left half")
        case .rightHalf: ("rectangle.righthalf.filled", "Right half")
        case .fill: ("rectangle.fill", "Fill the screen")
        }
        return Image(systemName: symbol).font(.system(size: 13)).foregroundStyle(.white)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(.white.opacity(part == .snap(snap) ? 0.3 : 0)).padding(2))
            .accessibilityLabel(label)
    }
}
