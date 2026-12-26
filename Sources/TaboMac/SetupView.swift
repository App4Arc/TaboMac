import SwiftUI
import TaboCore

/// The same assistant as in ClipoMac: steps on the left, one page at a time.
struct SetupView: View {
    static let size = NSSize(width: 740, height: 520)
    @ObservedObject var model: SetupModel

    var body: some View {
        HStack(spacing: 0) {
            SetupSidebar(model: model)
                .frame(width: 214)
                .background(Backdrop(material: .sidebar))
            Rectangle().fill(Color.primary.opacity(0.08)).frame(width: 1)
            VStack(spacing: 0) {
                ZStack(alignment: .topLeading) {
                    page.id(model.step).transition(slide)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .padding(.horizontal, 34)
                .padding(.top, 42)
                .clipped()
                Rectangle().fill(Color.primary.opacity(0.08)).frame(height: 1)
                buttons.padding(.horizontal, 22).frame(height: 60)
            }
            .background(Backdrop(material: .windowBackground))
        }
        .frame(width: Self.size.width, height: Self.size.height)
    }

    private var slide: AnyTransition {
        let (from, to): (Edge, Edge) = model.isGoingBack ? (.leading, .trailing) : (.trailing, .leading)
        return .asymmetric(insertion: .move(edge: from).combined(with: .opacity), removal: .move(edge: to).combined(with: .opacity))
    }

    @ViewBuilder private var page: some View {
        switch model.step {
        case .welcome: WelcomePage(model: model)
        case .options: OptionsPage(model: model)
        case .install: InstallPage(model: model)
        case .done: DonePage()
        }
    }

    private var buttons: some View {
        HStack(spacing: 10) {
            if model.step == .options || (model.step == .install && model.error != nil) {
                Button { model.go(to: model.step == .options ? .welcome : .options) } label: { Label("Back", systemImage: "chevron.left") }
                    .controlSize(.large)
                    .keyboardShortcut(.cancelAction)
            }
            Spacer()
            switch model.step {
            case .welcome:
                if model.plan == .goBack {
                    Button("Replace It Anyway") { model.go(to: .options) }.controlSize(.large)
                    primary("Keep the Newer One", nil) { NSApp.terminate(nil) }
                } else {
                    primary("Continue", "arrow.right") { model.go(to: .options) }
                }
            case .options:
                primary(model.plan == .update ? "Update" : "Install", "arrow.down.circle") { model.go(to: .install) }
            case .install:
                if model.error != nil {
                    primary("Try Again", "arrow.clockwise") { Task { await model.install() } }
                } else if model.needsApproval {
                    Button("Open TaboMac") { Task { await model.openAgain() } }.controlSize(.large)
                    primary("Open Privacy & Security", nil) { Permissions.openSecuritySettings() }
                } else {
                    primary("Installing…", nil) {}.disabled(true)
                }
            case .done:
                primary("Done", "checkmark") { NSApp.terminate(nil) }
            }
        }
    }

    private func primary(_ title: String, _ symbol: String?, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Text(title)
                if let symbol { Image(systemName: symbol) }
            }
            .padding(.horizontal, 6)
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
        .keyboardShortcut(.defaultAction)
    }
}

/// For animations when a page appears. `@State` needs full Xcode.
private final class Appearance: ObservableObject {
    @Published var isDone = false
}

private struct Card: ViewModifier {
    func body(content: Content) -> some View {
        content
            .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.035)))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.primary.opacity(0.07)))
    }
}

// MARK: - The steps on the left

private struct SetupSidebar: View {
    @ObservedObject var model: SetupModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 64, height: 64)
            Text("TaboMac").font(.system(size: 17, weight: .semibold)).padding(.top, 10)
            Text("Version \(Credit.version) (\(Credit.build))").font(.system(size: 11)).foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 0) {
                ForEach(SetupStep.allCases, id: \.self) { StepRow(model: model, step: $0) }
            }
            .padding(.top, 30)
            Spacer()
            Text(Credit.text).font(.system(size: 11)).foregroundStyle(.secondary)
        }
        .padding(.horizontal, 24)
        .padding(.top, 46)
        .padding(.bottom, 18)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct StepRow: View {
    @ObservedObject var model: SetupModel
    let step: SetupStep

    private var isDone: Bool { step.rawValue < model.step.rawValue || (step == .done && model.step == .done) }
    private var isCurrent: Bool { step == model.step && step != .done }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(spacing: 0) {
                ZStack {
                    Circle().fill(isDone ? Color.green : isCurrent ? Color.accentColor : Color.clear)
                    Circle().stroke(isDone || isCurrent ? Color.clear : Color.secondary.opacity(0.5), lineWidth: 1.5)
                    if isDone {
                        Image(systemName: "checkmark").font(.system(size: 9, weight: .bold)).foregroundStyle(.white)
                    } else if isCurrent {
                        Circle().fill(.white).frame(width: 6, height: 6)
                    }
                }
                .frame(width: 18, height: 18)
                if step != SetupStep.allCases.last {
                    Capsule()
                        .fill(isDone ? Color.green.opacity(0.7) : Color.primary.opacity(0.12))
                        .frame(width: 2, height: 24)
                        .padding(.vertical, 3)
                }
            }
            Text(step.title)
                .font(.system(size: 13, weight: isCurrent ? .semibold : .regular))
                .foregroundStyle(step.rawValue <= model.step.rawValue ? Color.primary : Color.secondary)
                .padding(.top, 1)
        }
        .contentShape(Rectangle())
        .onTapGesture { if model.step.canJump(to: step) { model.go(to: step) } }
        .help(model.step.canJump(to: step) ? "Go back to \(step.title)" : "")
    }
}

// MARK: - Introduction

private struct WelcomePage: View {
    @ObservedObject var model: SetupModel
    @StateObject private var appearance = Appearance()

    private var title: String {
        switch model.plan {
        case .install: "Welcome to TaboMac"
        case .update: "Update TaboMac"
        case .reinstall: "Install TaboMac again"
        case .goBack: "You have a newer TaboMac"
        }
    }

    private var text: String {
        switch model.plan {
        case .install: "See and switch between all your windows. Setup takes a few seconds."
        case .update: "A newer version is ready. Your settings stay as they are."
        case .reinstall: "This version is already installed. Your settings stay as they are."
        case .goBack: "Version \(model.installedVersion) is already installed. This one, \(Credit.version) (\(Credit.build)), is older."
        }
    }

    private var features: [(symbol: String, color: Color, title: String, text: String)] {
        [("macwindow.on.rectangle", .blue, "See every window", "Live previews of all open windows, also on other desktops."),
         ("dock.rectangle", .purple, "Point at the Dock", "See an app's windows, what is playing, or today's events."),
         ("keyboard", .orange, "One shortcut away", "Press \(Shortcut.current.keys) in any app. Close and resize from there.")]
    }

    var body: some View {
        let shown = appearance.isDone
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 6) {
                Text(title).font(.system(size: 26, weight: .bold))
                Text(text).font(.system(size: 13)).foregroundStyle(.secondary)
            }
            VStack(spacing: 8) {
                ForEach(features.indices, id: \.self) { i in
                    feature(i)
                        .opacity(shown ? 1 : 0)
                        .offset(x: shown ? 0 : 24)
                        .animation(.spring(response: 0.5, dampingFraction: 0.8).delay(0.1 + Double(i) * 0.08), value: shown)
                }
            }
            Spacer(minLength: 0)
            developer.padding(.bottom, 18)
        }
        .onAppear { appearance.isDone = true }
    }

    private func feature(_ i: Int) -> some View {
        HStack(spacing: 12) {
            Image(systemName: features[i].symbol)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 32, height: 32)
                .background(RoundedRectangle(cornerRadius: 8).fill(features[i].color.gradient))
            VStack(alignment: .leading, spacing: 2) {
                Text(features[i].title).font(.system(size: 13, weight: .semibold))
                Text(features[i].text).font(.system(size: 11.5)).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .modifier(Card())
    }

    private var developer: some View {
        HStack(spacing: 12) {
            Text("A4")
                .font(.system(size: 13, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
                .frame(width: 36, height: 36)
                .background(Circle().fill(LinearGradient(colors: [.indigo, .blue], startPoint: .topLeading, endPoint: .bottomTrailing)))
            VStack(alignment: .leading, spacing: 1) {
                Text(Credit.text).font(.system(size: 13, weight: .semibold))
                Link(Credit.url.host() ?? "", destination: Credit.url).font(.system(size: 11))
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 1) {
                Text("Version \(Credit.version)").font(.system(size: 11, weight: .medium))
                Text("macOS 14 or later").font(.system(size: 10)).foregroundStyle(.secondary)
            }
        }
        .padding(12)
        .modifier(Card())
    }
}

// MARK: - Location & Options

private struct OptionsPage: View {
    @ObservedObject var model: SetupModel

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Choose where TaboMac goes").font(.system(size: 22, weight: .bold))
            label("Install the app in")
            HStack(spacing: 10) {
                choice(.system, "macwindow", "All users", "/Applications", isEnabled: model.canUseSystemFolder)
                choice(.user, "person.crop.square", "Just me", "~/Applications", isEnabled: true)
            }
            label("Options")
            VStack(spacing: 0) {
                if model.asksAboutLogin {
                    option("power", .green, "Open TaboMac when I log in", $model.opensAtLogin)
                    Divider().padding(.leading, 40)
                }
                option("dock.rectangle", .purple, "Show windows when I point at the Dock", $model.showsDock)
                Divider().padding(.leading, 40)
                option("xmark", .red, "Quit an app when I close its last window", $model.quitsWithLastWindow)
            }
            .padding(.horizontal, 10)
            .modifier(Card())
            Text("You can change these later in TaboMac's Settings\(model.asksAboutLogin ? "" : ", and also whether it opens at login").")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        }
    }

    private func label(_ text: String) -> some View {
        Text(text).font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary).padding(.bottom, -8)
    }

    private func choice(_ place: Installer.Location, _ icon: String, _ title: String, _ detail: String, isEnabled: Bool) -> some View {
        let isSelected = model.place == place
        return Button { model.place = place } label: {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: icon)
                    .font(.system(size: 18))
                    .foregroundStyle(isSelected ? Color.accentColor : Color.secondary)
                    .frame(width: 24)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.system(size: 12.5, weight: .semibold))
                    Text(detail).font(.system(size: 11)).foregroundStyle(.secondary)
                }
                Spacer(minLength: 4)
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 15))
                    .foregroundStyle(isSelected ? Color.accentColor : Color.secondary.opacity(0.5))
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 10).fill(isSelected ? Color.accentColor.opacity(0.1) : Color.primary.opacity(0.035)))
            .overlay(RoundedRectangle(cornerRadius: 10)
                .strokeBorder(isSelected ? Color.accentColor : Color.primary.opacity(0.07), lineWidth: isSelected ? 1.5 : 1))
            .contentShape(RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .opacity(isEnabled ? 1 : 0.45)
        .help(isEnabled ? "" : "Your account can't change this folder")
        .animation(.spring(response: 0.28, dampingFraction: 0.7), value: isSelected)
    }

    private func option(_ icon: String, _ color: Color, _ title: String, _ isOn: Binding<Bool>) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 22, height: 22)
                .background(RoundedRectangle(cornerRadius: 6).fill(isOn.wrappedValue ? color.gradient : Color.gray.opacity(0.5).gradient))
            Text(title).font(.system(size: 12))
            Spacer()
            Toggle(title, isOn: isOn).labelsHidden().toggleStyle(.switch).controlSize(.small)
        }
        .padding(.vertical, 7)
    }
}

// MARK: - Installation

private struct InstallPage: View {
    @ObservedObject var model: SetupModel

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            Text(model.error != nil ? "Installation didn't finish" : model.needsApproval ? "One more step: allow TaboMac" : "Installing TaboMac…").font(.system(size: 22, weight: .bold))
            HStack(spacing: 28) {
                ring.frame(width: 104, height: 104)
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(model.jobs) { job in
                        HStack(spacing: 10) {
                            mark(job.state).font(.system(size: 15)).frame(width: 18, height: 18)
                            Text(job.title)
                                .font(.system(size: 13, weight: job.state == .running ? .medium : .regular))
                                .foregroundStyle(job.state == .pending ? .secondary : .primary)
                        }
                    }
                }
            }
            if model.needsApproval {
                VStack(alignment: .leading, spacing: 8) {
                    Text("TaboMac is installed. macOS asks for your OK once more, because it is not notarized by Apple.")
                    Text("1.  If macOS shows a message about TaboMac, click Done in it.")
                    Text("2.  Click Open Privacy & Security below and scroll down to Security.")
                    Text("3.  Next to TaboMac, click Open Anyway.")
                    Text("This window goes on by itself when TaboMac runs.").foregroundStyle(.secondary)
                }
                .font(.system(size: 12))
                .fixedSize(horizontal: false, vertical: true)
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.accentColor.opacity(0.1)))
            }
            if let error = model.error {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .font(.system(size: 12))
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(10)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Color.red.opacity(0.08)))
            }
        }
        .task { if model.needsApproval { return }; if model.jobs.isEmpty || model.error != nil { await model.install() } }
    }

    @ViewBuilder private func mark(_ state: SetupTaskState) -> some View {
        switch state {
        case .pending: Circle().stroke(Color.secondary.opacity(0.4), lineWidth: 1.5).frame(width: 15, height: 15)
        case .running: ProgressView().controlSize(.small)
        case .done: Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
        case .failed: Image(systemName: "xmark.circle.fill").foregroundStyle(.red)
        }
    }

    private var ring: some View {
        ZStack {
            Circle().stroke(Color.primary.opacity(0.08), lineWidth: 9)
            Circle()
                .trim(from: 0, to: max(model.progress, 0.02))
                .stroke(model.error == nil ? Color.accentColor : Color.red, style: StrokeStyle(lineWidth: 9, lineCap: .round))
                .rotationEffect(.degrees(-90))
            VStack(spacing: 0) {
                Text("\(Int(model.progress * 100))").font(.system(size: 26, weight: .bold, design: .rounded)).monospacedDigit()
                Text("percent").font(.system(size: 9)).foregroundStyle(.secondary)
            }
        }
        .animation(.easeInOut(duration: 0.4), value: model.progress)
    }
}

// MARK: - Summary

private struct DonePage: View {
    @StateObject private var appearance = Appearance()

    var body: some View {
        let shown = appearance.isDone
        VStack(spacing: 14) {
            Spacer()
            ZStack {
                Circle().fill(Color.green.opacity(0.15)).frame(width: 112, height: 112)
                Circle().fill(Color.green.gradient).frame(width: 78, height: 78)
                Image(systemName: "checkmark").font(.system(size: 34, weight: .bold)).foregroundStyle(.white)
            }
            .scaleEffect(shown ? 1 : 0.4)
            .animation(.spring(response: 0.55, dampingFraction: 0.62), value: shown)
            Text("TaboMac is installed").font(.system(size: 24, weight: .bold))
            Text("It is running now. Look for its icon in the menu bar.").font(.system(size: 13)).foregroundStyle(.secondary)
            HStack(spacing: 6) {
                Text("Try it any time:").font(.system(size: 12)).foregroundStyle(.secondary)
                ForEach(Shortcut.current.keys.split(separator: " ").map(String.init), id: \.self) { key in
                    Text(key)
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                        .padding(.horizontal, 9)
                        .frame(minWidth: 28, minHeight: 26)
                        .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.07)))
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.primary.opacity(0.12)))
                }
            }
            if Permissions.access != .allApps {
                Text("Click Done to see which permissions TaboMac needs.")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            Spacer()
        }
        .frame(maxWidth: .infinity)
        .padding(.bottom, 24)
        .onAppear { appearance.isDone = true }
    }
}

private struct Backdrop: NSViewRepresentable {
    let material: NSVisualEffectView.Material

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.state = .followsWindowActiveState
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) { view.material = material }
}
