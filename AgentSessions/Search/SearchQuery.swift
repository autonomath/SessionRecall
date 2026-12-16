import Foundation
import SQLite3

/// The same native tokenizer used by both search FTS tables. One instance is worker-local.
final class SearchTokenizer {
    enum Failure: Error { case unavailable, tokenization, resourceLimit }
    private var db: OpaquePointer?
    private var tokenizer: fts5_tokenizer = .init()
    private var instance: OpaquePointer?

    init() throws {
        guard sqlite3_open(":memory:", &db) == SQLITE_OK else { throw Failure.unavailable }
        var api: UnsafeMutablePointer<fts5_api>?
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, "SELECT fts5(?1)", -1, &statement, nil) == SQLITE_OK else { throw Failure.unavailable }
        defer { sqlite3_finalize(statement) }
        withUnsafeMutablePointer(to: &api) { pointer in
            "fts5_api_ptr".withCString { tag in
                _ = sqlite3_bind_pointer(statement, 1, pointer, tag, nil)
                _ = sqlite3_step(statement)
            }
        }
        guard let api else { throw Failure.unavailable }
        var context: UnsafeMutableRawPointer?
        guard api.pointee.xFindTokenizer(api, "unicode61", &context, &tokenizer) == SQLITE_OK,
              tokenizer.xCreate(context, nil, 0, &instance) == SQLITE_OK else { throw Failure.unavailable }
    }
    deinit { if let instance { tokenizer.xDelete(instance) }; sqlite3_close(db) }

    private final class Sink {
        var failure: Error?
        let consume: (String) throws -> Void
        init(_ consume: @escaping (String) throws -> Void) { self.consume = consume }
    }
    func enumerate(_ text: String, consume: @escaping (String) throws -> Void) throws {
        // Split only on ASCII whitespace, a native unicode61 separator. The caller's
        // phrase window spans chunks. An indivisible >64-KiB run is explicit incomplete
        // coverage rather than an uninterruptible tokenizer traversal.
        let bytes = text.utf8
        var start = bytes.startIndex
        while start < bytes.endIndex {
            try Task.checkCancellation()
            var end = bytes.index(start, offsetBy: 64 * 1024, limitedBy: bytes.endIndex) ?? bytes.endIndex
            if end < bytes.endIndex {
                var boundary = end
                while boundary > start {
                    let before = bytes.index(before: boundary)
                    if [UInt8(9), 10, 11, 12, 13, 32].contains(bytes[before]) { break }
                    boundary = before
                }
                guard boundary > start else { throw Failure.resourceLimit }
                end = boundary
            }
            try enumerateChunk(String(decoding: bytes[start..<end], as: UTF8.self), consume: consume)
            start = end
        }
    }
    private func enumerateChunk(_ text: String, consume: @escaping (String) throws -> Void) throws {
        let sink = Sink(consume)
        let result = text.utf8CString.withUnsafeBufferPointer { bytes in
            tokenizer.xTokenize(instance, Unmanaged.passUnretained(sink).toOpaque(), 0x0004,
                                bytes.baseAddress, Int32(bytes.count - 1)) { context, _, token, count, _, _ in
                guard let context, let token else { return SQLITE_ERROR }
                let sink = Unmanaged<Sink>.fromOpaque(context).takeUnretainedValue()
                do {
                    try Task.checkCancellation()
                    try sink.consume(String(decoding: UnsafeRawBufferPointer(start: token, count: Int(count)), as: UTF8.self))
                    return SQLITE_OK
                } catch { sink.failure = error; return SQLITE_ABORT }
            }
        }
        if let failure = sink.failure { throw failure }
        guard result == SQLITE_OK else { throw Failure.tokenization }
    }
    func tokens(_ text: String) throws -> [String] {
        var tokens: [String] = []
        try enumerate(text) { tokens.append($0) }
        return tokens
    }
}

struct SearchQuery: Sendable, Equatable {
    struct Atom: Sendable, Equatable {
        let tokens: [String]
        let prefix: Bool
        var fts: String { "\"" + tokens.joined(separator: " ").replacingOccurrences(of: "\"", with: "\"\"") + "\"" + (prefix ? "*" : "") }
    }
    indirect enum Predicate: Sendable, Equatable {
        case atom(Int), and(Predicate, Predicate), or(Predicate, Predicate), not(Predicate)
    }
    enum Truth: Sendable { case yes, no, unknown }
    enum Invalid: Error, LocalizedError, Equatable {
        case message(String)
        /// A filter value that cannot be read, such as older:2x. Reported even where
        /// ranked search would otherwise take the words as typed.
        case filter(String)
        var errorDescription: String? {
            switch self {
            case .message(let message), .filter(let message): return message
            }
        }
    }
    struct Lexeme: Equatable {
        let raw: String
        let value: String
        let quoted: Bool
    }
    struct Metadata {
        let freeText: String
        let repo: String?
        let path: String?
        let sideChatsOnly: Bool
        /// Last activity on or after this date (newer:, after:).
        var modifiedAfter: Date? = nil
        /// Last activity before this date (older:, before:).
        var modifiedBefore: Date? = nil
    }
    let atoms: [Atom]
    let predicate: Predicate?
    let metadata: MetadataValue
    struct MetadataValue: Sendable, Equatable {
        let repo: String?
        let path: String?
        let sideChatsOnly: Bool
        var modifiedAfter: Date? = nil
        var modifiedBefore: Date? = nil
    }
    let freeText: String

    static func lex(_ input: String) throws -> [Lexeme] {
        guard input.utf8.count <= 8192 else { throw Invalid.message("Search is limited to 8 KiB.") }
        var tokens: [Lexeme] = []
        var start = input.startIndex
        while start < input.endIndex {
            if input[start].isWhitespace { start = input.index(after: start); continue }
            var end = start, quoted = false, value = ""
            while end < input.endIndex {
                let c = input[end]
                if c == "\"" { quoted.toggle() }
                else if c.isWhitespace && !quoted { break }
                else { value.append(c) }
                end = input.index(after: end)
            }
            guard !quoted else { throw Invalid.message("Close the quoted search phrase.") }
            tokens.append(.init(raw: String(input[start..<end]), value: value, quoted: input[start] == "\""))
            start = end
        }
        return tokens
    }

    /// Date filters, compared with the date the session list shows (last activity).
    /// older: and newer: count back from now: 3d, 2w, 2m (months), 1y, also 12h.
    /// before: and after: take a day such as 2026-10-01; after: includes that day.
    static let dateFilterKeys = ["older_than:", "newer_than:", "older:", "newer:", "before:", "after:"]

    static func dateFilterKey(_ lowercasedValue: String) -> String? {
        dateFilterKeys.first { lowercasedValue.hasPrefix($0) }
    }

    enum DurationUnit: String, CaseIterable, Sendable {
        case hours = "h", days = "d", weeks = "w", months = "m", years = "y"
        var component: Calendar.Component {
            switch self {
            case .hours: return .hour
            case .days: return .day
            case .weeks: return .weekOfYear
            case .months: return .month
            case .years: return .year
            }
        }
    }

    /// "2m" or "2months" as an amount and unit; m is months, as in Gmail.
    static func duration(_ text: String) -> (amount: Int, unit: DurationUnit)? {
        let lower = text.lowercased()
        let digits = lower.prefix { $0.isASCII && $0.isNumber }
        guard !digits.isEmpty, digits.count <= 5, let amount = Int(digits), amount > 0 else { return nil }
        let names: [String: DurationUnit] = [
            "h": .hours, "hr": .hours, "hrs": .hours, "hour": .hours, "hours": .hours,
            "d": .days, "day": .days, "days": .days,
            "w": .weeks, "wk": .weeks, "wks": .weeks, "week": .weeks, "weeks": .weeks,
            "m": .months, "mo": .months, "mos": .months, "month": .months, "months": .months,
            "y": .years, "yr": .years, "yrs": .years, "year": .years, "years": .years,
        ]
        guard let unit = names[String(lower.dropFirst(digits.count))] else { return nil }
        return (amount, unit)
    }

    /// "2026-10-01" or "2026/10/1" as the start of that day.
    static func day(_ text: String, calendar: Calendar) -> Date? {
        let parts = text.split(whereSeparator: { $0 == "-" || $0 == "/" }).map(String.init)
        guard parts.count == 3, parts[0].count == 4,
              parts.allSatisfy({ !$0.isEmpty && $0.allSatisfy { $0.isASCII && $0.isNumber } }),
              let year = Int(parts[0]), let month = Int(parts[1]), let day = Int(parts[2]),
              let date = calendar.date(from: DateComponents(year: year, month: month, day: day)) else { return nil }
        // Reject dates the calendar rolls over, such as 2026-02-31.
        let back = calendar.dateComponents([.year, .month, .day], from: date)
        guard back.year == year, back.month == month, back.day == day else { return nil }
        return calendar.startOfDay(for: date)
    }

    static func metadataTokens(_ tokens: [Lexeme], now: Date = Date(), calendar: Calendar = .current) throws -> (Metadata, [Lexeme]) {
        var repo: String?, path: String?, side = false, content: [Lexeme] = []
        var after: Date?, before: Date?
        var i = 0
        while i < tokens.count {
            let token = tokens[i]; i += 1
            let lower = token.value.lowercased()
            if !token.quoted, lower == "#side" { side = true; continue }
            if !token.quoted, let key = dateFilterKey(lower) {
                let value = String(token.value.dropFirst(key.count))
                let name = key.replacingOccurrences(of: "_than", with: "")
                switch name {
                case "older:", "newer:":
                    guard let (amount, unit) = duration(value),
                          let date = calendar.date(byAdding: unit.component, value: -amount, to: now) else {
                        throw Invalid.filter("\(name) takes an amount and a unit with no space, such as \(name)2m (h, d, w, m for months, y).")
                    }
                    if name == "older:" { before = min(before ?? date, date) } else { after = max(after ?? date, date) }
                default:
                    guard let date = day(value, calendar: calendar) else {
                        throw Invalid.filter("\(name) takes a date with no space, such as \(name)2026-10-01.")
                    }
                    if name == "before:" { before = min(before ?? date, date) } else { after = max(after ?? date, date) }
                }
                continue
            }
            if !token.quoted, lower.hasPrefix("repo:") || lower.hasPrefix("path:") {
                var value = String(token.value.dropFirst(5))
                if value.isEmpty, token.raw.contains("\"\"") { throw Invalid.message("Add a nonempty metadata value.") }
                if value.isEmpty, i < tokens.count, !tokens[i].value.contains(":") {
                    value = tokens[i].value; i += 1
                }
                guard !value.isEmpty else { throw Invalid.message("Add a value after repo: or path:.") }
                if lower.hasPrefix("repo:") { repo = value } else { path = value }
            } else { content.append(token) }
        }
        return (.init(freeText: content.map(\.raw).joined(separator: " "), repo: repo, path: path, sideChatsOnly: side,
                      modifiedAfter: after, modifiedBefore: before), content)
    }

    init(_ input: String, tokenizer: SearchTokenizer) throws {
        let (meta, lexemes) = try Self.metadataTokens(Self.lex(input))
        metadata = .init(repo: meta.repo, path: meta.path, sideChatsOnly: meta.sideChatsOnly,
                         modifiedAfter: meta.modifiedAfter, modifiedBefore: meta.modifiedBefore)
        freeText = meta.freeText
        let hasBoolean = lexemes.contains { !$0.quoted && ["AND", "OR", "NOT"].contains($0.value.uppercased()) }
        var atoms: [Atom] = []
        var i = 0
        func term() throws -> Predicate {
            guard i < lexemes.count else { throw Invalid.message("Add a term after the search operator.") }
            let lexeme = lexemes[i]; i += 1
            let upper = lexeme.value.uppercased()
            if !lexeme.quoted, upper == "NOT" { return .not(try term()) }
            guard lexeme.quoted || !["AND", "OR", "NEAR"].contains(upper) else { throw Invalid.message("Misplaced or unsupported search operator.") }
            guard lexeme.quoted || !lexeme.value.contains(where: { "():".contains($0) }) else { throw Invalid.message("Parentheses, NEAR and column selectors are not supported.") }
            var value = lexeme.value
            let explicitPrefix = lexeme.raw.hasSuffix("*")
            if explicitPrefix { value.removeLast() }
            guard !value.contains("*") else { throw Invalid.message("Use * only at the end of a term or phrase.") }
            let tokens = try tokenizer.tokens(value)
            guard !tokens.isEmpty else { throw Invalid.message("Search terms must contain letters or numbers.") }
            guard atoms.count < 128 else { throw Invalid.message("Search is limited to 128 terms or phrases.") }
            let prefix = explicitPrefix || (!lexeme.quoted && !hasBoolean && (tokens.last?.unicodeScalars.count ?? 0) >= 3)
            atoms.append(.init(tokens: tokens, prefix: prefix))
            return .atom(atoms.count - 1)
        }
        func conjunction() throws -> Predicate {
            var result = try term()
            while i < lexemes.count {
                let token = lexemes[i]
                if !token.quoted, token.value.uppercased() == "OR" { break }
                if !token.quoted, token.value.uppercased() == "AND" { i += 1 }
                result = .and(result, try term())
            }
            return result
        }
        var predicate: Predicate?
        if !lexemes.isEmpty {
            var result = try conjunction()
            while i < lexemes.count { i += 1; result = .or(result, try conjunction()) }
            predicate = result
        }
        self.atoms = atoms; self.predicate = predicate
    }

    /// Positive superset only: sampled FTS cannot establish any negative condition.
    var ftsCandidate: String? {
        func compile(_ p: Predicate) -> String? {
            switch p {
            case .atom(let i): return atoms[i].fts
            case .not: return nil
            case .and(let a, let b):
                switch (compile(a), compile(b)) {
                case (let a?, let b?): return "(\(a) AND \(b))"
                case (let a?, nil): return a
                case (nil, let b?): return b
                default: return nil
                }
            case .or(let a, let b):
                guard let a = compile(a), let b = compile(b) else { return nil }
                return "(\(a) OR \(b))"
            }
        }
        return predicate.flatMap(compile)
    }
    func truth(witnesses: Set<Int>, complete: Bool) -> Truth {
        func evaluate(_ p: Predicate) -> Truth {
            switch p {
            case .atom(let i): return witnesses.contains(i) ? .yes : (complete ? .no : .unknown)
            case .not(let p): switch evaluate(p) { case .yes: return .no; case .no: return .yes; case .unknown: return .unknown }
            case .and(let a, let b):
                let a = evaluate(a), b = evaluate(b)
                if a == .no || b == .no { return .no }; return a == .yes && b == .yes ? .yes : .unknown
            case .or(let a, let b):
                let a = evaluate(a), b = evaluate(b)
                if a == .yes || b == .yes { return .yes }; return a == .no && b == .no ? .no : .unknown
            }
        }
        return predicate.map(evaluate) ?? .yes
    }
}

/// Retains only a bounded token window and one bit per query atom, never a transcript.
final class SearchPredicateAccumulator {
    let query: SearchQuery
    private(set) var witnesses: Set<Int> = []
    private let tokenizer: SearchTokenizer
    init(query: SearchQuery, tokenizer: SearchTokenizer) { self.query = query; self.tokenizer = tokenizer }
    func consume(field: String) throws {
        var window: [String] = []
        let capacity = query.atoms.map { $0.tokens.count }.max() ?? 0
        guard capacity > 0 else { return }
        try tokenizer.enumerate(field) { [self] token in
            window.append(token)
            if window.count > capacity { window.removeFirst() }
            for (index, atom) in query.atoms.enumerated() where !witnesses.contains(index) && atom.tokens.count <= window.count {
                let candidate = window.suffix(atom.tokens.count)
                let matches = zip(candidate, atom.tokens).enumerated().allSatisfy { i, pair in
                    atom.prefix && i == atom.tokens.count - 1 ? pair.0.hasPrefix(pair.1) : pair.0 == pair.1
                }
                if matches { witnesses.insert(index) }
            }
        }
    }
    func truth(complete: Bool) -> SearchQuery.Truth { query.truth(witnesses: witnesses, complete: complete) }
}


/// The Search options form. Its fields write the same query a person could type in the search
/// field, and a typed query is read back so the form opens showing what the field says.
/// Anything the form has no field for stays in Words as typed.
struct SearchQueryForm: Equatable {
    enum When: String, CaseIterable, Identifiable, Sendable {
        case anyTime, inLast, olderThan, between
        var id: String { rawValue }
    }
    static let units: [SearchQuery.DurationUnit] = [.days, .weeks, .months, .years]

    var words = ""
    var phrase = ""
    var when: When = .anyTime
    var amount = 2
    var unit: SearchQuery.DurationUnit = .months
    /// First and last day of Between, both included.
    var from: Date
    var to: Date
    var project = ""
    var folder = ""
    var sideChatsOnly = false

    init(query: String = "", now: Date = Date(), calendar: Calendar = .current) {
        let today = calendar.startOfDay(for: now)
        to = today
        from = calendar.date(byAdding: .month, value: -1, to: today) ?? today
        guard let lexemes = try? SearchQuery.lex(query) else { words = query; return }
        var rest: [String] = []
        var after: (raw: String, day: Date)?, before: (raw: String, day: Date)?
        var i = 0
        while i < lexemes.count {
            let token = lexemes[i]; i += 1
            let lower = token.value.lowercased()
            if !token.quoted, lower == "#side" { sideChatsOnly = true; continue }
            if !token.quoted, lower.hasPrefix("repo:") || lower.hasPrefix("path:") {
                var value = String(token.value.dropFirst(5)), raw = token.raw
                if value.isEmpty, i < lexemes.count, !lexemes[i].value.contains(":") {
                    value = lexemes[i].value; raw += " " + lexemes[i].raw; i += 1
                }
                let isRepo = lower.hasPrefix("repo:")
                if value.isEmpty || !(isRepo ? project : folder).isEmpty { rest.append(raw); continue }
                if isRepo { project = value } else { folder = value }
                continue
            }
            if !token.quoted, let key = SearchQuery.dateFilterKey(lower) {
                let value = String(token.value.dropFirst(key.count))
                let name = key.replacingOccurrences(of: "_than", with: "")
                if name == "older:" || name == "newer:" {
                    if when == .anyTime, let (amount, unit) = SearchQuery.duration(value), Self.units.contains(unit) {
                        when = name == "older:" ? .olderThan : .inLast
                        self.amount = amount; self.unit = unit
                        continue
                    }
                } else if let day = SearchQuery.day(value, calendar: calendar) {
                    if name == "after:", after == nil { after = (token.raw, day); continue }
                    if name == "before:", before == nil { before = (token.raw, day); continue }
                }
                rest.append(token.raw); continue
            }
            if token.quoted, token.raw.hasSuffix("\""), phrase.isEmpty, !token.value.isEmpty {
                phrase = token.value; continue
            }
            rest.append(token.raw)
        }
        if when == .anyTime, let after, let before, before.day > after.day {
            when = .between
            from = after.day
            to = calendar.date(byAdding: .day, value: -1, to: before.day) ?? before.day
        } else {
            rest += [after?.raw, before?.raw].compactMap { $0 }
        }
        words = rest.joined(separator: " ")
    }

    /// The query for the search field.
    func query(calendar: Calendar = .current) -> String {
        func trimmed(_ s: String) -> String { s.trimmingCharacters(in: .whitespacesAndNewlines) }
        func value(_ s: String) -> String {
            let v = trimmed(s).replacingOccurrences(of: "\"", with: "")
            return v.contains(where: \.isWhitespace) ? "\"\(v)\"" : v
        }
        func day(_ date: Date) -> String {
            let c = calendar.dateComponents([.year, .month, .day], from: date)
            return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
        }
        var parts: [String] = []
        if !trimmed(words).isEmpty { parts.append(trimmed(words)) }
        let phrase = trimmed(self.phrase.replacingOccurrences(of: "\"", with: ""))
        if !phrase.isEmpty { parts.append("\"\(phrase)\"") }
        if !trimmed(project).isEmpty { parts.append("repo:" + value(project)) }
        if !trimmed(folder).isEmpty { parts.append("path:" + value(folder)) }
        if sideChatsOnly { parts.append("#side") }
        let amount = min(max(self.amount, 1), 99_999)
        switch when {
        case .anyTime: break
        case .inLast: parts.append("newer:\(amount)\(unit.rawValue)")
        case .olderThan: parts.append("older:\(amount)\(unit.rawValue)")
        case .between:
            let first = calendar.startOfDay(for: min(from, to))
            let last = calendar.startOfDay(for: max(from, to))
            let next = calendar.date(byAdding: .day, value: 1, to: last) ?? last
            parts.append("after:" + day(first))
            parts.append("before:" + day(next))
        }
        return parts.joined(separator: " ")
    }
}



extension SearchQueryForm {
    /// The one-click choices of Last active in Search options.
    struct DatePreset: Identifiable, Equatable, Sendable {
        let when: When
        let amount: Int
        let unit: SearchQuery.DurationUnit
        var id: String { "\(when.rawValue)-\(amount)\(unit.rawValue)" }
    }
    static let datePresets: [DatePreset] = [
        .init(when: .inLast, amount: 1, unit: .days),
        .init(when: .inLast, amount: 1, unit: .weeks),
        .init(when: .inLast, amount: 1, unit: .months),
        .init(when: .inLast, amount: 3, unit: .months),
        .init(when: .inLast, amount: 1, unit: .years),
        .init(when: .olderThan, amount: 1, unit: .months),
        .init(when: .olderThan, amount: 3, unit: .months),
        .init(when: .olderThan, amount: 6, unit: .months),
        .init(when: .olderThan, amount: 1, unit: .years),
    ]
    /// The preset the date fields match, if any.
    var datePreset: DatePreset? {
        Self.datePresets.first { $0.when == when && $0.amount == amount && $0.unit == unit }
    }
    mutating func apply(_ preset: DatePreset) {
        when = preset.when; amount = preset.amount; unit = preset.unit
    }
}

/// One filter typed in the search field, shown as a chip under it that can be removed.
struct SearchFilterToken: Identifiable, Equatable, Sendable {
    enum Value: Equatable, Sendable {
        case olderThan(Int, SearchQuery.DurationUnit)
        case inLast(Int, SearchQuery.DurationUnit)
        case before(Date)
        case since(Date)
        case project(String)
        case folder(String)
        case sideChats
    }
    /// Index of its first word in the query; with repo: NAME the value is a second word.
    let id: Int
    let wordCount: Int
    let value: Value

    /// The filters in a query, in the order typed. A filter that cannot be read is left out;
    /// the search reports it.
    static func all(in query: String, calendar: Calendar = .current) -> [SearchFilterToken] {
        guard let lexemes = try? SearchQuery.lex(query) else { return [] }
        var tokens: [SearchFilterToken] = []
        var i = 0
        while i < lexemes.count {
            let start = i, token = lexemes[i]; i += 1
            guard !token.quoted else { continue }
            let lower = token.value.lowercased()
            if lower == "#side" { tokens.append(.init(id: start, wordCount: 1, value: .sideChats)); continue }
            if lower.hasPrefix("repo:") || lower.hasPrefix("path:") {
                var value = String(token.value.dropFirst(5))
                if value.isEmpty, i < lexemes.count, !lexemes[i].value.contains(":") { value = lexemes[i].value; i += 1 }
                guard !value.isEmpty else { continue }
                tokens.append(.init(id: start, wordCount: i - start,
                                    value: lower.hasPrefix("repo:") ? .project(value) : .folder(value)))
                continue
            }
            guard let key = SearchQuery.dateFilterKey(lower) else { continue }
            let value = String(token.value.dropFirst(key.count))
            switch key.replacingOccurrences(of: "_than", with: "") {
            case "older:": if let (n, u) = SearchQuery.duration(value) { tokens.append(.init(id: start, wordCount: 1, value: .olderThan(n, u))) }
            case "newer:": if let (n, u) = SearchQuery.duration(value) { tokens.append(.init(id: start, wordCount: 1, value: .inLast(n, u))) }
            case "before:": if let d = SearchQuery.day(value, calendar: calendar) { tokens.append(.init(id: start, wordCount: 1, value: .before(d))) }
            default: if let d = SearchQuery.day(value, calendar: calendar) { tokens.append(.init(id: start, wordCount: 1, value: .since(d))) }
            }
        }
        return tokens
    }

    /// The query without this filter; the rest is kept as typed.
    static func removing(_ token: SearchFilterToken, from query: String, calendar: Calendar = .current) -> String {
        guard all(in: query, calendar: calendar).contains(token), let lexemes = try? SearchQuery.lex(query) else { return query }
        let dropped = token.id..<(token.id + token.wordCount)
        return lexemes.indices.filter { !dropped.contains($0) }.map { lexemes[$0].raw }.joined(separator: " ")
    }
}



/// Edits a search query for the filter bar under the search field. Each menu replaces only
/// its own filter, keeps the others as typed and puts the words first. Text that cannot be
/// read (an open quote) is returned unchanged.
enum SearchQueryEdit {
    enum Match: String, CaseIterable, Identifiable, Sendable {
        /// Plain words: any can match, and more of them rank higher.
        case any
        /// word AND word: every word must appear somewhere in the chat.
        case all
        /// "words": these words together, in this order.
        case exact
        var id: String { rawValue }
    }

    private struct Split {
        let lexemes: [SearchQuery.Lexeme]
        let filters: [SearchFilterToken]
        let free: [SearchQuery.Lexeme]
        func raw(_ token: SearchFilterToken) -> String {
            lexemes[token.id..<(token.id + token.wordCount)].map(\.raw).joined(separator: " ")
        }
    }

    private static func split(_ query: String) -> Split? {
        guard let lexemes = try? SearchQuery.lex(query) else { return nil }
        let filters = SearchFilterToken.all(in: query)
        var covered = Set<Int>()
        for token in filters { covered.formUnion(token.id..<(token.id + token.wordCount)) }
        return Split(lexemes: lexemes, filters: filters, free: lexemes.indices.filter { !covered.contains($0) }.map { lexemes[$0] })
    }

    private static func isOperator(_ lexeme: SearchQuery.Lexeme) -> Bool {
        !lexeme.quoted && ["AND", "OR", "NOT"].contains(lexeme.value)
    }

    /// The words of a query without its filters, operators and quotes.
    static func words(in query: String) -> [String] {
        guard let parts = split(query) else { return [] }
        return parts.free.filter { !isOperator($0) }
            .flatMap { $0.value.split(whereSeparator: \.isWhitespace).map(String.init) }
    }

    static func match(of query: String) -> Match {
        guard let parts = split(query) else { return .any }
        let free = parts.free
        if free.count == 1, free[0].quoted, free[0].raw.hasSuffix("\"") { return .exact }
        if free.count >= 3, free.count % 2 == 1,
           free.indices.allSatisfy({ $0 % 2 == 1 ? (!free[$0].quoted && free[$0].value == "AND") : !isOperator(free[$0]) }) {
            return .all
        }
        return .any
    }

    static func setting(_ match: Match, in query: String) -> String {
        guard let parts = split(query) else { return query }
        let words = words(in: query)
        guard !words.isEmpty else { return query }
        let text: String
        switch match {
        case .any: text = words.joined(separator: " ")
        case .all: text = words.joined(separator: " AND ")
        case .exact: text = "\"" + words.joined(separator: " ").replacingOccurrences(of: "\"", with: "") + "\""
        }
        return ([text] + parts.filters.map(parts.raw)).joined(separator: " ")
    }

    /// Replaces every filter that `isReplaced` picks with `added` (or just removes them).
    private static func replacing(in query: String, added: String?, where isReplaced: (SearchFilterToken.Value) -> Bool) -> String {
        guard let parts = split(query) else { return query }
        let free = parts.free.map(\.raw).joined(separator: " ")
        let kept = parts.filters.filter { !isReplaced($0.value) }.map(parts.raw)
        return ([free] + kept + [added].compactMap { $0 }).filter { !$0.isEmpty }.joined(separator: " ")
    }

    static func isDate(_ value: SearchFilterToken.Value) -> Bool {
        switch value {
        case .olderThan, .inLast, .before, .since: return true
        default: return false
        }
    }

    static func token(for preset: SearchQueryForm.DatePreset) -> String {
        (preset.when == .olderThan ? "older:" : "newer:") + "\(preset.amount)\(preset.unit.rawValue)"
    }

    static func settingDate(_ preset: SearchQueryForm.DatePreset?, in query: String) -> String {
        replacing(in: query, added: preset.map(token(for:)), where: isDate)
    }

    static func settingProject(_ name: String?, in query: String) -> String {
        let value = name?.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "\"", with: "") ?? ""
        let added = value.isEmpty ? nil : "repo:" + (value.contains(where: \.isWhitespace) ? "\"\(value)\"" : value)
        return replacing(in: query, added: added) { if case .project = $0 { return true }; return false }
    }

    static func settingSideChats(_ on: Bool, in query: String) -> String {
        replacing(in: query, added: on ? "#side" : nil) { $0 == .sideChats }
    }

    /// The date preset the query's one date filter matches, if it is one of the menu's.
    static func datePreset(of query: String) -> SearchQueryForm.DatePreset? {
        let dates = SearchFilterToken.all(in: query).filter { isDate($0.value) }
        guard dates.count == 1 else { return nil }
        switch dates[0].value {
        case .olderThan(let amount, let unit):
            return SearchQueryForm.datePresets.first { $0.when == .olderThan && $0.amount == amount && $0.unit == unit }
        case .inLast(let amount, let unit):
            return SearchQueryForm.datePresets.first { $0.when == .inLast && $0.amount == amount && $0.unit == unit }
        default: return nil
        }
    }
}

/// Recent project names for the Project menus, newest first.
enum RecentProjects {
    /// Uses the name the Project column shows, which never reads a chat's events, walks the
    /// chats newest first and stops at the limit, so only the most recent chats are named.
    static func names(_ sessions: [Session], limit: Int = 12) -> [String] {
        let dates = sessions.map { $0.endTime ?? $0.startTime ?? .distantPast }
        var seen = Set<String>(), names: [String] = []
        for index in sessions.indices.sorted(by: { dates[$0] > dates[$1] }) {
            guard let name = sessions[index].rowRepoName?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !name.isEmpty, seen.insert(name.lowercased()).inserted else { continue }
            names.append(name)
            if names.count == limit { break }
        }
        return names
    }
}

