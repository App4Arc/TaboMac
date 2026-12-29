#if DEBUG
import SwiftUI
import TaboCore

/// Debug builds on GitHub's machines only: `TaboMac --pictures <folder>` draws
/// the app's own windows with made-up content, for the README and to see that
/// they look right.
@MainActor
enum Pictures {
    static func take() async {
        Prefs.registerDefaults()
        let back = Color(nsColor: .windowBackgroundColor)
        await save(SetupView(model: SetupModel()), SetupView.size, "setup")
        let settings = SettingsView(status: PermissionStatus(), extras: ExtrasStatus(), relaunch: {})
        await save(settings.background(back), nil, "settings")
        await save(settings.frame(height: 1700).background(back), NSSize(width: 500, height: 1700), "settings-long")
        Updates.shared.pretend(release("TaboMac"))
        await save(settings.background(back), nil, "settings-update")
        for dark in [false, true] {
            await save(switcher().background(dark ? Color(white: 0.16) : Color(white: 0.95)), nil, dark ? "switcher-dark" : "switcher", dark: dark)
        }
        exit(0)
    }

    private static func switcher() -> some View {
        let windows: [(id: String, app: String, title: String, look: Int)] = [
            ("com.apple.Safari", "Safari", "Weekend in the hills", 0), ("com.apple.Safari", "Safari", "Train times", 1),
            ("com.apple.Notes", "Notes", "Packing list", 2), ("com.apple.iCal", "Calendar", "January", 3),
            ("com.apple.Music", "Music", "Evening mix", 4), ("com.apple.mail", "Mail", "Inbox", 5)]
        let model = SwitcherModel()
        let pids = Dictionary(uniqueKeysWithValues: Set(windows.map(\.id)).sorted().enumerated().map { ($1, pid_t($0 + 1)) })
        for app in windows {
            guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: app.id) else { continue }
            model.icons[pids[app.id]!] = NSWorkspace.shared.icon(forFile: url.path)
        }
        model.items = windows.enumerated().map { i, w in
            WindowItem(window: CGWindowID(i + 1), pid: pids[w.id]!, appName: w.app, title: w.title,
                       size: CGSize(width: 1200, height: 750), isMinimized: false, isHidden: false)
        }
        for (item, w) in zip(model.items, windows) {
            let renderer = ImageRenderer(content: Sample(look: w.look).frame(width: 600, height: 375))
            renderer.scale = 1.5
            model.images[item.id] = renderer.cgImage
        }
        model.selected = 1
        var metrics = CardLayout.Metrics(maxWidth: 1080, maxHeight: 700)
        metrics.footer = KeyHints.height
        model.layout = CardLayout(groups: AppGroups.arrange(model.items, by: \.pid).map(\.count), metrics: metrics)
        return SwitcherView(model: model).frame(width: model.layout.size.width, height: model.layout.size.height)
    }

    /// A made-up window.
    private struct Sample: View {
        let look: Int
        private static let colors: [(Color, Color)] = [(.orange, .pink), (.teal, .blue), (.yellow, .orange), (.red, .orange), (.purple, .indigo), (.blue, .cyan)]

        private func bar(_ width: CGFloat, _ height: CGFloat = 12, _ opacity: Double = 0.16) -> some View {
            RoundedRectangle(cornerRadius: height / 2).fill(Color.black.opacity(opacity)).frame(width: width, height: height)
        }

        var body: some View {
            let (a, b) = Self.colors[look]
            let paint = LinearGradient(colors: [a, b], startPoint: .topLeading, endPoint: .bottomTrailing)
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    ForEach([Color.red, .yellow, .green], id: \.self) { Circle().fill($0.opacity(0.85)).frame(width: 13, height: 13) }
                    Spacer()
                }
                .padding(12)
                .background(Color(white: 0.93))
                Group {
                    switch look {
                    case 0:
                        VStack(alignment: .leading, spacing: 16) {
                            RoundedRectangle(cornerRadius: 12).fill(paint)
                            bar(330, 20, 0.5); bar(500); bar(440)
                        }
                    case 1, 5:
                        VStack(spacing: 14) {
                            ForEach(0..<6, id: \.self) { i in
                                HStack(spacing: 14) {
                                    Circle().fill(paint).frame(width: 32, height: 32)
                                    VStack(alignment: .leading, spacing: 6) { bar(CGFloat(170 + i * 37 % 90), 11, 0.45); bar(CGFloat(300 + i * 53 % 130), 9) }
                                    Spacer()
                                    bar(50, 9)
                                }
                            }
                        }
                    case 2:
                        VStack(alignment: .leading, spacing: 17) {
                            bar(210, 22, 0.5)
                            ForEach(0..<6, id: \.self) { i in
                                HStack(spacing: 12) {
                                    Circle().strokeBorder(a, lineWidth: 3).background(Circle().fill(i < 3 ? a : .clear)).frame(width: 22, height: 22)
                                    bar(CGFloat(190 + i * 61 % 160), 12, i < 3 ? 0.16 : 0.4)
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    case 3:
                        LazyVGrid(columns: Array(repeating: GridItem(spacing: 7), count: 7), spacing: 7) {
                            ForEach(1..<32, id: \.self) { day in
                                RoundedRectangle(cornerRadius: 7).fill([5, 13, 14, 22].contains(day) ? AnyShapeStyle(paint) : AnyShapeStyle(Color.black.opacity(0.06)))
                                    .frame(height: 50)
                                    .overlay(Text("\(day)").font(.system(size: 17, weight: .semibold)).foregroundStyle([5, 13, 14, 22].contains(day) ? .white : .black.opacity(0.6)))
                            }
                        }
                    default:
                        HStack(spacing: 30) {
                            RoundedRectangle(cornerRadius: 16).fill(paint).frame(width: 230, height: 230)
                                .overlay(Image(systemName: "music.note").font(.system(size: 80, weight: .semibold)).foregroundStyle(.white))
                            VStack(alignment: .leading, spacing: 17) {
                                bar(220, 20, 0.5); bar(150)
                                HStack(spacing: 26) { ForEach(["backward.fill", "pause.fill", "forward.fill"], id: \.self) { Image(systemName: $0).font(.system(size: 30)) } }
                                    .foregroundStyle(.black.opacity(0.7)).padding(.top, 16)
                            }
                        }
                    }
                }
                .padding(24)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(.white)
            }
        }
    }

    static var folder: String? {
        let arguments = CommandLine.arguments
        guard ProcessInfo.processInfo.environment["CI"] == "true",
              let flag = arguments.firstIndex(of: "--pictures"), flag + 1 < arguments.count else { return nil }
        return arguments[flag + 1]
    }

    private static func wait(_ seconds: Double) async { try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000)) }

    /// Twice as sharp as its size in points.
    private static func save(_ view: some View, _ size: NSSize?, _ name: String, dark: Bool = false) async {
        let host = NSHostingView(rootView: view)
        host.frame.size = size ?? host.fittingSize
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        window.contentView = host
        window.orderFrontRegardless()
        await wait(2.5)
        let size = host.bounds.size
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * 2), pixelsHigh: Int(size.height * 2), bitsPerSample: 8,
                                      samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        bitmap.size = size
        host.cacheDisplay(in: host.bounds, to: bitmap)
        try! bitmap.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: folder!).appendingPathComponent(name + ".png"))
        window.close()
    }

    private static func release(_ app: String) -> Release {
        let link = "https://github.com/App4Arc/\(app)/releases/download/v1.0.0/\(app).dmg"
        let json: [String: Any] = ["tag_name": "v1.0.0", "body": "Build 999", "assets": [["name": "\(app).dmg", "browser_download_url": link]]]
        return Release(json: try! JSONSerialization.data(withJSONObject: json), repository: "App4Arc/\(app)", file: "\(app).dmg")!
    }
}
#endif
