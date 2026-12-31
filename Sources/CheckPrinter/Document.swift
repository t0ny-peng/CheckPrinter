import AppKit
import CoreText

struct Problem: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

enum Document {
    static let mm = 72.0 / 25.4
    struct Run {
        let slot: Slot
        let line: CTLine
        let ink: CGRect
        let size: Double
        var rect: CGRect { CGRect(x: slot.x, y: slot.y, width: ink.width / mm, height: ink.height / mm) }
    }

    static func fit(_ text: String, in slot: Slot) -> Run? {
        guard !text.isEmpty, text.count <= 500, slot.size.isFinite, (6...48).contains(slot.size),
            text.rangeOfCharacter(from: .controlCharacters) == nil
        else { return nil }
        let mono = slot.field == .date || slot.field == .amount
        var size = slot.size
        while size >= 6 {
            let font = NSFont(name: mono ? "Menlo-Regular" : "Helvetica", size: size) ?? .systemFont(ofSize: size)
            let attr = NSAttributedString(
                string: text, attributes: [.font: font, .foregroundColor: NSColor.black])
            let line = CTLineCreateWithAttributedString(attr)
            let ink = CTLineGetBoundsWithOptions(line, [.useGlyphPathBounds])
            guard !ink.isEmpty, ink.width.isFinite else { return nil }
            if ink.width <= slot.width * mm {
                return Run(slot: slot, line: line, ink: ink, size: size)
            }
            if size <= 6 { break }
            size = max(6, min(size - 0.05, size * slot.width * mm / ink.width))
        }
        return nil
    }

    static func layout(_ check: Check, _ profile: Profile, _ l: Language, proof: Bool = false) throws -> [Run] {
        if let error = profile.issue(l) { throw Problem(error) }
        if proof { return [] }
        guard !check.name.isEmpty else { throw Problem(l("请填写收款人", "Enter a payee")) }
        guard check.money != nil else {
            throw Problem(l("请输入正数金额，最多两位小数", "Enter a positive amount with up to two decimal places"))
        }
        var runs = [Run]()
        for s in profile.slots {
            let value = check.text(s.field)
            if value.isEmpty && s.field == .memo { continue }
            guard let run = fit(value, in: s) else {
                throw Problem(
                    s.field.title(l) + l("无法完整打印，请缩短内容或加宽字段", " does not fit. Shorten it or widen the field."))
            }
            if let other = runs.first(where: { $0.rect.intersects(run.rect) }) {
                throw Problem(
                    other.slot.field.title(l) + l(" 与 ", " and ") + s.field.title(l) + l("重叠", " overlap"))
            }
            guard run.rect.maxY <= profile.height,
                profile.point(run.rect.maxX, run.rect.maxY).y <= profile.pageHeight
            else {
                throw Problem(s.field.title(l) + l("超出纸张范围", " is outside the paper"))
            }
            runs.append(run)
        }
        return runs
    }

    // In a y-up graphics context, the upper left of the visible ink is the
    // anchor. Font ascent and side bearings must not change the calibration.
    static func draw(_ run: Run, in ctx: CGContext, height: Double) {
        ctx.textMatrix = .identity
        ctx.textPosition = CGPoint(x: run.slot.x * mm - run.ink.minX, y: (height - run.slot.y) * mm - run.ink.maxY)
        CTLineDraw(run.line, ctx)
    }
    static func pdf(size: CGSize, language l: Language, draw: (CGContext) -> Void) throws -> Data {
        let data = NSMutableData()
        var box = CGRect(origin: .zero, size: size)
        guard let consumer = CGDataConsumer(data: data),
            let ctx = CGContext(consumer: consumer, mediaBox: &box, nil)
        else {
            throw Problem(l("无法生成 PDF", "Could not create PDF"))
        }
        ctx.beginPDFPage(nil)
        draw(ctx)
        ctx.endPDFPage()
        ctx.closePDF()
        return data as Data
    }

    static func render(_ check: Check, _ p: Profile, _ l: Language, proof: Bool = false) throws -> Data {
        let runs = try layout(check, p, l, proof: proof)
        return try pdf(size: CGSize(width: p.pageWidth * mm, height: p.pageHeight * mm), language: l) { ctx in
            let sx = 100 / p.scaleX
            let sy = 100 / p.scaleY
            ctx.translateBy(x: -p.offsetX * sx * mm, y: (p.pageHeight - (p.height - p.offsetY) * sy) * mm)
            ctx.scaleBy(x: sx, y: sy)
            if proof {
                ctx.setLineWidth(0.15 * mm)
                func line(_ x: Double, _ y: Double, _ u: Double, _ v: Double) {
                    ctx.move(to: CGPoint(x: x * mm, y: (p.height - y) * mm))
                    ctx.addLine(to: CGPoint(x: u * mm, y: (p.height - v) * mm))
                    ctx.strokePath()
                }
                for s in p.slots {
                    line(s.x - 1, s.y, s.x + 1, s.y)
                    line(s.x, s.y - 1, s.x, s.y + 1)
                    let label = Slot(s.field, s.x + 1.5, s.y - 1, max(5, s.width - 1.5), 7)
                    if let a = fit(s.field.rawValue.uppercased(), in: label) { draw(a, in: ctx, height: p.height) }
                }
                let length = min(100, floor(min(p.width, p.pageWidth * p.scaleX / 100) * 0.76))
                let x = (p.width - length) / 2
                let y = p.height * 0.57
                line(x, y, x + length, y)
                for u in [x, x + length] { line(u, y - 1.5, u, y + 1.5) }
                if let a = fit("\(Int(length)) mm", in: Slot(.memo, p.width / 2 - 5, y - 4, 18, 8)) {
                    draw(a, in: ctx, height: p.height)
                }
            } else {
                for run in runs { draw(run, in: ctx, height: p.height) }
            }
        }
    }
}
