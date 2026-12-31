import SwiftUI
import UniformTypeIdentifiers

@MainActor final class Workspace: ObservableObject {
    @Published var settings: Settings { didSet { settings.save() } }

    init(settings: Settings = Settings.load()) {
        self.settings = settings
        self.envelope = Envelope(
            fonts: settings.envelopeFonts ?? .init(), positions: settings.envelopePositions ?? .init())
    }

    @Published var envelope: Envelope {
        didSet {
            if envelope.fonts != oldValue.fonts { settings.envelopeFonts = envelope.fonts }
        }
    }
    @Published var checks = [Check()]
    @Published var selection = 0
    @Published var printed = Set<UUID>()
    @Published var printers = [String]()
    @Published var printerMessage = ""
    @Published var session: PrintSession?
    @Published var notice: String?
    @Published var status = ""
    var lang: Language { settings.language }
    var current: Check { checks[selection] }
    var pending: [Check] { checks.filter { !printed.contains($0.id) } }

    // Both editors target the same row. A late change from a dismissed field
    // must never be applied to a different check, or to a completed item.
    var currentBinding: Binding<Check> {
        let row = current
        return Binding(
            get: { self.current.id == row.id ? self.current : row },
            set: { value in
                guard self.current.id == row.id, value.id == row.id,
                    !self.printed.contains(row.id), self.session == nil
                else { return }
                self.checks[self.selection] = value
            })
    }

    func add(copy: Bool) {
        let new = copy ? current.copy() : Check()
        let i = copy ? selection + 1 : checks.count
        checks.insert(new, at: i)
        selection = i
    }
    func remove() {
        printed.remove(current.id)
        checks.remove(at: selection)
        if checks.isEmpty { checks = [Check()] }
        selection = min(selection, checks.count - 1)
    }
    func refreshPrinters() async {
        do {
            printers = try await CUPS().printers()
            printerMessage = ""
        } catch {
            printerMessage = error.localizedDescription
        }
    }
    func export(proof: Bool = false) {
        let check = current
        savePDF(proof ? "Alignment.pdf" : check.pdfFileName) {
            try Document.render(check, settings.active, lang, proof: proof)
        }
    }
    func exportEnvelope() {
        savePDF("Envelope.pdf") { try envelope.render(lang) }
    }
    private func savePDF(_ file: String, render: () throws -> Data) {
        do {
            let data = try render()
            let panel = NSSavePanel()
            panel.allowedContentTypes = [.pdf]
            panel.nameFieldStringValue = file
            if panel.runModal() == .OK, let url = panel.url {
                try data.write(to: url, options: .atomic)
                status = lang("已导出 ", "Saved ") + url.lastPathComponent
            }
        } catch { notice = error.localizedDescription }
    }
    func startEnvelope() {
        guard session == nil else { return }
        if let issue = envelope.layout(lang).issue {
            notice = issue
            return
        }
        let batch = Batch(printer: settings.printer, envelope: envelope)
        guard printerAvailable else { return }
        session = PrintSession(batch: batch, lang: lang) { [weak self] _, job in
            guard let self else { return }
            self.status = self.lang("信封打印完成 ", "Envelope printed ") + "#\(job)"
        }
    }
    private var printerAvailable: Bool {
        guard printers.contains(settings.printer) else {
            notice = lang("未找到所选打印机，请刷新后选择打印机。", "Printer unavailable. Refresh and select an installed printer.")
            return false
        }
        return true
    }

    func start(all: Bool = false, proof: Bool = false) {
        guard session == nil, proof || all || !printed.contains(current.id) else { return }
        let l = lang
        let list = all ? pending : [current]
        guard !list.isEmpty else { return }
        guard printerAvailable else { return }
        let profile = settings.active
        // Validate every sheet, but create a PDF only when that sheet is confirmed.
        for c in list {
            do { _ = try Document.layout(c, profile, l, proof: proof) } catch {
                selection = checks.firstIndex(where: { $0.id == c.id }) ?? selection
                notice = l("第 \(selection+1) 张 · ", "Check \(selection+1) · ") + error.localizedDescription
                return
            }
        }
        session = PrintSession(
            batch: Batch(
                printer: settings.printer, profile: profile, feed: settings.feed, checks: list, proof: proof),
            lang: l
        ) {
            [weak self] item, job in
            guard let self else { return }
            if !proof, let item { self.printed.insert(item.id) }
            self.status = l("已完成任务 ", "Completed job ") + "#\(job)"
        }
    }
}

@MainActor final class PrintSession: ObservableObject, Identifiable {
    let id = UUID()
    let l: Language
    let service: any PrintService
    let onFinish: (Check?, Int) -> Void
    @Published var batch: Batch
    init(
        batch: Batch, lang: Language, service: any PrintService = CUPS(), onFinish: @escaping (Check?, Int) -> Void
    ) {
        self.batch = batch
        self.service = service
        self.l = lang
        self.onFinish = onFinish
    }
    var busy: Bool {
        switch batch.phase {
        case .submitting, .tracking: return true
        default: return false
        }
    }
    func printOne() async {
        guard batch.begin() else { return }
        let data: Data
        do {
            data = try batch.render(l)
        } catch {
            batch.phase = .notSubmitted(error.localizedDescription)
            return
        }
        do {
            let job = try await service.submit(data, ticket: batch.ticket)
            await poll(job)
        } catch {
            batch.phase = .uncertain(nil, error.localizedDescription)
        }
    }
    func track(_ job: Int) async {
        // A late click must not complete the next check using an earlier job.
        guard case .uncertain(let pending, _) = batch.phase, pending == job else { return }
        await poll(job)
    }
    private func poll(_ job: Int) async {
        batch.phase = .tracking(job)
        var errors = 0
        for _ in 0..<90 {
            do {
                let state = try await service.status(job)
                errors = 0
                guard batch.phase == .tracking(job) else { return }
                if state == .done { onFinish(batch.currentCheck, job) }
                batch.receive(state)
                if state != .waiting { return }
                try await Task.sleep(for: .seconds(2))
            } catch {
                // Re-query an existing job after transient CUPS errors. Never resubmit it.
                errors += 1
                if errors < 3 && !Task.isCancelled {
                    try? await Task.sleep(for: .milliseconds(600))
                    continue
                }
                batch.phase = .uncertain(job, error.localizedDescription)
                return
            }
        }
        batch.phase = .uncertain(job, l("等待超时", "Timed out"))
    }
}
