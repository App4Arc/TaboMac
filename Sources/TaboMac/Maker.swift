import SwiftUI

/// App4Arc's four arcs on night blue, the same as on app4arc.com.
struct App4ArcMark: View {
    var size: CGFloat = 36

    private struct Arc: Shape {
        let radius: CGFloat
        func path(in rect: CGRect) -> Path {
            let unit = rect.width / 64
            var path = Path()
            path.move(to: CGPoint(x: (32 - radius) * unit, y: 53 * unit))
            path.addLine(to: CGPoint(x: (32 - radius) * unit, y: 38.5 * unit))
            path.addArc(center: CGPoint(x: 32 * unit, y: 38.5 * unit), radius: radius * unit,
                        startAngle: .degrees(180), endAngle: .degrees(0), clockwise: false)
            path.addLine(to: CGPoint(x: (32 + radius) * unit, y: 53 * unit))
            return path
        }
    }

    private static let arcs: [(radius: CGFloat, color: Color)] = [
        (24.5, Color(red: 0.910, green: 0.224, blue: 0.122)), (18.5, Color(red: 1, green: 0.616, blue: 0.722)),
        (12.5, Color(red: 1, green: 0.953, blue: 0.863)), (6.5, Color(red: 0.094, green: 0.341, blue: 0.961))]

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.235, style: .continuous).fill(Color(red: 0.043, green: 0.078, blue: 0.251))
            ForEach(Self.arcs.indices, id: \.self) { i in
                Arc(radius: Self.arcs[i].radius).stroke(Self.arcs[i].color, lineWidth: size * 4.4 / 64)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// Who made the app, and where to find them.
struct MakerCard: View {
    var needs = ""

    var body: some View {
        HStack(spacing: 12) {
            App4ArcMark()
            VStack(alignment: .leading, spacing: 2) {
                Text("Developed by \(Credit.developer)").font(.system(size: 13, weight: .semibold))
                HStack(spacing: 5) {
                    Link(Credit.site.host ?? "", destination: Credit.site)
                    Text("·").foregroundStyle(.tertiary)
                    Link(Credit.email, destination: URL(string: "mailto:\(Credit.email)")!)
                }
                .font(.system(size: 11))
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 2) {
                Text("Version \(Credit.version)").font(.system(size: 11, weight: .medium))
                Text(needs.isEmpty ? "Build \(Credit.build)" : needs).font(.system(size: 10)).foregroundStyle(.secondary)
            }
        }
        .lineLimit(1)
    }
}
