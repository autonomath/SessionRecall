import XCTest
@testable import AgentSessions

final class SearchQueryTests: XCTestCase {
    private func makeQuery(_ input: String) throws -> (SearchQuery, SearchTokenizer) {
        let tokenizer = try SearchTokenizer()
        return (try SearchQuery(input, tokenizer: tokenizer), tokenizer)
    }

    func testNativeUnicode61CaseAccentAndTokenBoundaries() throws {
        let tokenizer = try SearchTokenizer()

        XCTAssertEqual(try tokenizer.tokens("ÉCOLE"), ["ecole"])
        XCTAssertEqual(try tokenizer.tokens("café"), try tokenizer.tokens("cafe\u{301}"))
        XCTAssertEqual(try tokenizer.tokens("foo_bar"), ["foo", "bar"])
        XCTAssertEqual(try tokenizer.tokens("foo-bar"), ["foo", "bar"])
        XCTAssertEqual(try tokenizer.tokens("foo.bar"), ["foo", "bar"])
    }

    func testImplicitTermsMatchAcrossFieldsButPhraseCannotCrossBoundary() throws {
        let (implicit, implicitTokenizer) = try makeQuery("alpha beta")
        let implicitAccumulator = SearchPredicateAccumulator(query: implicit, tokenizer: implicitTokenizer)
        try implicitAccumulator.consume(field: "alpha")
        try implicitAccumulator.consume(field: "beta")
        XCTAssertTrue(implicitAccumulator.truth(complete: true) == .yes)
        XCTAssertEqual(implicit.atoms.map(\.prefix), [true, true])

        let (phrase, phraseTokenizer) = try makeQuery("\"alpha beta\"")
        let splitAccumulator = SearchPredicateAccumulator(query: phrase, tokenizer: phraseTokenizer)
        try splitAccumulator.consume(field: "alpha")
        try splitAccumulator.consume(field: "beta")
        XCTAssertTrue(splitAccumulator.witnesses.isEmpty)
        XCTAssertTrue(splitAccumulator.truth(complete: true) == .no)

        let sameFieldAccumulator = SearchPredicateAccumulator(query: phrase, tokenizer: phraseTokenizer)
        try sameFieldAccumulator.consume(field: "alpha beta")
        XCTAssertTrue(sameFieldAccumulator.truth(complete: true) == .yes)
    }

    func testBooleanPrecedenceAndIncompleteThreeValuedEvaluation() throws {
        let (query, _) = try makeQuery("alpha OR beta AND NOT gamma")

        XCTAssertEqual(query.predicate, .or(.atom(0), .and(.atom(1), .not(.atom(2)))))
        XCTAssertEqual(query.atoms.map(\.prefix), [false, false, false])
        XCTAssertTrue(query.truth(witnesses: [0], complete: false) == .yes)
        XCTAssertTrue(query.truth(witnesses: [1], complete: false) == .unknown)
        XCTAssertTrue(query.truth(witnesses: [1], complete: true) == .yes)

        let (negative, _) = try makeQuery("alpha NOT beta")
        XCTAssertTrue(negative.truth(witnesses: [0], complete: false) == .unknown)
        XCTAssertTrue(negative.truth(witnesses: [0], complete: true) == .yes)
        XCTAssertTrue(negative.truth(witnesses: [0, 1], complete: false) == .no)
    }

    func testPunctuationAtomAndExplicitPhrasePrefixApplyOnlyToFinalToken() throws {
        let (automatic, automaticTokenizer) = try makeQuery("foo_bar")
        XCTAssertEqual(automatic.atoms.count, 1)
        XCTAssertEqual(automatic.atoms[0].tokens, ["foo", "bar"])
        XCTAssertTrue(automatic.atoms[0].prefix)

        let automaticMatch = SearchPredicateAccumulator(query: automatic, tokenizer: automaticTokenizer)
        try automaticMatch.consume(field: "foo barista")
        XCTAssertTrue(automaticMatch.truth(complete: true) == .yes)

        let firstTokenMustStayExact = SearchPredicateAccumulator(query: automatic, tokenizer: automaticTokenizer)
        try firstTokenMustStayExact.consume(field: "fooz barista")
        XCTAssertTrue(firstTokenMustStayExact.truth(complete: true) == .no)

        let (explicit, _) = try makeQuery("\"foo bar\"*")
        XCTAssertEqual(explicit.atoms[0].tokens, ["foo", "bar"])
        XCTAssertTrue(explicit.atoms[0].prefix)
        XCTAssertEqual(explicit.atoms[0].fts, "\"foo bar\"*")
    }

    func testMetadataQuotesLiteralsAndRepeatedValuesUseLastValue() throws {
        let (pathQuery, _) = try makeQuery("path:\"my repo\" alpha")
        XCTAssertEqual(pathQuery.metadata.path, "my repo")
        XCTAssertNil(pathQuery.metadata.repo)
        XCTAssertEqual(pathQuery.freeText, "alpha")
        XCTAssertEqual(pathQuery.atoms.count, 1)

        let (literal, _) = try makeQuery("\"path:needle\"")
        XCTAssertNil(literal.metadata.path)
        XCTAssertEqual(literal.atoms.count, 1)
        XCTAssertEqual(literal.atoms[0].tokens, ["path", "needle"])
        XCTAssertFalse(literal.atoms[0].prefix)

        let (repeated, _) = try makeQuery("repo:first path:old repo:second path:\"last value\" #side \"path:literal\"")
        XCTAssertEqual(repeated.metadata.repo, "second")
        XCTAssertEqual(repeated.metadata.path, "last value")
        XCTAssertTrue(repeated.metadata.sideChatsOnly)
        XCTAssertEqual(repeated.freeText, "\"path:literal\"")
        XCTAssertEqual(repeated.atoms[0].tokens, ["path", "literal"])
    }

    func testValidationRejectsTooManyTermsOversizedEmptyAndUnsupportedQueries() throws {
        let tokenizer = try SearchTokenizer()
        let atLimit = try SearchQuery(Array(repeating: "x", count: 128).joined(separator: " "), tokenizer: tokenizer)
        XCTAssertEqual(atLimit.atoms.count, 128)

        XCTAssertThrowsError(try SearchQuery(Array(repeating: "x", count: 129).joined(separator: " "), tokenizer: tokenizer))
        XCTAssertThrowsError(try SearchQuery(String(repeating: "x", count: 8193), tokenizer: tokenizer))
        XCTAssertThrowsError(try SearchQuery("\"\"", tokenizer: tokenizer))
        XCTAssertThrowsError(try SearchQuery("alpha NEAR beta", tokenizer: tokenizer))
        XCTAssertThrowsError(try SearchQuery("alpha (beta)", tokenizer: tokenizer))
        XCTAssertThrowsError(try SearchQuery("path:", tokenizer: tokenizer))
    }

    func testNegativeOnlyQueryHasNoFTSCandidate() throws {
        let (query, _) = try makeQuery("NOT alpha")
        XCTAssertNil(query.ftsCandidate)
    }
}


extension SearchQueryTests {
    private var toronto: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Toronto")!
        return calendar
    }
    private func day(_ year: Int, _ month: Int, _ day: Int, hour: Int = 0) -> Date {
        toronto.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    func testDateFiltersCountBackFromNowAndLeaveTheWords() throws {
        let now = day(2026, 12, 10, hour: 15)
        func parse(_ query: String) throws -> SearchQuery.Metadata {
            try SearchQuery.metadataTokens(SearchQuery.lex(query), now: now, calendar: toronto).0
        }
        let older = try parse("invoice older:2m")
        XCTAssertEqual(older.freeText, "invoice")
        XCTAssertEqual(older.modifiedBefore, day(2026, 10, 10, hour: 15))
        XCTAssertNil(older.modifiedAfter)

        XCTAssertEqual(try parse("newer_than:3d").modifiedAfter, day(2026, 12, 7, hour: 15))
        XCTAssertEqual(try parse("newer:2weeks").modifiedAfter, day(2026, 11, 26, hour: 15))
        XCTAssertEqual(try parse("older:1y").modifiedBefore, day(2025, 12, 10, hour: 15))

        // Bounds of the same kind keep the narrower one; before: and after: take whole days.
        let range = try parse("after:2026-10-01 after:2026/9/1 before:2026-11-01 older:1w")
        XCTAssertEqual(range.modifiedAfter, day(2026, 10, 1))
        XCTAssertEqual(range.modifiedBefore, day(2026, 11, 1))

        // In quotes it is words to search for.
        let quoted = try parse("\"older:2m\"")
        XCTAssertNil(quoted.modifiedBefore)
        XCTAssertEqual(quoted.freeText, "\"older:2m\"")

        for bad in ["older:2", "older:m", "older: 2m", "newer:2x", "before:2026-02-31", "after:yesterday", "before:"] {
            XCTAssertThrowsError(try parse(bad), bad) { error in
                guard case SearchQuery.Invalid.filter = error else { return XCTFail("\(bad): \(error)") }
            }
        }
    }

    func testListFilterUsesTheDateTheListShows() {
        let now = Date()
        func session(_ id: String, daysAgo: Int?) -> Session {
            let date = daysAgo.map { now.addingTimeInterval(-Double($0) * 86_400) }
            return Session(id: id, source: .claude, startTime: date, endTime: date, model: nil, filePath: "/tmp/\(id).jsonl",
                           eventCount: 1, events: [], cwd: nil, repoName: nil, lightweightTitle: "Fixture")
        }
        let all = [session("old", daysAgo: 90), session("recent", daysAgo: 3), session("undated", daysAgo: nil)]
        XCTAssertEqual(FilterEngine.filterSessions(all, filters: Filters(query: "older:2m")).map(\.id), ["old", "undated"])
        XCTAssertEqual(FilterEngine.filterSessions(all, filters: Filters(query: "newer:1w")).map(\.id), ["recent", "undated"])
        XCTAssertEqual(FilterEngine.parseOperators("network older:2m").freeText, "network")
    }

    func testSearchOptionsFormWritesTheQueryAndReadsItBack() {
        let now = day(2026, 12, 10, hour: 15)
        var form = SearchQueryForm(now: now, calendar: toronto)
        XCTAssertEqual(form.query(calendar: toronto), "")
        form.words = "stripe invoice"
        form.phrase = "payment link"
        form.when = .olderThan
        form.amount = 2
        form.unit = .months
        form.project = "Yap ADMIN"
        form.folder = "Kode"
        form.sideChatsOnly = true
        let query = form.query(calendar: toronto)
        XCTAssertEqual(query, "stripe invoice \"payment link\" repo:\"Yap ADMIN\" path:Kode #side older:2m")
        XCTAssertEqual(SearchQueryForm(query: query, now: now, calendar: toronto), form)

        // Between includes both days.
        var between = SearchQueryForm(now: now, calendar: toronto)
        between.when = .between
        between.from = day(2026, 10, 1)
        between.to = day(2026, 10, 31)
        XCTAssertEqual(between.query(calendar: toronto), "after:2026-10-01 before:2026-11-01")
        let readBack = SearchQueryForm(query: "after:2026-10-01 before:2026-11-01", now: now, calendar: toronto)
        XCTAssertEqual(readBack.when, .between)
        XCTAssertEqual(readBack.from, day(2026, 10, 1))
        XCTAssertEqual(readBack.to, day(2026, 10, 31))

        // What the form has no field for stays in Words as typed, so Search keeps its meaning.
        let typed = SearchQueryForm(query: "alpha OR beta before:2026-10-01 older:1w newer:3h", now: now, calendar: toronto)
        XCTAssertEqual(typed.when, .olderThan)
        XCTAssertEqual(typed.unit, .weeks)
        XCTAssertEqual(typed.words, "alpha OR beta newer:3h before:2026-10-01")
    }
}



extension SearchQueryTests {
    func testFilterChipsReadEachFilterAndRemoveOnlyThatOne() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Toronto")!
        let query = "stripe repo: \"Yap ADMIN\" older:2m \"older:3m\" after:2026-10-01 #side path:Kode older:2x"
        let tokens = SearchFilterToken.all(in: query, calendar: calendar)
        XCTAssertEqual(tokens.map(\.value), [
            .project("Yap ADMIN"), .olderThan(2, .months),
            .since(calendar.date(from: DateComponents(year: 2026, month: 10, day: 1))!),
            .sideChats, .folder("Kode"),
        ])
        XCTAssertEqual(SearchFilterToken.removing(tokens[0], from: query, calendar: calendar),
                       "stripe older:2m \"older:3m\" after:2026-10-01 #side path:Kode older:2x")
        XCTAssertEqual(SearchFilterToken.removing(tokens[1], from: query, calendar: calendar),
                       "stripe repo: \"Yap ADMIN\" \"older:3m\" after:2026-10-01 #side path:Kode older:2x")
        // A chip from another query changes nothing.
        XCTAssertEqual(SearchFilterToken.removing(tokens[1], from: "stripe", calendar: calendar), "stripe")
        XCTAssertTrue(SearchFilterToken.all(in: "network \"open quote").isEmpty)
    }

    func testDatePresetsMatchTheFormAndWriteTheirFilter() {
        var form = SearchQueryForm()
        XCTAssertNil(form.datePreset)
        let preset = SearchQueryForm.datePresets.first { $0.when == .olderThan && $0.amount == 6 }!
        form.apply(preset)
        XCTAssertEqual(form.datePreset, preset)
        XCTAssertEqual(form.query(), "older:6m")
        form.amount = 5
        XCTAssertNil(form.datePreset)
        XCTAssertEqual(SearchQueryForm(query: "newer:1w").datePreset?.id, "inLast-1w")
    }
}



extension SearchQueryTests {
    func testFilterBarEditsOnlyItsOwnFilterAndKeepsTheRest() {
        let query = "network printer repo:\"Yap ADMIN\" older:2m #side"
        XCTAssertEqual(SearchQueryEdit.words(in: query), ["network", "printer"])
        XCTAssertEqual(SearchQueryEdit.match(of: query), .any)

        let all = SearchQueryEdit.setting(.all, in: query)
        XCTAssertEqual(all, "network AND printer repo:\"Yap ADMIN\" older:2m #side")
        XCTAssertEqual(SearchQueryEdit.match(of: all), .all)
        let exact = SearchQueryEdit.setting(.exact, in: all)
        XCTAssertEqual(exact, "\"network printer\" repo:\"Yap ADMIN\" older:2m #side")
        XCTAssertEqual(SearchQueryEdit.match(of: exact), .exact)
        XCTAssertEqual(SearchQueryEdit.setting(.any, in: exact), query)

        let week = SearchQueryForm.datePresets.first { $0.when == .inLast && $0.unit == .weeks }!
        let dated = SearchQueryEdit.settingDate(week, in: "network after:2026-10-01 older:2m repo:Kode")
        XCTAssertEqual(dated, "network repo:Kode newer:1w")
        XCTAssertEqual(SearchQueryEdit.datePreset(of: dated), week)
        XCTAssertEqual(SearchQueryEdit.settingDate(nil, in: dated), "network repo:Kode")

        XCTAssertEqual(SearchQueryEdit.settingProject("Yap ADMIN", in: "network repo:Kode"), "network repo:\"Yap ADMIN\"")
        XCTAssertEqual(SearchQueryEdit.settingProject(nil, in: "network repo: Kode older:1m"), "network older:1m")
        XCTAssertEqual(SearchQueryEdit.settingSideChats(true, in: "network"), "network #side")
        XCTAssertEqual(SearchQueryEdit.settingSideChats(false, in: "network #side"), "network")

        // Operators the bar has no menu for stay as typed until a match mode is chosen.
        XCTAssertEqual(SearchQueryEdit.match(of: "alpha OR beta"), .any)
        XCTAssertEqual(SearchQueryEdit.setting(.all, in: "alpha OR beta"), "alpha AND beta")
        XCTAssertEqual(SearchQueryEdit.setting(.all, in: "older:1m"), "older:1m")
        XCTAssertEqual(SearchQueryEdit.setting(.all, in: "\"open quote"), "\"open quote")
    }

    func testAllWordsIsReadOnlyFromPlainWordsJoinedByAnd() {
        XCTAssertEqual(RankedSearch.allWords("network AND printer"), ["network", "printer"])
        XCTAssertEqual(RankedSearch.allWords("a AND b AND c"), ["a", "b", "c"])
        XCTAssertNil(RankedSearch.allWords("network printer"))
        XCTAssertNil(RankedSearch.allWords("network OR printer"))
        XCTAssertNil(RankedSearch.allWords("network AND \"laser printer\""))
        XCTAssertNil(RankedSearch.allWords("network and printer"))
        XCTAssertEqual(RankedSearch.wordQueries(["network", "printer"], prefix: true), ["\"network\"", "\"printer\"*"])
        XCTAssertEqual(RankedSearch.wordQueries(["network", "pr"], prefix: true), ["\"network\"", "\"pr\""])
    }
}

