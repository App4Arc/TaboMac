import SwiftUI
import TaboCore

@MainActor
final class DockPanelModel: ObservableObject {
    @Published var appName = ""
    @Published var icon: NSImage?
    @Published var items: [WindowItem] = []
    @Published var images: [WindowItem.ID: CGImage] = [:]
    @Published var layout = DockPanelLayout()
    @Published var scroll: CGFloat = 0
    /// What the pointer is on.
    @Published var target: DockPanelLayout.Target?
    @Published var playing: NowPlaying?
    @Published var artwork: NSImage?
    @Published var dayTitle = ""
    @Published var isToday = true
    /// Nil until the calendar has answered.
    @Published var events: [DayEvent]?
    /// The user said no before, so macOS won't ask again.
    @Published var musicDenied = false
    @Published var calendarDenied = false
}

/// What shows beside a Dock icon. Every part sits where the layout says, which
/// is also where it is clicked.
struct DockPanelView: View {
    @ObservedObject var model: DockPanelModel
    private var layout: DockPanelLayout { model.layout }

    var body: some View {
        ZStack(alignment: .topLeading) {
            Text(model.appName).font(.system(size: 13, weight: .bold)).lineLimit(1)
                .placed(layout.title, .leading)
            if let music = layout.music { musicRow(music) }
            if let ask = layout.musicAsk {
                askRow(ask, model.musicDenied ? "Music controls are off in System Settings" : "Show and control what's playing here",
                       denied: model.musicDenied, .allowMusic)
            }
            if let day = layout.day { dayRows(day) }
            if let ask = layout.calendarAsk {
                askRow(ask, model.calendarDenied ? "Calendar access is off in System Settings" : "Show your events here",
                       denied: model.calendarDenied, .allowCalendar)
            }
            windows
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    // MARK: Windows

    private var windows: some View {
        ZStack(alignment: .topLeading) {
            ForEach(Array(zip(model.items, layout.cards.cards).enumerated()), id: \.element.0.id) { index, card in
                WindowTile(item: card.0, icon: model.icon, image: model.images[card.0.id], preview: layout.cards.previewFrame,
                           isHovered: model.target == .window(index) || model.target == .close(index),
                           isOnClose: model.target == .close(index))
                    .frame(width: card.1.width, height: card.1.height)
                    .offset(x: card.1.minX, y: card.1.minY - model.scroll)
            }
        }
        .frame(width: layout.windows.width, height: layout.windows.height, alignment: .topLeading)
        .clipped()
        .offset(x: layout.windows.minX, y: layout.windows.minY)
    }

    // MARK: Music

    @ViewBuilder
    private func musicRow(_ m: DockPanelLayout.Music) -> some View {
        box(m.row)
        Group {
            if let artwork = model.artwork ?? model.icon {
                Image(nsImage: artwork).resizable().aspectRatio(contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
            }
        }
        .placed(m.artwork, .center)
        VStack(alignment: .leading, spacing: 1) {
            Text(model.playing?.track ?? "Nothing playing").font(.system(size: 12, weight: .semibold))
            if let artist = model.playing?.artist, !artist.isEmpty {
                Text(artist).font(.system(size: 11)).foregroundStyle(.secondary)
            }
        }
        .lineLimit(1)
        .placed(m.text, .leading)
        symbol("backward.fill", "Previous track", m.previous, .previousTrack)
        symbol(model.playing?.isPlaying == true ? "pause.fill" : "play.fill",
               model.playing?.isPlaying == true ? "Pause" : "Play", m.playPause, .playPause, size: 16)
        symbol("forward.fill", "Next track", m.next, .nextTrack)
    }

    // MARK: Calendar

    @ViewBuilder
    private func dayRows(_ day: DockPanelLayout.Day) -> some View {
        box(day.row)
        symbol("chevron.left", "Previous day", day.previous, .previousDay, size: 11)
        Text(model.dayTitle).font(.system(size: 12, weight: .semibold)).lineLimit(1).placed(day.title, .center)
        symbol("chevron.right", "Next day", day.next, .nextDay, size: 11)
        if !model.isToday { textButton("Today", day.today, .today) }
        if let events = model.events {
            if events.isEmpty, let first = day.events.first, let last = day.events.last {
                Text("No events").font(.system(size: 12)).foregroundStyle(.secondary).placed(first.union(last), .center)
            }
            let shown = EventList.shown(of: events.count)
            ForEach(Array(zip(events.prefix(shown.events), day.events)), id: \.0.id) { event, frame in
                EventRow(event: event).placed(frame, .leading)
            }
            if shown.more > 0, let last = day.events.last {
                Text("+\(shown.more) more").font(.system(size: 11)).foregroundStyle(.secondary)
                    .padding(.leading, EventRow.timeWidth + 17)
                    .placed(last, .leading)
            }
        }
    }

    // MARK: Parts

    private func box(_ frame: CGRect) -> some View {
        RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(0.06)).placed(frame, .center)
    }

    @ViewBuilder
    private func askRow(_ ask: DockPanelLayout.Ask, _ text: String, denied: Bool, _ target: DockPanelLayout.Target) -> some View {
        box(ask.text.union(ask.button).insetBy(dx: -8, dy: 0))
        Text(text).font(.system(size: 11.5)).foregroundStyle(.secondary).lineLimit(2).placed(ask.text, .leading)
        textButton(denied ? "Open…" : "Allow…", ask.button, target)
    }

    private func symbol(_ name: String, _ label: String, _ frame: CGRect, _ target: DockPanelLayout.Target, size: CGFloat = 13) -> some View {
        Image(systemName: name)
            .font(.system(size: size, weight: .semibold))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.primary.opacity(model.target == target ? 0.14 : 0)))
            .placed(frame, .center)
            .accessibilityLabel(label)
    }

    private func textButton(_ text: String, _ frame: CGRect, _ target: DockPanelLayout.Target) -> some View {
        Text(text)
            .font(.system(size: 11.5, weight: .medium))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.primary.opacity(model.target == target ? 0.22 : 0.12)))
            .placed(frame, .center)
    }
}

private extension View {
    func placed(_ frame: CGRect, _ alignment: Alignment) -> some View {
        self.frame(width: frame.width, height: frame.height, alignment: alignment)
            .offset(x: frame.minX, y: frame.minY)
    }
}

private struct WindowTile: View {
    let item: WindowItem
    let icon: NSImage?
    let image: CGImage?
    let preview: CGRect
    let isHovered: Bool
    let isOnClose: Bool

    var body: some View {
        ZStack(alignment: .topLeading) {
            HStack(spacing: 4) {
                Text(WindowCard.title(of: item)).font(.system(size: 11.5)).lineLimit(1)
                Spacer(minLength: 0)
                if isHovered, item.window != nil {
                    Image(systemName: "xmark")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(isOnClose ? AnyShapeStyle(.white) : AnyShapeStyle(.secondary))
                        .frame(width: 18, height: 18)
                        .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(isOnClose ? Color.red : .clear))
                        .accessibilityLabel("Close")
                }
            }
            .padding(.leading, 8)
            .padding(.trailing, 4)
            .frame(height: preview.minY)
            WindowPreview(item: item, icon: icon, image: image)
                .frame(width: preview.width, height: preview.height)
                .offset(x: preview.minX, y: preview.minY)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(isHovered ? 0.14 : 0.05)))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous)
            .strokeBorder(isHovered ? Color.accentColor : .clear, lineWidth: 2))
    }
}

private struct EventRow: View {
    static let timeWidth: CGFloat = 62
    let event: DayEvent

    private var time: String {
        switch event.time {
        case .allDay: return "all day"
        case .from(let date): return date.formatted(date: .omitted, time: .shortened)
        case .until(let date): return "to " + date.formatted(date: .omitted, time: .shortened)
        }
    }

    var body: some View {
        HStack(spacing: 7) {
            Text(time).font(.system(size: 11).monospacedDigit()).foregroundStyle(.secondary)
                .minimumScaleFactor(0.8)
                .frame(width: Self.timeWidth, alignment: .trailing)
            RoundedRectangle(cornerRadius: 1.5).fill(event.color.map { Color(cgColor: $0) } ?? .secondary).frame(width: 3, height: 14)
            Text(event.title).font(.system(size: 12))
            Spacer(minLength: 0)
        }
        .lineLimit(1)
    }
}
