import Foundation

enum Language: String, CaseIterable, Codable {
    case zh, en
    func callAsFunction(_ zh: String, _ en: String) -> String { self == .zh ? zh : en }
}

// Dollar amounts never pass through a floating point representation.
struct Money: Equatable {
    let cents: Int
    init?(_ raw: String) {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard
            s.range(
                of: #"^\$?(?:[0-9]{1,9}|[0-9]{1,3}(?:,[0-9]{3}){1,2})(?:\.[0-9]{0,2})?$"#,
                options: .regularExpression) != nil
        else { return nil }
        let parts = s.filter { $0 != "$" && $0 != "," }.split(separator: ".", omittingEmptySubsequences: false)
        guard let dollars = Int(parts[0]) else { return nil }
        let fraction = parts.count == 2 ? String(parts[1]) : ""
        guard let minor = Int((fraction + "00").prefix(2)) else { return nil }
        cents = dollars * 100 + minor
        guard cents > 0 else { return nil }
    }
    var number: String { "\(cents / 100)." + String(format: "%02d", cents % 100) }
    var words: String {
        let small = [
            "zero", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten",
            "eleven", "twelve", "thirteen", "fourteen", "fifteen", "sixteen", "seventeen", "eighteen", "nineteen",
        ]
        let tens = ["", "", "twenty", "thirty", "forty", "fifty", "sixty", "seventy", "eighty", "ninety"]
        func spell(_ n: Int) -> String {
            if n < 20 { return small[n] }
            if n < 100 { return tens[n / 10] + (n % 10 == 0 ? "" : "-" + small[n % 10]) }
            let divisor = n >= 1_000_000 ? 1_000_000 : (n >= 1000 ? 1000 : 100)
            let unit = divisor == 100 ? " hundred" : (divisor == 1000 ? " thousand" : " million")
            return spell(n / divisor) + unit + (n % divisor == 0 ? "" : " " + spell(n % divisor))
        }
        let text = spell(cents / 100)
        return text.prefix(1).uppercased() + text.dropFirst() + " and " + String(format: "%02d/100", cents % 100)
    }
}

struct Check: Identifiable, Equatable {
    var id = UUID()
    var payee = ""
    var amount = ""
    var memo = ""
    var date = Date()
    var money: Money? { Money(amount) }
    private static func formatter(_ pattern: String) -> DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.calendar = Calendar(identifier: .gregorian)
        f.dateFormat = pattern
        f.timeZone = .autoupdatingCurrent
        return f
    }
    private static let dateFormatter = formatter("MM/dd/yyyy")
    private static let fileDateFormatter = formatter("yyyy-MM-dd")
    var dateText: String { Self.dateFormatter.string(from: date) }
    var name: String { payee.trimmingCharacters(in: .whitespacesAndNewlines) }
    var pdfFileName: String {
        guard let money else { return "Check.pdf" }
        let date = Self.fileDateFormatter.string(from: self.date)
        let details = "-\(money.number)-\(date)"
        let suffix = ".pdf"
        let budget = 255 - details.utf8.count - suffix.utf8.count - 1
        let fallback = "Check"
        let reserved = max(fallback.utf8.count, min(name.utf8.count, budget / 2))
        let note = Self.filePart(memo, limit: budget - reserved)
        let recipient = Self.filePart(name, limit: budget - note.utf8.count)
        let prefix = recipient.isEmpty ? fallback : recipient
        return prefix + details + (note.isEmpty ? "" : "-" + note) + suffix
    }

    private static func filePart(_ text: String, limit: Int) -> String {
        let forbidden = CharacterSet(charactersIn: "/\\:*?\"<>|").union(.controlCharacters)
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
            .components(separatedBy: forbidden).joined(separator: "_")
        // Keep whole characters and leave room for the amount, date and extension.
        var result = ""
        for character in clean.drop(while: { $0 == "." }) {
            guard result.utf8.count + character.utf8.count <= limit else { break }
            result.append(character)
        }
        return result.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func copy() -> Check {
        var c = self
        c.id = UUID()
        return c
    }
    func text(_ field: Field) -> String {
        switch field {
        case .date: return dateText
        case .payee: return name
        case .amount: return money?.number ?? ""
        case .words: return money?.words ?? ""
        case .memo: return memo.trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }
}

enum Field: String, Codable, CaseIterable, Identifiable {
    case date, payee, amount, words, memo
    var id: Self { self }
    func title(_ l: Language) -> String {
        switch self {
        case .date: return l("日期", "Date")
        case .payee: return l("收款人", "Payee")
        case .amount: return l("数字金额", "Amount")
        case .words: return l("大写金额", "Amount in words")
        case .memo: return l("备注", "Memo")
        }
    }
}

enum Feed: String, Codable, CaseIterable {
    case right, left
    var cups: Int { self == .right ? 5 : 4 }
    func title(_ l: Language) -> String { self == .right ? l("顶边朝右", "Top right") : l("顶边朝左", "Top left") }
    func edge(_ l: Language) -> String {
        self == .right ? l("左侧短边先入", "Left edge first") : l("右侧短边先入", "Right edge first")
    }
}

struct Slot: Codable, Equatable, Identifiable {
    var field: Field
    var x, y, width, size: Double
    var id: Field { field }
    init(_ field: Field, _ x: Double, _ y: Double, _ width: Double, _ size: Double) {
        self.field = field
        self.x = x
        self.y = y
        self.width = width
        self.size = size
    }
}

struct Profile: Codable, Identifiable, Equatable {
    // Keep the stable selection key used by existing installations.
    static let builtInID = "boa-brother-1"
    static let brother = "Brother_DCP_L2550DW_series"
    var id = UUID().uuidString
    var name: String
    var width = 152.06, height = 69.91
    // Dimensions submitted to CUPS can differ from the physical check.
    var pageWidth = 152.146, pageHeight = 76.20
    var scaleX = 88.04, scaleY = 87.68711603365
    var offsetX = 4.5179529333, offsetY = 1.9793076923
    // Verified BOA v2 ink positions, in physical millimeters before print compensation.
    var slots: [Slot] = [
        Slot(.date, 88.05333, 16.17533, 38, 12),
        Slot(.payee, 21.50533, 26.66933, 95, 15),
        Slot(.amount, 124.46, 27.50067, 13.55, 16),
        Slot(.words, 6.51933, 35.362, 123, 15),
        Slot(.memo, 12.36133, 56.08867, 69, 11.5),
    ]
    static let boa = Profile(id: builtInID, name: "Bank of America · BOA v2")
    var builtIn: Bool { id == Self.builtInID }

    func duplicate(named title: String) -> Profile {
        var p = self
        p.id = UUID().uuidString
        p.name = title
        return p
    }
    static func blank(_ name: String) -> Profile {
        var p = Profile(name: name)
        p.pageWidth = p.width
        p.pageHeight = p.height
        p.scaleX = 100
        p.scaleY = 100
        p.offsetX = 0
        p.offsetY = 0
        return p
    }
    func point(_ x: Double, _ y: Double) -> CGPoint {
        CGPoint(x: (x - offsetX) * 100 / scaleX, y: (y - offsetY) * 100 / scaleY)
    }
    var validGeometry: Bool {
        [width, height, pageWidth, pageHeight].allSatisfy { (25...600).contains($0) } && width >= height
            && pageWidth >= pageHeight && [scaleX, scaleY].allSatisfy { (40...200).contains($0) }
            && [offsetX, offsetY].allSatisfy { (-100...100).contains($0) }
    }
    func issue(_ l: Language) -> String? {
        if name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return l("请填写模板名称", "Enter a template name")
        }
        guard validGeometry else { return l("检查纸张尺寸、比例和偏移值", "Check landscape sizes, scales and offsets") }
        guard slots.count == 5, Set(slots.map(\.field)).count == 5 else { return l("缺少字段", "Missing fields") }
        for s in slots {
            let a = point(s.x, s.y)
            let b = point(s.x + s.width, s.y + s.size * 25.4 / 72)
            if s.x < 0 || s.y < 0 || s.width < 2 || s.x + s.width > width + 0.001
                || s.y + s.size * 25.4 / 72 > height || !(6...48).contains(s.size) || a.x < 0 || a.y < 0
                || b.x > pageWidth + 0.001 || b.y > pageHeight
            {
                return s.field.title(l) + l("的位置、宽度或字号超出范围", " position, width or size is out of bounds")
            }
        }
        return nil
    }
}

struct Settings: Codable {
    var profiles: [Profile] = []
    var selectedID = Profile.builtInID
    var printer = Profile.brother
    var feed = Feed.right
    var language = Language.zh
    // Never store the address text or extra text boxes.
    var envelopeFonts: Envelope.FontSizes?
    var envelopePositions: Envelope.Positions?
    // Optional so preferences saved before position editing still decode.
    // Never persist a second copy of the stock geometry or printer calibration.
    private(set) var boaPositions: [String: CGPoint]?

    var builtIn: Profile {
        var p = Profile.boa
        guard let positions = boaPositions else { return p }
        for i in p.slots.indices {
            if let point = positions[p.slots[i].field.rawValue] {
                p.slots[i].x = point.x
                p.slots[i].y = point.y
            }
        }
        return p.issue(.en) == nil ? p : .boa
    }

    var all: [Profile] { [builtIn] + profiles }
    var active: Profile { profiles.first { $0.id == selectedID } ?? builtIn }

    mutating func saveTemplate(_ draft: Profile) {
        guard draft.issue(language) == nil else { return }
        if draft.builtIn {
            var positions = [String: CGPoint]()
            for slot in draft.slots {
                guard let base = Profile.boa.slots.first(where: { $0.field == slot.field }) else { return }
                if slot.x != base.x || slot.y != base.y {
                    positions[slot.field.rawValue] = CGPoint(x: slot.x, y: slot.y)
                }
            }
            boaPositions = positions.isEmpty ? nil : positions
        } else if let index = profiles.firstIndex(where: { $0.id == draft.id }) {
            profiles[index] = draft
        } else {
            profiles.append(draft)
        }
        selectedID = draft.id
    }

    static func decode(_ data: Data) throws -> Settings {
        var settings = try JSONDecoder().decode(Settings.self, from: data)
        // Resolve retired preset selections without touching user-created copies.
        settings.selectedID = settings.active.id
        return settings
    }

    static let key = "checkPrinter.settings.v1"
    static func load() -> Settings {
        guard let data = UserDefaults.standard.data(forKey: key),
            let s = try? decode(data)
        else { return Settings() }
        return s
    }
    func save() {
        if let data = try? JSONEncoder().encode(self) { UserDefaults.standard.set(data, forKey: Self.key) }
    }
}
