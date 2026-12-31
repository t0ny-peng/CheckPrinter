import PDFKit
import XCTest

@testable import CheckPrinter

private actor MockPrinter: PrintService {
    var calls = 0
    let result: JobStatus
    init(_ result: JobStatus) { self.result = result }
    func submit(_ pdf: Data, ticket: Ticket) async throws -> Int {
        calls += 1
        return calls
    }
    func status(_ job: Int) async throws -> JobStatus { result }
}

final class CheckPrinterTests: XCTestCase {
    let sample = Check(payee: "Sample Company", amount: "42.37", memo: "Sample invoice")
    let ticket = Ticket(printer: "Test", profile: .boa, feed: .right)
    func testSpelling() {
        XCTAssertEqual(Money("42.37")?.words, "Forty-two and 37/100")
        XCTAssertEqual(Money("$1,045.9")?.words, "One thousand forty-five and 90/100")
        XCTAssertEqual(Money("0.02")?.words, "Zero and 02/100")
        XCTAssertEqual(Money("1000001")?.words, "One million one and 00/100")
        XCTAssertEqual(Money("18000040")?.words, "Eighteen million forty and 00/100")
        XCTAssertEqual(Money("00005.6")?.number, "5.60")
        for input in ["", "-3", "1.009", "0", "1e3", "1,00", "NaN", "1000000000", "2.0.3"] {
            XCTAssertNil(Money(input), input)
        }
    }
    func testAllAnchors() throws {
        let p = Profile.boa
        let runs = try Document.layout(sample, p, .zh)
        XCTAssertEqual(runs.count, 5)
        for run in runs {
            let position = p.point(run.slot.x, run.slot.y)
            XCTAssertEqual(position.x * 0.8804 + 4.518, run.slot.x, accuracy: 0.001)
            XCTAssertEqual(position.y * 0.87687116 + 1.9793, run.slot.y, accuracy: 0.001)
            XCTAssertLessThan(p.point(run.rect.maxX, run.rect.maxY).x, p.pageWidth - 0.4)
        }
        let check = try XCTUnwrap(Money("999,999,999.99"))
        XCTAssertEqual(check.cents, 99_999_999_999)
    }
    func testVerifiedBOADefaults() {
        let s = Settings()
        XCTAssertEqual(s.all, [.boa])
        XCTAssertTrue(s.active.builtIn)
        XCTAssertEqual(
            s.active.slots,
            [
                Slot(.date, 88.05333, 16.17533, 38, 12),
                Slot(.payee, 21.50533, 26.66933, 95, 15),
                Slot(.amount, 124.46, 27.50067, 13.55, 16),
                Slot(.words, 6.51933, 35.362, 123, 15),
                Slot(.memo, 12.36133, 56.08867, 69, 11.5),
            ])
    }

    func testLegacyPreferences() throws {
        var old = Settings()
        var custom = Profile.blank("Existing")
        custom.slots[0].y = 12.5
        old.saveTemplate(custom)
        old.language = .en
        old.feed = .left
        old.printer = "Local"
        let loaded = try Settings.decode(JSONEncoder().encode(old))
        XCTAssertEqual(loaded.active, custom)
        old.selectedID = "boa-brother-original"
        let migrated = try Settings.decode(JSONEncoder().encode(old))
        XCTAssertEqual(migrated.selectedID, Profile.builtInID)
        XCTAssertEqual(migrated.all, [.boa, custom])
        XCTAssertEqual(migrated.feed, .left)
        XCTAssertEqual(migrated.language, .en)
        XCTAssertEqual(migrated.printer, "Local")
    }

    func testTuneThenRestoreBOA() throws {
        var settings = Settings()
        let custom = Profile.blank("Another bank")
        settings.saveTemplate(custom)
        var draft = settings.builtIn
        for i in draft.slots.indices {
            draft.slots[i].x -= 0.1
            draft.slots[i].y += 0.2
        }
        settings.saveTemplate(draft)
        var loaded = try Settings.decode(JSONEncoder().encode(settings))
        XCTAssertEqual(loaded.active, draft)
        XCTAssertEqual(loaded.all, [draft, custom])
        XCTAssertEqual(loaded.boaPositions?.count, 5)
        XCTAssertEqual(ticket.arguments, Ticket(printer: "Test", profile: loaded.active, feed: .right).arguments)
        let runs = try Document.layout(sample, loaded.active, .zh)
        XCTAssertEqual(runs.map { $0.slot }, draft.slots)
        loaded.saveTemplate(.boa)
        let restored = try Settings.decode(JSONEncoder().encode(loaded))
        XCTAssertNil(restored.boaPositions)
        XCTAssertEqual(restored.active, .boa)
        XCTAssertEqual(restored.profiles, [custom])
    }

    func testRejectOutOfBoundsAndIgnoreNonPositionChanges() {
        var settings = Settings()
        var draft = settings.active
        draft.slots[0].x = -10
        settings.saveTemplate(draft)
        XCTAssertEqual(settings.active, .boa)
        draft = .boa
        draft.slots[0].y += 0.4
        draft.slots[0].size = 11
        draft.pageWidth += 5
        draft.offsetX -= 1
        settings.saveTemplate(draft)
        var expected = Profile.boa
        expected.slots[0].y += 0.4
        XCTAssertEqual(settings.active, expected)
    }

    func testGeometry() throws {
        let p = Profile.boa
        XCTAssertNil(p.issue(.en))
        let date = p.point(88.05333, 16.17533)
        XCTAssertEqual(date.x, 94.883, accuracy: 0.002)
        XCTAssertEqual(date.y, 16.189, accuracy: 0.002)
        XCTAssertTrue(ticket.arguments.contains("media=Custom.216.00x431.28"))
        XCTAssertTrue(ticket.arguments.contains("orientation-requested=5"))
        XCTAssertTrue(ticket.arguments.contains("InputSlot=manual"))
        XCTAssertTrue(ticket.arguments.contains("print-scaling=none"))
        XCTAssertTrue(ticket.arguments.contains("sides=one-sided"))
        let other = Ticket(printer: "Test", profile: .boa, feed: .left)
        XCTAssertTrue(other.arguments.contains("orientation-requested=4"))
        let data = try Document.render(sample, p, .zh)
        let doc = try XCTUnwrap(PDFDocument(data: data))
        XCTAssertEqual(doc.pageCount, 1)
        let box = try XCTUnwrap(doc.page(at: 0)?.bounds(for: .mediaBox))
        XCTAssertEqual(box.width, 431.28, accuracy: 0.002)
        XCTAssertEqual(box.height, 216, accuracy: 0.002)
        XCTAssertTrue(doc.string?.contains("42.37") == true)
        XCTAssertTrue(doc.string?.contains("Sample Company") == true)
        if let folder = ProcessInfo.processInfo.environment["CHECKPRINTER_TEST_OUTPUT"] {
            let dir = URL(fileURLWithPath: folder)
            try data.write(to: dir.appendingPathComponent("sample.pdf"))
            try Document.render(sample, .boa, .zh, proof: true).write(to: dir.appendingPathComponent("proof.pdf"))
        }
    }
    func testProofOmitsAllPaymentFields() throws {
        let pdf = try Document.render(sample, .boa, .zh, proof: true)
        let string = try XCTUnwrap(PDFDocument(data: pdf)?.string)
        XCTAssertTrue(string.contains("100 mm"))
        for field in Field.allCases {
            XCTAssertFalse(string.contains(sample.text(field)), field.rawValue)
        }
        let blank = try Document.render(Check(), .boa, .en, proof: true)
        XCTAssertEqual(PDFDocument(data: blank)?.string, string)
    }
    func testGuardrails() throws {
        var bad = Profile.boa
        bad.slots[0].x = -1
        XCTAssertThrowsError(try Document.render(sample, bad, .en))
        XCTAssertThrowsError(try Document.render(Check(), .boa, .en))
        var c = sample
        c.payee = String(repeating: "X", count: 300)
        XCTAssertThrowsError(try Document.render(c, .boa, .zh))
        c = sample
        c.amount = "12345.67"
        let runs = try Document.layout(c, .boa, .en)
        let amount = try XCTUnwrap(runs.first { $0.slot.field == .amount })
        XCTAssertLessThanOrEqual(amount.rect.width, 13.55)
        XCTAssertGreaterThanOrEqual(amount.size, 6)
        bad = Profile.boa
        bad.slots[1].y = bad.slots[3].y
        XCTAssertThrowsError(try Document.render(sample, bad, .en))
    }
    func testSettings() throws {
        var settings = Settings()
        let p = Profile.boa.duplicate(named: "Example")
        settings.profiles.append(p)
        settings.selectedID = p.id
        let copy = try JSONDecoder().decode(Settings.self, from: JSONEncoder().encode(settings))
        XCTAssertEqual(copy.active, p)
        XCTAssertFalse(copy.active.builtIn)
    }
    func testStatus() {
        XCTAssertEqual(
            JobStatus.parse("job-state (enum) = processing\njob-media-sheets-completed (integer) = 1"), .waiting)
        XCTAssertEqual(
            JobStatus.parse("job-state (enum) = completed\njob-media-sheets-completed (integer) = 1"), .done)
        XCTAssertEqual(
            JobStatus.parse("job-state (enum) = completed\njob-media-sheets-completed (integer) = 0"), .failed)
        XCTAssertEqual(JobStatus.parse("job-state (enum) = canceled"), .failed)
        XCTAssertEqual(JobStatus.parse("Server unavailable"), .unknown)
    }
    @MainActor func testCopyIsIndependent() async {
        let w = Workspace(settings: Settings())
        w.checks = [sample]
        w.add(copy: true)
        XCTAssertNotEqual(w.current.id, sample.id)
        w.checks[1].payee = "Changed"
        XCTAssertEqual(w.checks[0], sample)
        w.add(copy: true)
        XCTAssertEqual(w.current.payee, "Changed")
        w.remove()
        XCTAssertEqual(w.selection, 1)
    }
    @MainActor func testTwoEditorsShareOneCheck() async {
        let w = Workspace(settings: Settings())
        let form = w.currentBinding
        let preview = w.currentBinding
        form.payee.wrappedValue = "Sample Company"
        XCTAssertEqual(preview.wrappedValue.text(.payee), "Sample Company")
        preview.memo.wrappedValue = "Invoice 42"
        XCTAssertEqual(form.memo.wrappedValue, "Invoice 42")
        preview.amount.wrappedValue = "74.6"
        XCTAssertEqual(form.amount.wrappedValue, "74.6")
        XCTAssertEqual(form.wrappedValue.text(.words), "Seventy-four and 60/100")
        form.amount.wrappedValue = "26.05"
        XCTAssertEqual(preview.wrappedValue.text(.amount), "26.05")
        let date = Date(timeIntervalSince1970: 1_800_000_000)
        preview.date.wrappedValue = date
        XCTAssertEqual(form.date.wrappedValue, date)
        XCTAssertEqual(w.pending, [form.wrappedValue])
        XCTAssertNoThrow(try Document.render(w.current, .boa, .en))
    }

    @MainActor func testEditingCannotLeakAcrossSelectionOrIntoPrintedCheck() async {
        let w = Workspace(settings: Settings())
        w.checks = [sample]
        let firstEditor = w.currentBinding
        w.add(copy: true)
        firstEditor.memo.wrappedValue = "Late edit"
        XCTAssertEqual(w.checks[0], sample)
        XCTAssertEqual(w.current.memo, sample.memo)
        let secondEditor = w.currentBinding
        secondEditor.memo.wrappedValue = "New memo"
        XCTAssertEqual(w.current.memo, "New memo")
        w.printed.insert(w.current.id)
        secondEditor.memo.wrappedValue = "Locked"
        XCTAssertEqual(w.current.memo, "New memo")
        w.selection = 0
        XCTAssertEqual(w.current, sample)
    }

    func testPreviewTargetsFollowPaperAndCustomCoordinates() throws {
        var p = Profile.boa
        let original = p.slots[1]
        p.slots[1].x += 2
        p.slots[1].y += 3
        for size in [
            CGSize(width: 540, height: 260), CGSize(width: 760, height: 210), CGSize(width: 620, height: 490),
        ] {
            let g = try XCTUnwrap(PreviewGeometry(profile: p, size: size))
            let a = g.frame(for: original)
            let b = g.frame(for: p.slots[1])
            XCTAssertEqual(b.midX - a.midX, 2 * g.scale, accuracy: 0.001)
            XCTAssertEqual(b.midY - a.midY, 3 * g.scale, accuracy: 0.001)
            for slot in p.slots {
                let hit = g.frame(for: slot)
                XCTAssertTrue(g.paper.contains(hit))
                XCTAssertTrue(g.paper.contains(g.frame(for: slot, editing: true)))
                XCTAssertTrue(
                    hit.contains(CGPoint(x: g.paper.minX + slot.x * g.scale, y: g.paper.minY + slot.y * g.scale)))
            }
        }
    }

    @MainActor func testConfirmEachPage() async {
        let m = MockPrinter(.done)
        var finished = [Int]()
        let batch = Batch(
            printer: ticket.printer, profile: .boa, feed: ticket.feed,
            checks: [sample, sample.copy(), sample.copy()], proof: false)
        let s = PrintSession(batch: batch, lang: .en, service: m) { _, n in finished.append(n) }
        await s.printOne()
        XCTAssertEqual(finished, [1])
        XCTAssertEqual(s.batch.phase, .load)
        await s.printOne()
        XCTAssertEqual(finished, [1, 2])
        XCTAssertEqual(s.batch.index, 2)
        await s.printOne()
        XCTAssertEqual(s.batch.phase, .finished)
        await s.printOne()
        let calls = await m.calls
        XCTAssertEqual(calls, 3)
    }
    @MainActor func testNoDoubleSubmit() async {
        var b = Batch(
            printer: ticket.printer, profile: .boa, feed: ticket.feed, checks: [sample, sample.copy()],
            proof: false)
        XCTAssertTrue(b.begin())
        XCTAssertFalse(b.begin())
        b.phase = .tracking(10)
        b.receive(.waiting)
        XCTAssertFalse(b.begin())
        b.receive(.done)
        b.receive(.done)
        XCTAssertEqual(b.phase, .load)
        XCTAssertEqual(b.index, 1)
    }
    @MainActor func testNoAutomaticRetry() async {
        for result in [JobStatus.failed, .unknown] {
            let m = MockPrinter(result)
            let batch = Batch(
                printer: ticket.printer, profile: .boa, feed: ticket.feed, checks: [sample, sample.copy()],
                proof: false)
            let s = PrintSession(batch: batch, lang: .en, service: m) { _, _ in XCTFail("Unexpected completion") }
            await s.printOne()
            await s.printOne()
            let calls = await m.calls
            XCTAssertEqual(calls, 1)
            XCTAssertEqual(s.batch.index, 0)
        }
    }
}
