import SwiftUI

extension Color {
    static let chrome = Color(red: 0.925, green: 0.928, blue: 0.918)
    static let edge = Color(red: 0.61, green: 0.64, blue: 0.67)
    static let ink = Color(red: 0.08, green: 0.16, blue: 0.27)
    static let muted = Color(red: 0.24, green: 0.28, blue: 0.33)
    static let navy = Color(red: 0.08, green: 0.25, blue: 0.48)
    static let aqua = Color(red: 0.02, green: 0.42, blue: 0.20)
    static let signal = Color(red: 0.72, green: 0.10, blue: 0.06)
    static let stripe = Color(red: 0.88, green: 0.91, blue: 0.95)
    static let cobalt = Color(red: 0.03, green: 0.26, blue: 0.72)
}

extension View {
    func box(_ color: Color = .white) -> some View {
        background(color).overlay(Rectangle().strokeBorder(Color.edge))
    }
    func bar(_ height: CGFloat = 35) -> some View {
        padding(.horizontal, 9).frame(maxWidth: .infinity).frame(height: height)
            .background(LinearGradient(colors: [.white, Color.chrome], startPoint: .top, endPoint: .bottom))
            .overlay(alignment: .bottom) { Color.edge.frame(height: 1) }
    }
    func panelHeading() -> some View {
        font(.system(size: 12, weight: .semibold)).foregroundStyle(Color.navy)
            .padding(.horizontal, 10).frame(maxWidth: .infinity, alignment: .leading).frame(height: 29)
            .background(Color.stripe)
            .overlay(alignment: .bottom) { Color.edge.frame(height: 1) }
    }
}

struct Classic: ButtonStyle {
    var selected = false
    var primary = false
    var tall = false
    @Environment(\.isEnabled) var enabled
    func makeBody(configuration c: Configuration) -> some View {
        let on = selected || c.isPressed
        let palette: [Color] =
            primary ? [Color.navy, Color.ink] : (on ? [.edge.opacity(0.35), .stripe] : [.white, .chrome])
        return c.label.padding(.horizontal, 9).frame(height: tall ? 31 : 24)
            .foregroundStyle(primary ? .white : on ? Color.navy : Color.ink)
            .background(LinearGradient(colors: palette, startPoint: .top, endPoint: .bottom))
            .overlay(Rectangle().strokeBorder(on || primary ? Color.navy : Color.edge))
            .contentShape(Rectangle()).brightness(c.isPressed ? -0.1 : 0).opacity(enabled ? 1 : 0.46)
    }
}

struct FeedDrawing: View {
    let side: Feed
    var envelope = false
    var body: some View {
        Canvas { context, size in
            let scale = min(size.width / 154, size.height / 100)
            context.translateBy(x: (size.width - 134 * scale) / 2, y: (size.height - 100 * scale) / 2)
            context.scaleBy(x: scale, y: scale)
            func poly(_ pts: [CGPoint], _ color: Color, _ width: Double = 1.5, fill: Color? = nil) {
                var path = Path()
                path.addLines(pts)
                if let fill {
                    path.closeSubpath()
                    context.fill(path, with: .color(fill))
                }
                context.stroke(
                    path, with: .color(color),
                    style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
            }
            // Isometric feed slot and a foreshortened check sliding under the lip.
            func p(_ x: Double, _ y: Double) -> CGPoint {
                CGPoint(x: 52 + x - 0.66 * y, y: 28 + 0.24 * x + 0.59 * y)
            }
            poly(
                [.init(x: 36, y: 21), .init(x: 59, y: 5), .init(x: 140, y: 24), .init(x: 117, y: 40)], .navy,
                fill: .white)
            poly(
                [.init(x: 117, y: 40), .init(x: 140, y: 24), .init(x: 140, y: 41), .init(x: 117, y: 57)], .navy,
                fill: .stripe)
            poly(
                [.init(x: 36, y: 21), .init(x: 117, y: 40), .init(x: 117, y: 57), .init(x: 36, y: 38)], .navy,
                fill: .chrome)
            poly([p(-7, 2), p(61, 2)], .ink, 4)
            poly([p(0, 2), p(54, 2), p(54, 88), p(0, 88)], .navy, fill: .white)
            func sheet(_ x: Double, _ y: Double) -> CGPoint {
                side == .right ? p(x, y) : p(54 - x, 90 - y)
            }
            if envelope {
                // With the top edge on the right, the stamp is nearest the user.
                for x in [45.0, 41, 37] { poly([sheet(x, 8), sheet(x, 24)], .navy, 1.6) }
                for x in [26.0, 22, 18] { poly([sheet(x, 35), sheet(x, 65)], .ink, 1.8) }
                poly([sheet(38, 68), sheet(48, 68), sheet(48, 80), sheet(38, 80)], .cobalt, 1.4, fill: .stripe)
            } else {
                for x in [19.0, 26, 33] { poly([sheet(x, 10), sheet(x, 72)], .edge, 1) }
                for y in stride(from: 10.0, through: 77.0, by: 6) {
                    poly([sheet(5, y), sheet(5, y + 2)], .ink, 2.4)
                }
                poly([sheet(45, 55), sheet(45, 77)], .navy, 2)
            }
            poly([sheet(53, 3), sheet(53, 87)], .cobalt, 4)
            poly([p(71, 59), p(71, 26)], .aqua, 3)
            poly([p(64, 35), p(71, 24), p(78, 35)], .aqua, 3)
        }
    }
}

struct FeedSelector: View {
    @Binding var feed: Feed
    let l: Language
    var body: some View {
        HStack(spacing: 6) {
            ForEach(Feed.allCases, id: \.self) { side in
                let on = side == feed
                Button {
                    feed = side
                } label: {
                    VStack(spacing: 4) {
                        FeedDrawing(side: side).frame(height: 63)
                        Label(side.title(l), systemImage: on ? "checkmark.circle.fill" : "circle")
                            .font(.system(size: 12, weight: .semibold))
                    }.padding(.vertical, 7).frame(maxWidth: .infinity)
                        .foregroundStyle(on ? Color.cobalt : .muted)
                        .background(on ? Color.stripe.opacity(0.55) : .white)
                        .overlay(Rectangle().strokeBorder(on ? Color.cobalt : .edge, lineWidth: on ? 1.6 : 1))
                        .contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityLabel(side.title(l))
            }
        }
    }
}

struct CheckPreview: View {
    let check: Check
    let profile: Profile
    let l: Language
    var guides = true
    var editing = false
    var highlight: Field?
    var hiddenField: Field?
    var body: some View {
        Canvas { c, size in
            let w = profile.width
            let h = profile.height
            guard let geometry = PreviewGeometry(profile: profile, size: size) else { return }
            let k = geometry.scale
            c.translateBy(x: geometry.paper.minX, y: geometry.paper.minY)
            c.scaleBy(x: k, y: k)
            let bg = Path(CGRect(x: 0, y: 0, width: w, height: h))
            c.fill(bg, with: .color(.white))
            c.stroke(bg, with: .color(.edge), lineWidth: 1 / k)
            c.clip(to: bg)
            func stroke(_ x: Double, _ y: Double, _ end: Double, color: Color = .edge) {
                var path = Path()
                path.move(to: CGPoint(x: x, y: y))
                path.addLine(to: CGPoint(x: end, y: y))
                c.stroke(path, with: .color(color), lineWidth: 0.65 / k)
            }
            func caption(_ text: String, _ x: Double, _ y: Double, _ pt: Double = 2.15, color: Color = .navy) {
                c.draw(
                    Text(verbatim: text).font(.system(size: pt, weight: .medium)).foregroundColor(color),
                    at: CGPoint(x: x, y: y), anchor: .topLeading)
            }
            if guides {
                if editing {
                    for i in stride(from: 0, through: Int(w), by: 5) {
                        let x = Double(i)
                        c.fill(
                            Path(CGRect(x: x, y: 0, width: 0.1, height: i % 10 == 0 ? 2 : 1)), with: .color(.edge))
                        if i % 20 == 0 { caption("\(i)", x + 0.5, 0.6, 1.8) }
                    }
                    for i in stride(from: 5, through: Int(h), by: 5) { stroke(0, Double(i), i % 10 == 0 ? 2 : 1) }
                } else {
                    caption("USD", w - 12, 3, 2.8)
                    for (i, len) in [37.0, 27, 32].enumerated() {
                        stroke(6, 5 + Double(i) * 2.1, min(len, w * 0.45), color: .edge.opacity(0.5))
                    }
                }
            }
            for s in profile.slots {
                guard s.x >= 0, s.x < w, s.y >= 0, s.y < h, s.width > 0, s.width < 601, (6...48).contains(s.size)
                else { continue }
                let value = check.text(s.field)
                let run = Document.fit(value, in: s)
                let high = s.size / Document.mm
                if guides {
                    if editing {
                        let rect = Path(CGRect(x: s.x, y: s.y, width: s.width, height: high))
                        c.fill(
                            rect, with: .color(s.field == highlight ? .cobalt.opacity(0.14) : .stripe.opacity(0.5))
                        )
                        c.stroke(rect, with: .color(s.field == highlight ? .cobalt : .edge), lineWidth: 1 / k)
                    } else {
                        stroke(s.x, s.y + high, s.x + s.width)
                        if s.field == .amount { caption("$", max(0, s.x - 4), s.y, 3.8) }
                        if s.field == .payee && s.x >= 19 {
                            caption("PAY TO THE", 3, s.y)
                            caption("ORDER OF", 3, s.y + 2.2)
                        }
                        if s.field == .date { caption("DATE", s.x, s.y - 3.3) }
                        if s.field == .memo && s.x >= 10 { caption("FOR", 3, s.y + 1) }
                        if s.field == .words && s.x + s.width + 14 < w {
                            caption("DOLLARS", s.x + s.width + 1, s.y + 1)
                        }
                    }
                    if value.isEmpty && hiddenField != s.field {
                        caption(s.field.title(l), s.x + 0.4, s.y + 0.3, 2.6, color: .edge)
                    }
                }
                if hiddenField == s.field { continue }
                if let run {
                    c.withCGContext { ctx in
                        ctx.saveGState()
                        ctx.translateBy(x: 0, y: h)
                        ctx.scaleBy(x: 1 / Document.mm, y: -1 / Document.mm)
                        Document.draw(run, in: ctx, height: h)
                        ctx.restoreGState()
                    }
                } else if !value.isEmpty {
                    caption(l("内容过长", "Too long"), s.x, s.y, 2.5, color: .signal)
                }
            }
        }
    }
}
