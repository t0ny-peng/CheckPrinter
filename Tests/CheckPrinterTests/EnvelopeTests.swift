import PDFKit
import XCTest

@testable import CheckPrinter

private actor EnvelopePrinter: PrintService {
    private(set) var pages = [Data]()
    func submit(_ pdf: Data, ticket: Ticket) async throws -> Int {
        pages.append(pdf)
        return 23
    }
    func status(_ job: Int) async throws -> JobStatus { .done }
}

final class EnvelopeTests: XCTestCase {
    private let example = Envelope(
        sender: "Sample Sender\r\n101 Example Street\r\nExample City, CA 00000",
        recipient: "Sample Recipient\nAttn: Accounts\n123 Sample Road, Unit 4\nExample Town, NY 00000")

    func testPrintedPageContainsOnlyAddressesAtIntendedLocations() throws {
        let pdf = try XCTUnwrap(PDFDocument(data: example.render(.en)))
        XCTAssertEqual(pdf.pageCount, 1)
        let page = try XCTUnwrap(pdf.page(at: 0))
        XCTAssertEqual(page.bounds(for: .mediaBox), CGRect(x: 0, y: 0, width: 684, height: 297))
        let contents = try XCTUnwrap(page.string)
        for line in (example.sender + "\n" + example.recipient).split(whereSeparator: { $0.isNewline }) {
            XCTAssertTrue(contents.contains(line))
        }
        XCTAssertFalse(contents.contains("Stamp"))
        XCTAssertFalse(contents.contains("Return address"))
        for (name, block) in [("Sample Sender", Envelope.Block.sender), ("Sample Recipient", .recipient)] {
            let position = try XCTUnwrap(pdf.findString(name, withOptions: []).first).bounds(for: page)
            XCTAssertEqual(position.minX, block.bounds.minX, accuracy: 1)
            XCTAssertEqual(297 - position.maxY, block.bounds.minY, accuracy: block.defaultSize * 0.25)
        }
    }

    func testManualLineBreaksAndOptionalSender() throws {
        let page = example.layout(.zh)
        XCTAssertNil(page.issue)
        XCTAssertEqual(page.sender.lines.count, 3)
        XCTAssertEqual(page.recipient.lines.count, 4)
        let onlyRecipient = Envelope(recipient: "  First\r\n\r\nThird\n ")
        XCTAssertEqual(onlyRecipient.layout(.en).recipient.lines.count, 3)
        XCTAssertNoThrow(try onlyRecipient.render(.zh))
        XCTAssertThrowsError(try Envelope(sender: "Example", recipient: "  \n\t ").render(.en))
    }

    func testAutomaticWrapFitsBoundsAndRetainsText() throws {
        let street = "123 North Example Avenue Business Park Building Twenty Third Floor Suite 1234"
        let envelope = Envelope(sender: String(repeating: "示例地址", count: 14), recipient: street)
        let page = envelope.layout(.en)
        XCTAssertNil(page.issue)
        for address in [page.sender, page.recipient] {
            XCTAssertGreaterThan(address.lines.count, 1)
            for line in address.lines {
                let width =
                    CTLineGetTypographicBounds(line, nil, nil, nil) - CTLineGetTrailingWhitespaceWidth(line)
                XCTAssertLessThanOrEqual(width, address.block.bounds.width)
            }
        }
        let pdf = try XCTUnwrap(PDFDocument(data: envelope.render(.en))?.string)
        XCTAssertTrue(pdf.filter { !$0.isWhitespace }.contains(street.filter { !$0.isWhitespace }))
    }

    func testOverflowAndControlCharactersBlockPrinting() {
        var address = Envelope(sender: "1\n2\n3\n4\n5", recipient: "1\n2\n3\n4\n5\n6")
        address.fonts = .init(sender: 10.5, recipient: 13)
        XCTAssertNoThrow(try address.render(.en))
        address.sender += "\n6"
        XCTAssertThrowsError(try address.render(.en))
        address.sender = ""
        address.recipient += "\n7"
        XCTAssertThrowsError(try address.render(.en))
        address.recipient = String(repeating: "W", count: 100)
        XCTAssertThrowsError(try address.render(.en))
        address.recipient = "Road\u{0}Unit"
        XCTAssertThrowsError(try address.render(.en))
    }

    func testFontSizesChangeIndependentlyInPDF() throws {
        func width(_ item: Envelope, _ text: String) throws -> CGFloat {
            let pdf = try XCTUnwrap(PDFDocument(data: item.render(.en)))
            let match = try XCTUnwrap(pdf.findString(text, withOptions: []).first)
            return match.bounds(for: try XCTUnwrap(pdf.page(at: 0))).width
        }
        var item = example
        let originalSender = try width(item, "Sample Sender")
        let originalRecipient = try width(item, "Sample Recipient")
        item.fonts.sender = 15
        XCTAssertGreaterThan(try width(item, "Sample Sender"), originalSender)
        XCTAssertEqual(try width(item, "Sample Recipient"), originalRecipient, accuracy: 0.01)
        item.fonts.recipient = 10
        item.fonts.sender = Envelope.Block.sender.defaultSize
        XCTAssertEqual(try width(item, "Sample Sender"), originalSender, accuracy: 0.01)
        XCTAssertLessThan(try width(item, "Sample Recipient"), originalRecipient)
    }

    func testFontSizingReflowsTextAndPreventsOverflow() throws {
        var item = Envelope(recipient: "101 Example Street North Building A Suite 305")
        item.fonts.recipient = 8
        XCTAssertEqual(item.layout(.en).recipient.lines.count, 1)
        item.fonts.recipient = 24
        let page = item.layout(.en)
        XCTAssertGreaterThan(page.recipient.lines.count, 1)
        XCTAssertEqual(page.recipient.limit, 3)
        XCTAssertEqual(page.sender.limit, 4)
        XCTAssertNoThrow(try item.render(.en))
        item.recipient = "One\nTwo\nThree\nFour"
        XCTAssertThrowsError(try item.render(.en))
        item.fonts.recipient = Envelope.Block.recipient.defaultSize
        XCTAssertNoThrow(try item.render(.en))
        XCTAssertEqual(item.layout(.en).recipient.limit, 4)
    }

    @MainActor func testFontPreferencesLoadWithoutAddressOrCheckChanges() async throws {
        var settings = Settings()
        let legacy = try Settings.decode(JSONEncoder().encode(settings))
        XCTAssertEqual(Workspace(settings: legacy).envelope.fonts, .init())
        let fonts = Envelope.FontSizes(sender: 11, recipient: 15.5)
        settings.envelopeFonts = fonts
        let w = Workspace(settings: try Settings.decode(JSONEncoder().encode(settings)))
        XCTAssertEqual(w.envelope.fonts, fonts)
        w.envelope.sender = example.sender
        w.envelope.recipient = example.recipient
        let data = try JSONEncoder().encode(w.settings)
        XCTAssertFalse(String(decoding: data, as: UTF8.self).contains("Sample"))
        let restored = Workspace(settings: try Settings.decode(data))
        XCTAssertEqual(restored.envelope, Envelope(fonts: fonts))
        XCTAssertEqual(restored.settings.active, .boa)
    }

    func testNewDefaultsAndAddressPositionsInPDF() throws {
        var item = example
        XCTAssertEqual(item.fonts.sender, 14)
        XCTAssertEqual(item.fonts.recipient, 20)
        func position(_ name: String) throws -> CGPoint {
            let pdf = try XCTUnwrap(PDFDocument(data: item.render(.en)))
            let page = try XCTUnwrap(pdf.page(at: 0))
            return try XCTUnwrap(pdf.findString(name, withOptions: []).first).bounds(for: page).origin
        }
        for (block, name) in [(Envelope.Block.sender, "Sample Sender"), (.recipient, "Sample Recipient")] {
            let before = try position(name)
            let origin = item.frame(for: block)
            for scale in [0.6, 1.0, 2.0] {
                item.drag(
                    block, from: origin, by: CGSize(width: -12 * scale, height: 8 * scale), scale: scale,
                    resize: false)
                let after = try position(name)
                XCTAssertEqual(after.x, before.x - 12, accuracy: 0.01)
                XCTAssertEqual(after.y, before.y - 8, accuracy: 0.01)
            }
        }
    }

    func testTextBoxesAreIndependentAndPrintOnlyContent() throws {
        var item = example
        let first = item.addBox()
        let second = item.addBox()
        item.addBox()
        XCTAssertNotEqual(first, second)
        XCTAssertFalse(item.boxes[0].frame.intersects(item.boxes[1].frame))
        item.boxes[0].text = "Priority\nMail"
        item.boxes[1].text = "Private"
        item.boxes[1].fontSize = 22
        let copy = Batch(printer: "Test", envelope: item)
        item.boxes.removeFirst()
        XCTAssertEqual(item.boxes.first?.id, second)
        XCTAssertEqual(item.layout(.en).boxes[0].fontSize, 22)
        let page = try XCTUnwrap(PDFDocument(data: copy.render(.en))?.string)
        for line in ["Priority", "Mail", "Private", "Sample Recipient"] { XCTAssertTrue(page.contains(line)) }
        XCTAssertFalse(page.contains("Text box"))
        XCTAssertFalse(try XCTUnwrap(PDFDocument(data: item.render(.en))?.string).contains("Priority"))
    }

    func testNewBoxFindsFreeSpaceAfterMovingAddresses() {
        var item = example
        item.positions.sender = CGPoint(x: 52, y: 42)
        item.positions.recipient = CGPoint(x: 285, y: 124)
        item.addBox()
        item.addBox()
        item.addBox()
        let frames = item.layout(.en).all.map(\.bounds) + [Envelope.stamp]
        for (index, frame) in frames.enumerated() {
            XCTAssertTrue(Envelope.printable.contains(frame))
            XCTAssertFalse(frames.prefix(index).contains { $0.intersects(frame) })
        }
    }

    func testBoxResizeMovementAndPrintBoundaries() throws {
        var item = example
        let block = Envelope.Block.text(item.addBox())
        let start = item.frame(for: block)
        item.boxes[0].text = "Line one\nLine two\nLine three"
        XCTAssertThrowsError(try item.render(.en))
        item.drag(block, from: start, by: CGSize(width: 10, height: 15), scale: 0.5, resize: true)
        let larger = item.frame(for: block)
        XCTAssertEqual(larger.origin, start.origin)
        XCTAssertEqual(larger.width, start.width + 20)
        XCTAssertEqual(larger.height, start.height + 30)
        XCTAssertNoThrow(try item.render(.en))
        for field in [block, .sender, .recipient] {
            for distance in [-2000.0, 2000] {
                item.drag(
                    field, from: item.frame(for: field), by: CGSize(width: distance, height: distance), scale: 1,
                    resize: false)
                XCTAssertTrue(Envelope.printable.contains(item.frame(for: field)))
            }
        }
        item.drag(block, from: item.frame(for: block), by: CGSize(width: 999, height: 999), scale: 1, resize: true)
        XCTAssertTrue(Envelope.printable.contains(item.frame(for: block)))
    }

    @MainActor func testFromAndToMayOverlapInPreviewExportAndPrint() async throws {
        var item = Envelope(sender: "From", recipient: "To")
        item.positions.recipient = item.positions.sender
        let layout = item.layout(.en)
        XCTAssertTrue(try XCTUnwrap(layout.sender.ink.first).intersects(XCTUnwrap(layout.recipient.ink.first)))
        XCTAssertNil(layout.issue)
        XCTAssertNoThrow(try item.render(.zh))
        let w = Workspace(settings: Settings())
        w.printers = [w.settings.printer]
        w.envelope = item
        w.startEnvelope()
        let batch = try XCTUnwrap(w.session?.batch)
        XCTAssertNoThrow(try batch.render(.en))
        item.addBox()
        item.boxes[0].frame.origin = item.positions.sender
        item.boxes[0].text = "Extra"
        XCTAssertThrowsError(try item.render(.en))
    }

    func testDeleteTargetIsLocalToTopLeftAtDifferentZoomLevels() throws {
        var item = example
        let id = item.addBox()
        let page = item.layout(.en)
        for size in [CGSize(width: 540, height: 340), CGSize(width: 1380, height: 620)] {
            let geometry = try XCTUnwrap(PreviewGeometry(source: Envelope.size, size: size))
            let rect = geometry.screenRect(page.boxes[0].guideBounds)
            func target(_ point: CGPoint) -> UUID? {
                geometry.deleteTarget(at: point, boxes: page.all, selected: nil)
            }
            XCTAssertEqual(target(rect.origin), id)
            XCTAssertEqual(target(CGPoint(x: rect.minX + 9, y: rect.minY - 8)), id)
            XCTAssertNil(target(CGPoint(x: rect.minX + 20, y: rect.minY)))
            XCTAssertNil(target(CGPoint(x: rect.midX, y: rect.midY)))
            XCTAssertNil(target(CGPoint(x: rect.maxX, y: rect.maxY)))
            XCTAssertNil(target(geometry.screenRect(page.sender.guideBounds).origin))
            XCTAssertNil(target(geometry.screenRect(page.recipient.guideBounds).origin))
        }
    }

    func testDeleteOnlyTargetAndKeepOtherEditor() throws {
        var item = example
        let first = item.addBox()
        let second = item.addBox()
        let third = item.addBox()
        item.boxes[1].text = "Keep me"
        item.boxes[1].frame.origin = item.boxes[0].frame.origin
        let page = item.layout(.en)
        let geometry = try XCTUnwrap(PreviewGeometry(source: Envelope.size, size: Envelope.size))
        let corner = page.boxes[0].guideBounds.origin
        XCTAssertEqual(geometry.deleteTarget(at: corner, boxes: page.boxes, selected: .text(second)), second)
        XCTAssertEqual(item.removeBox(first, active: second), second)
        XCTAssertEqual(item.boxes.first?.text, "Keep me")
        XCTAssertEqual(item.removeBox(first, active: second), second)
        XCTAssertEqual(item.removeBox(second, active: second), third)
        XCTAssertNil(item.removeBox(third, active: third))
        XCTAssertEqual(item, example)
    }

    func testOverlappingInkBlocksPrintingButEmptyBoxesDoNot() {
        var item = example
        item.addBox()
        item.boxes[0].frame.origin = item.positions.sender
        XCTAssertNoThrow(try item.render(.en))
        item.boxes[0].text = "Overlapping"
        XCTAssertThrowsError(try item.render(.en))
        item.boxes[0].frame.origin = CGPoint(x: -1, y: 88)
        XCTAssertThrowsError(try item.render(.en))
    }

    @MainActor func testPositionPreferencesOmitExtraText() async throws {
        var settings = Settings()
        var positions = Envelope.Positions()
        positions.recipient.x -= 15
        settings.envelopePositions = positions
        let w = Workspace(settings: settings)
        w.envelope.addBox()
        w.envelope.boxes[0].text = "Private text"
        let data = try JSONEncoder().encode(w.settings)
        XCTAssertFalse(String(decoding: data, as: UTF8.self).contains("Private text"))
        let restored = Workspace(settings: try Settings.decode(data))
        XCTAssertEqual(restored.envelope.positions, positions)
        XCTAssertTrue(restored.envelope.boxes.isEmpty)
    }

    func testEnvelopeJobUsesDriverStockAndFixedFeed() {
        let ticket = Batch(printer: "Test", envelope: example).ticket
        XCTAssertEqual(ticket.feed, .right)
        let args = ticket.arguments
        for option in [
            "media=Env10", "MediaType=envelope", "InputSlot=manual", "sides=one-sided",
            "orientation-requested=5", "print-scaling=none", "Duplex=None",
        ] {
            XCTAssertTrue(args.contains(option), option)
        }
        XCTAssertFalse(args.joined().contains("Sample"))
        XCTAssertFalse(args.joined().contains("Custom."))
        XCTAssertEqual(args.last, "-")
    }

    @MainActor func testEnvelopeSessionIsIndependentFromChecks() async throws {
        var settings = Settings()
        settings.feed = .left
        let w = Workspace(settings: settings)
        w.printers = [settings.printer]
        w.startEnvelope()
        XCTAssertNil(w.session)
        w.envelope = example
        w.startEnvelope()
        let session = try XCTUnwrap(w.session)
        w.envelope.recipient = "Changed"
        XCTAssertEqual(session.batch.envelope, example)
        XCTAssertEqual(session.batch.ticket.feed, .right)
        XCTAssertEqual(w.settings.feed, .left)
        XCTAssertNil(session.batch.currentCheck)
        XCTAssertEqual(session.batch.phase, .load)
        session.onFinish(nil, 23)
        XCTAssertTrue(w.printed.isEmpty)
        XCTAssertEqual(w.pending, [w.current])
    }

    @MainActor func testConfirmedEnvelopeSubmitsOnce() async throws {
        let printer = EnvelopePrinter()
        var completed = [Int]()
        let session = PrintSession(batch: Batch(printer: "Test", envelope: example), lang: .en, service: printer) {
            check, id in
            XCTAssertNil(check)
            completed.append(id)
        }
        await session.printOne()
        await session.printOne()
        XCTAssertEqual(session.batch.phase, .finished)
        XCTAssertEqual(completed, [23])
        let pages = await printer.pages
        XCTAssertEqual(pages.count, 1)
        let data = try XCTUnwrap(pages.first)
        XCTAssertTrue(PDFDocument(data: data)?.string?.contains("Sample Recipient") == true)
    }
}
