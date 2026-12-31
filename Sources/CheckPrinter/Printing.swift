import Foundation

struct Ticket {
    let printer: String
    let profile: Profile
    let feed: Feed
    var arguments: [String] {
        let media = String(
            format: "Custom.%.2fx%.2f", locale: Locale(identifier: "en_US_POSIX"),
            profile.pageHeight * Document.mm, profile.pageWidth * Document.mm)
        return [
            "-d", printer, "-n", "1", "-t", "CheckPrinter", "-o", "media=" + media, "-o", "InputSlot=manual",
            "-o", "sides=one-sided", "-o", "Duplex=None", "-o", "orientation-requested=\(feed.cups)",
            "-o", "print-scaling=none", "-o", "number-up=1", "-",
        ]
    }
}

enum JobStatus: Equatable {
    case waiting, done, failed, unknown
    static func parse(_ response: String) -> Self {
        let lines = response.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
        func attribute(_ key: String) -> String? {
            lines.first(where: { $0.hasPrefix(key + " (") })?.components(separatedBy: " = ").last
        }
        switch attribute("job-state") {
        case "completed":
            if let count = attribute("job-media-sheets-completed"), count != "1" { return .failed }
            if let reason = attribute("job-state-reasons"), reason.contains("error") || reason.contains("abort") {
                return .failed
            }
            return .done
        case "processing", "pending", "pending-held", "processing-stopped": return .waiting
        case "canceled", "aborted", "stopped": return .failed
        default: return .unknown
        }
    }
}

protocol PrintService: Sendable {
    func submit(_ pdf: Data, ticket: Ticket) async throws -> Int
    func status(_ job: Int) async throws -> JobStatus
}

struct CUPS: PrintService {
    // Arguments are passed directly. Payee and memo never appear in the
    // command line, CUPS job name, logs or a project file.
    private func run(_ path: String, _ args: [String], input: Data? = nil) throws -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = args
        var env = ProcessInfo.processInfo.environment
        env["LC_ALL"] = "C"
        env["LANG"] = "C"
        process.environment = env
        let output = Pipe()
        process.standardOutput = output
        process.standardError = output
        let pipe = Pipe()
        if input != nil { process.standardInput = pipe }
        try process.run()
        if let input {
            defer { try? pipe.fileHandleForWriting.close() }
            try pipe.fileHandleForWriting.write(contentsOf: input)
        }
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        let text = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        guard process.terminationStatus == 0 else { throw Problem(String(text.prefix(350))) }
        return text
    }
    func printers() async throws -> [String] {
        let text = try run("/usr/bin/lpstat", ["-v"])
        return text.split(separator: "\n").compactMap {
            guard let colon = $0.firstIndex(of: ":") else { return nil }
            return $0[..<colon].split(separator: " ").last.map(String.init)
        }.sorted()
    }
    func submit(_ pdf: Data, ticket: Ticket) async throws -> Int {
        guard !ticket.printer.isEmpty else { throw Problem("No printer") }
        let result = try run("/usr/bin/lp", ticket.arguments, input: pdf)
        guard let start = result.range(of: ticket.printer + "-", options: .caseInsensitive),
            let id = Int(result[start.upperBound...].prefix(while: \.isNumber))
        else {
            throw Problem("CUPS · " + String(result.prefix(180)))
        }
        return id
    }
    func status(_ job: Int) async throws -> JobStatus {
        let response = try run(
            "/usr/bin/ipptool",
            [
                "-tv", "ipp://localhost:631/jobs/\(job)",
                "/usr/share/cups/ipptool/get-job-attributes.test",
            ])
        return JobStatus.parse(response)
    }
}

struct Batch {
    let ticket: Ticket
    let checks: [Check]
    let proof: Bool
    enum Phase: Equatable {
        case load, submitting
        case tracking(Int)
        case uncertain(Int?, String)
        case finished
        case stopped(String)
    }
    var phase = Phase.load
    var index = 0
    var current: Check { checks[index] }
    var last: Bool { index + 1 == checks.count }
    mutating func begin() -> Bool {
        guard phase == .load else { return false }
        phase = .submitting
        return true
    }
    mutating func receive(_ state: JobStatus) {
        guard case .tracking(let id) = phase else { return }
        switch state {
        case .waiting: break
        case .done:
            if last {
                phase = .finished
            } else {
                index += 1
                phase = .load
            }
        case .failed: phase = .stopped("#\(id)")
        case .unknown: phase = .uncertain(id, "")
        }
    }
}
