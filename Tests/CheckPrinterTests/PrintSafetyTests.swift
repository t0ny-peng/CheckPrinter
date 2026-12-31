import XCTest

@testable import CheckPrinter

private actor InterruptedPrinter: PrintService {
    private(set) var submissions = 0
    private(set) var queries = [Int]()
    let acceptsJob: Bool

    init(acceptsJob: Bool = true) { self.acceptsJob = acceptsJob }

    func submit(_ pdf: Data, ticket: Ticket) async throws -> Int {
        submissions += 1
        guard acceptsJob else { throw Problem("Lost job ID") }
        return 71
    }

    func status(_ job: Int) async throws -> JobStatus {
        queries.append(job)
        return queries.count == 1 ? .unknown : .done
    }
}

final class PrintSafetyTests: XCTestCase {
    private let check = Check(payee: "Example Shop", amount: "123.45")
    private var batch: Batch {
        Batch(
            printer: "Test", profile: .boa, feed: .right, checks: [check, check.copy()],
            proof: false)
    }

    func testCurrencyBoundaries() throws {
        for (input, number, words) in [
            (" $0.01 ", "0.01", "Zero and 01/100"),
            ("100.", "100.00", "One hundred and 00/100"),
            ("1,010,019.8", "1010019.80", "One million ten thousand nineteen and 80/100"),
            (
                "999,999,999.99", "999999999.99",
                "Nine hundred ninety-nine million nine hundred ninety-nine thousand nine hundred ninety-nine and 99/100"
            ),
        ] {
            let money = try XCTUnwrap(Money(input))
            XCTAssertEqual(money.number, number)
            XCTAssertEqual(money.words, words)
            XCTAssertEqual(Money(money.number), money)
        }
        for invalid in ["$0.00", "1,000,000,000.00", "$1,23.45", "1 000", "99.999", "1\n2", "12/34"] {
            XCTAssertNil(Money(invalid), invalid)
        }
    }

    func testLeapDayUsesLocalCalendarDateAndUSFormat() throws {
        let calendar = Calendar(identifier: .gregorian)
        let date = try XCTUnwrap(calendar.date(from: DateComponents(year: 2028, month: 2, day: 29, hour: 12)))
        XCTAssertEqual(Check(date: date).text(.date), "02/29/2028")
        let next = try XCTUnwrap(calendar.date(byAdding: .day, value: 1, to: date))
        XCTAssertEqual(Check(date: next).text(.date), "03/01/2028")
    }

    func testBlankMemoAndControlCharacters() throws {
        var item = check
        item.memo = "   "
        let runs = try Document.layout(item, .boa, .en)
        XCTAssertEqual(runs.map { $0.slot.field }, [.date, .payee, .amount, .words])
        item.memo = "line 1\nline 2"
        XCTAssertThrowsError(try Document.render(item, .boa, .en))
        item.memo = ""
        item.payee = "name\tother"
        XCTAssertThrowsError(try Document.render(item, .boa, .en))
    }

    func testJobCompletionWithErrorsOrUnexpectedSheetCount() {
        let done = "job-state (enum) = completed\n"
        XCTAssertEqual(JobStatus.parse(done + "job-state-reasons (keyword) = job-completed-with-errors"), .failed)
        XCTAssertEqual(JobStatus.parse(done + "job-media-sheets-completed (integer) = 2"), .failed)
        XCTAssertEqual(JobStatus.parse("job-state (enum) = aborted"), .failed)
        XCTAssertEqual(JobStatus.parse("job-state (enum) = pending-held"), .waiting)
    }

    @MainActor func testInvalidLaterCheckBlocksEntireBatch() async {
        let w = Workspace(settings: Settings())
        w.printers = [w.settings.printer]
        w.checks = [check, Check(payee: "Second", amount: "10.005"), check.copy()]
        w.start(all: true)
        XCTAssertNil(w.session)
        XCTAssertEqual(w.selection, 1)
        XCTAssertNotNil(w.notice)
        XCTAssertTrue(w.printed.isEmpty)
    }

    @MainActor func testPrintedChecksSkippedAndBatchFrozenWhileConfirming() async throws {
        let w = Workspace(settings: Settings())
        w.printers = [w.settings.printer]
        w.checks = [check, check.copy(), check.copy()]
        w.printed.insert(check.id)
        w.start()
        XCTAssertNil(w.session)
        w.selection = 1
        let editor = w.currentBinding
        w.start(all: true)
        let session = try XCTUnwrap(w.session)
        editor.amount.wrappedValue = "20"
        w.start()
        XCTAssertTrue(w.session === session)
        XCTAssertEqual(w.current.amount, check.amount)
        guard case .checks(let list, _, _) = session.batch.content else { return XCTFail("Expected checks") }
        XCTAssertEqual(list, Array(w.checks.dropFirst()))
        XCTAssertEqual(session.batch.phase, .load)
    }

    @MainActor func testUnavailablePrinterBlocksSession() async {
        let w = Workspace(settings: Settings())
        w.checks = [check]
        w.start()
        XCTAssertNil(w.session)
        XCTAssertNotNil(w.notice)
    }

    @MainActor func testPreSubmissionRenderFailureDoesNotSuggestAQueuedJob() async {
        let printer = InterruptedPrinter()
        let session = PrintSession(
            batch: Batch(printer: "Test", envelope: Envelope()), lang: .en, service: printer
        ) {
            _, _ in XCTFail("Unexpected completion")
        }
        await session.printOne()
        guard case .notSubmitted = session.batch.phase else { return XCTFail("No job reached the printer") }
        let submissions = await printer.submissions
        XCTAssertEqual(submissions, 0)
    }

    @MainActor func testBlankCalibrationStillPreflightsTheProfile() async throws {
        let w = Workspace(settings: Settings())
        w.printers = [w.settings.printer]
        w.start(proof: true)
        let session = try XCTUnwrap(w.session)
        XCTAssertNoThrow(try session.batch.render(.en))
        var invalid = Profile.boa
        invalid.slots[0].x = -1
        XCTAssertThrowsError(try Document.layout(Check(), invalid, .en, proof: true))
    }

    @MainActor func testLostJobIDDoesNotResubmitOrAdvance() async {
        let printer = InterruptedPrinter(acceptsJob: false)
        let session = PrintSession(batch: batch, lang: .en, service: printer) { _, _ in
            XCTFail("Unexpected completion")
        }
        await session.printOne()
        guard case .uncertain(nil, _) = session.batch.phase else { return XCTFail("Missing uncertainty warning") }
        await session.printOne()
        await session.track(71)
        let submissions = await printer.submissions
        let queries = await printer.queries
        XCTAssertEqual(submissions, 1)
        XCTAssertTrue(queries.isEmpty)
        XCTAssertEqual(session.batch.index, 0)
    }

    @MainActor func testRecheckOnlyMatchingJobAndIgnoreStaleCompletion() async {
        let printer = InterruptedPrinter()
        var completed = [UUID]()
        let session = PrintSession(batch: batch, lang: .en, service: printer) { item, id in
            XCTAssertEqual(id, 71)
            if let item { completed.append(item.id) }
        }
        await session.printOne()
        XCTAssertEqual(session.batch.phase, .uncertain(71, ""))
        await session.track(72)
        XCTAssertTrue(completed.isEmpty)
        await session.track(71)
        await session.track(71)
        let submissions = await printer.submissions
        let queries = await printer.queries
        XCTAssertEqual(submissions, 1)
        XCTAssertEqual(queries, [71, 71])
        XCTAssertEqual(completed, [check.id])
        XCTAssertEqual(session.batch.index, 1)
        XCTAssertEqual(session.batch.phase, .load)
    }
}
