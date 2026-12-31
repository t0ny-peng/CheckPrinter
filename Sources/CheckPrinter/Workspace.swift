import SwiftUI
import UniformTypeIdentifiers

@MainActor final class Workspace: ObservableObject {
    @Published var settings: Settings { didSet { settings.save() } }

    init(settings: Settings = Settings.load()) {
        self.settings = settings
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
        do {
            let data = try Document.render(current, settings.active, lang, proof: proof)
            let panel = NSSavePanel()
            panel.allowedContentTypes = [.pdf]
            panel.nameFieldStringValue = proof ? "Alignment.pdf" : "Check.pdf"
            if panel.runModal() == .OK, let url = panel.url {
                try data.write(to: url, options: .atomic)
                status = lang("已导出 ", "Saved ") + url.lastPathComponent
            }
        } catch { notice = error.localizedDescription }
    }
    func start(all: Bool = false, proof: Bool = false) {
        guard session == nil, proof || all || !printed.contains(current.id) else { return }
        let l = lang
        let list = all ? pending : [current]
        guard !list.isEmpty else { return }
        let ticket = Ticket(printer: settings.printer, profile: settings.active, feed: settings.feed)
        guard printers.contains(ticket.printer) else {
            notice = l("未找到所选打印机，请刷新后选择打印机。", "Printer unavailable. Refresh and select an installed printer.")
            return
        }
        for c in list {
            do { _ = try Document.render(c, ticket.profile, l, proof: proof) } catch {
                selection = checks.firstIndex(where: { $0.id == c.id }) ?? selection
                notice = l("第 \(selection+1) 张 · ", "Check \(selection+1) · ") + error.localizedDescription
                return
            }
        }
        session = PrintSession(batch: Batch(ticket: ticket, checks: list, proof: proof), lang: l) {
            [weak self] item, job in
            guard let self else { return }
            if !proof { self.printed.insert(item.id) }
            self.status = l("已完成任务 ", "Completed job ") + "#\(job)"
        }
    }
}

@MainActor final class PrintSession: ObservableObject, Identifiable {
    let id = UUID()
    let l: Language
    let service: any PrintService
    let onFinish: (Check, Int) -> Void
    @Published var batch: Batch
    init(
        batch: Batch, lang: Language, service: any PrintService = CUPS(), onFinish: @escaping (Check, Int) -> Void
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
        do {
            let data = try Document.render(batch.current, batch.ticket.profile, l, proof: batch.proof)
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
                if state == .done { onFinish(batch.current, job) }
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
