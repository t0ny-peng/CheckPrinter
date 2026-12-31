import AppKit
import CoreText

struct Envelope: Equatable {
    var sender = ""
    var recipient = ""
    var fonts = FontSizes()
    var positions = Positions()
    var boxes = [TextBox]()

    struct Positions: Codable, Equatable {
        var sender = Block.sender.bounds.origin
        var recipient = Block.recipient.bounds.origin
    }

    struct TextBox: Identifiable, Equatable {
        let id = UUID()
        var text = ""
        var fontSize: CGFloat = 14
        var frame: CGRect
    }

    struct FontSizes: Codable, Equatable {
        static let range: ClosedRange<CGFloat> = 8...24
        static let step: CGFloat = 0.5
        var sender = Block.sender.defaultSize
        var recipient = Block.recipient.defaultSize
    }

    static let size = CGSize(width: 9.5 * 72, height: 4.125 * 72)

    static let printable = CGRect(origin: .zero, size: size).insetBy(dx: 14, dy: 14)
    static let stamp = CGRect(x: size.width - 89, y: 22, width: 63, height: 52)

    enum Block: Hashable {
        case sender, recipient
        case text(UUID)

        // All frames use PDF points relative to the top left of the envelope.
        var bounds: CGRect {
            switch self {
            case .sender: return CGRect(x: 36, y: 28, width: 310, height: 80)
            case .recipient: return CGRect(x: 255, y: 128, width: 385, height: 114)
            case .text: return CGRect(x: 36, y: 128, width: 178, height: 44)
            }
        }
        var defaultSize: CGFloat { self == .recipient ? 20 : 14 }
        var isText: Bool {
            if case .text = self { return true }
            return false
        }
        func title(_ l: Language) -> String {
            switch self {
            case .sender: return l("寄信人", "Return address")
            case .recipient: return l("收信人", "Recipient")
            case .text: return l("文本框", "Text box")
            }
        }
    }

    func frame(for block: Block) -> CGRect {
        let origin: CGPoint
        switch block {
        case .sender: origin = positions.sender
        case .recipient: origin = positions.recipient
        case .text(let id): return boxes.first { $0.id == id }?.frame ?? block.bounds
        }
        return CGRect(origin: origin, size: block.bounds.size)
    }

    @discardableResult mutating func addBox() -> UUID {
        var box = TextBox(frame: .zero)
        let start = Block.text(box.id).bounds
        let occupied = [frame(for: .sender), frame(for: .recipient), Self.stamp] + boxes.map(\.frame)
        // Prefer empty space, then stagger so another box remains selectable.
        let offset = CGFloat(boxes.count % 6) * 12
        box.frame = start.offsetBy(dx: offset, dy: offset)
        let xs = [start.minX, Self.printable.minX] + occupied.map { $0.maxX + 14 }
        let ys = [start.minY, occupied[0].maxY + 14, 28, Self.printable.minY] + occupied.map { $0.maxY + 14 }
        search: for y in ys where y + start.height <= Self.printable.maxY {
            for x in xs where x + start.width <= Self.printable.maxX {
                let candidate = CGRect(origin: CGPoint(x: x, y: y), size: start.size)
                if !occupied.contains(where: { $0.intersects(candidate.insetBy(dx: -12, dy: -12)) }) {
                    box.frame = candidate
                    break search
                }
            }
        }
        boxes.append(box)
        return box.id
    }

    /// Deleting a different box by hovering must leave the active editor alone.
    mutating func removeBox(_ id: UUID, active: UUID?) -> UUID? {
        guard let index = boxes.firstIndex(where: { $0.id == id }) else { return active }
        let editing = active ?? boxes.last?.id
        boxes.remove(at: index)
        guard editing == id else { return editing }
        return boxes.isEmpty ? nil : boxes[min(index, boxes.count - 1)].id
    }

    // The gesture's translation is cumulative. Keep its original frame and scale fixed.
    mutating func drag(_ block: Block, from start: CGRect, by delta: CGSize, scale: CGFloat, resize: Bool) {
        guard scale.isFinite, scale > 0, delta.width.isFinite, delta.height.isFinite else { return }
        let dx = delta.width / scale
        let dy = delta.height / scale
        let area = Self.printable
        var rect = start
        if resize && block.isText {
            rect.size.width = min(area.maxX - start.minX, max(62, start.width + dx))
            rect.size.height = min(area.maxY - start.minY, max(34, start.height + dy))
        } else {
            rect.origin.x = min(area.maxX - start.width, max(area.minX, start.minX + dx))
            rect.origin.y = min(area.maxY - start.height, max(area.minY, start.minY + dy))
        }
        switch block {
        case .sender: positions.sender = rect.origin
        case .recipient: positions.recipient = rect.origin
        case .text(let id):
            if let index = boxes.firstIndex(where: { $0.id == id }) { boxes[index].frame = rect }
        }
    }

    struct Address {
        let block: Block
        let bounds: CGRect
        let name: String
        let fontSize: CGFloat
        var guideBounds: CGRect { bounds.insetBy(dx: -6, dy: -5) }
        var lineHeight: CGFloat { ceil(fontSize * 1.4) }
        var limit: Int { Int(bounds.height / lineHeight) }
        var lines = [CTLine]()
        var error: String?
        var ink = [CGRect]()

        init(_ text: String, block: Block, bounds: CGRect, fontSize: CGFloat, l: Language, number: Int? = nil) {
            self.bounds = bounds
            name = block.title(l) + (number.map { " \($0)" } ?? "")
            self.block = block
            self.fontSize = FontSizes.range.contains(fontSize) ? fontSize : block.defaultSize
            guard Envelope.printable.contains(bounds), !bounds.isEmpty else {
                error = l("\(name)超出打印范围", "\(name) is outside the printable area.")
                return
            }
            let overflow = l(
                "\(name)超过 \(limit) 行，请缩小字号或精简内容。",
                "\(name) exceeds \(limit) lines. Reduce the font size or shorten the text.")
            guard text.utf8.count <= 8192 else {
                error = overflow
                return
            }
            let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if value.isEmpty {
                if block == .recipient { error = l("请填写收信人地址", "Enter a recipient address") }
                return
            }
            let font = NSFont(name: "Helvetica", size: self.fontSize) ?? NSFont.systemFont(ofSize: self.fontSize)
            for paragraph in value.split(omittingEmptySubsequences: false, whereSeparator: { $0.isNewline }) {
                let row = paragraph.replacingOccurrences(of: "\t", with: " ").trimmingCharacters(in: .whitespaces)
                guard row.rangeOfCharacter(from: .controlCharacters) == nil else {
                    error = l("\(name)含无法打印的字符", "Remove control characters from the \(name) field")
                    return
                }
                let text = NSAttributedString(
                    string: row, attributes: [.font: font, .foregroundColor: NSColor.black])
                let typesetter = CTTypesetterCreateWithAttributedString(text)
                var start = 0
                repeat {
                    guard lines.count < limit else {
                        error = overflow
                        return
                    }
                    let length = CTTypesetterSuggestLineBreak(typesetter, start, bounds.width)
                    let end = start + length
                    // Do not silently break a long building identifier or postal code in two.
                    if length == 0 && start < text.length || Self.splitsToken(row as NSString, at: end) {
                        error = l(
                            "\(name)中有过长的单词，请手动换行。",
                            "A word in the \(name) field is too long. Insert a line break.")
                        return
                    }
                    let line = CTTypesetterCreateLine(typesetter, CFRange(location: start, length: length))
                    let width =
                        CTLineGetTypographicBounds(line, nil, nil, nil) - CTLineGetTrailingWhitespaceWidth(line)
                    guard width <= bounds.width + 0.01 else {
                        error = l("\(name)过宽，请手动换行。", "Insert a line break in the \(name) field.")
                        return
                    }
                    let glyphs = CTLineGetBoundsWithOptions(line, [.useGlyphPathBounds])
                    if !glyphs.isEmpty {
                        let baseline = baseline(lines.count)
                        ink.append(
                            CGRect(
                                x: bounds.minX + glyphs.minX, y: baseline - glyphs.maxY,
                                width: glyphs.width, height: glyphs.height))
                    }
                    lines.append(line)
                    start = end
                } while start < text.length
            }
        }

        private static func splitsToken(_ text: NSString, at i: Int) -> Bool {
            func isLatinOrDigit(_ c: unichar) -> Bool {
                (48...57).contains(c) || (65...90).contains(c) || (97...122).contains(c)
            }
            return i > 0 && i < text.length && isLatinOrDigit(text.character(at: i - 1))
                && isLatinOrDigit(text.character(at: i))
        }

        private func baseline(_ index: Int) -> CGFloat {
            bounds.minY + fontSize + CGFloat(index) * lineHeight
        }

        func draw(in context: CGContext) {
            for (index, line) in lines.enumerated() {
                context.textMatrix = .identity
                context.textPosition = CGPoint(
                    x: bounds.minX, y: Envelope.size.height - baseline(index))
                CTLineDraw(line, context)
            }
        }
    }

    struct Layout {
        let sender: Address
        let recipient: Address
        let boxes: [Address]
        let language: Language
        var all: [Address] { [sender, recipient] + boxes }
        var issue: String? {
            let fields = all
            if let error = fields.lazy.compactMap(\.error).first { return error }
            // From and To may overlap intentionally. Only extra boxes need collision checks.
            for (i, a) in fields.enumerated() where a.block.isText && !a.ink.isEmpty {
                for b in fields.prefix(i) where a.bounds.intersects(b.bounds.insetBy(dx: -3, dy: -3)) {
                    if a.ink.contains(where: { line in b.ink.contains(where: { $0.intersects(line) }) }) {
                        return language(
                            "\(b.name)和\(a.name)文字重叠，请移动其中一个框。",
                            "\(b.name) and \(a.name) overlap. Move one of the boxes.")
                    }
                }
            }
            return nil
        }

        func draw(in context: CGContext) {
            for field in all { field.draw(in: context) }
        }
    }

    func layout(_ l: Language) -> Layout {
        Layout(
            sender: Address(sender, block: .sender, bounds: frame(for: .sender), fontSize: fonts.sender, l: l),
            recipient: Address(
                recipient, block: .recipient, bounds: frame(for: .recipient), fontSize: fonts.recipient, l: l),
            boxes: boxes.enumerated().map { index, box in
                Address(
                    box.text, block: .text(box.id), bounds: box.frame, fontSize: box.fontSize,
                    l: l, number: index + 1)
            }, language: l)
    }

    func render(_ l: Language) throws -> Data {
        let page = layout(l)
        if let issue = page.issue { throw Problem(issue) }
        return try Document.pdf(size: Self.size, language: l, draw: page.draw)
    }
}
