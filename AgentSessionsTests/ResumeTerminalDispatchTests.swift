// AgentSessionsLogicTests/ResumeTerminalDispatchTests.swift
import SQLite3
import XCTest
@testable import AgentSessions

final class ResumeTerminalDispatchTests: XCTestCase {

    var defaults: UserDefaults!

    override func setUp() {
        super.setUp()
        defaults = UserDefaults(suiteName: "ResumeTerminalDispatchTests")
        XCTAssertNotNil(defaults, "Failed to create isolated UserDefaults suite")
        defaults.removePersistentDomain(forName: "ResumeTerminalDispatchTests")
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: "ResumeTerminalDispatchTests")
        super.tearDown()
    }

    // MARK: - resolveTerminalKind

    func testDefaultsToTerminalAppWhenNothingSet() {
        let kind = ResumePreferenceHelpers.resolveTerminalKind(defaults: defaults)
        XCTAssertEqual(kind, .terminalApp)
    }

    func testReadsStoredTerminalKind() {
        defaults.set(TerminalKind.warp.rawValue, forKey: ResumePreferenceHelpers.terminalKindKey)
        let kind = ResumePreferenceHelpers.resolveTerminalKind(defaults: defaults)
        XCTAssertEqual(kind, .warp)
    }

    func testReadsStoredWarpPreview() {
        defaults.set(TerminalKind.warpPreview.rawValue, forKey: ResumePreferenceHelpers.terminalKindKey)
        let kind = ResumePreferenceHelpers.resolveTerminalKind(defaults: defaults)
        XCTAssertEqual(kind, .warpPreview)
    }

    func testReadsStoredGhostty() {
        defaults.set(TerminalKind.ghostty.rawValue, forKey: ResumePreferenceHelpers.terminalKindKey)
        let kind = ResumePreferenceHelpers.resolveTerminalKind(defaults: defaults)
        XCTAssertEqual(kind, .ghostty)
    }

    func testMigratesFromClaudePreferITermTrue() {
        defaults.set(true, forKey: ClaudeResumeSettings.Keys.preferITerm)
        let kind = ResumePreferenceHelpers.resolveTerminalKind(defaults: defaults)
        XCTAssertEqual(kind, .iterm2)
    }

    func testMigratesFromClaudePreferITermFalse() {
        defaults.set(false, forKey: ClaudeResumeSettings.Keys.preferITerm)
        let kind = ResumePreferenceHelpers.resolveTerminalKind(defaults: defaults)
        XCTAssertEqual(kind, .terminalApp)
    }

    func testMigratesFromCodexITermLaunchMode() {
        defaults.set(CodexLaunchMode.iterm.rawValue, forKey: CodexResumeSettings.Keys.defaultLaunchMode)
        let kind = ResumePreferenceHelpers.resolveTerminalKind(defaults: defaults)
        XCTAssertEqual(kind, .iterm2)
    }

    func testStoredKindTakesPriorityOverMigration() {
        defaults.set(true, forKey: ClaudeResumeSettings.Keys.preferITerm)
        defaults.set(TerminalKind.warp.rawValue, forKey: ResumePreferenceHelpers.terminalKindKey)
        let kind = ResumePreferenceHelpers.resolveTerminalKind(defaults: defaults)
        XCTAssertEqual(kind, .warp)
    }

    // MARK: - setTerminalKind

    func testSetTerminalKindPersists() {
        ResumePreferenceHelpers.setTerminalKind(.warpPreview, defaults: defaults)
        let raw = defaults.string(forKey: ResumePreferenceHelpers.terminalKindKey)
        XCTAssertEqual(raw, TerminalKind.warpPreview.rawValue)
    }

    func testSetThenResolveRoundTrip() {
        ResumePreferenceHelpers.setTerminalKind(.iterm2, defaults: defaults)
        XCTAssertEqual(ResumePreferenceHelpers.resolveTerminalKind(defaults: defaults), .iterm2)

        ResumePreferenceHelpers.setTerminalKind(.warp, defaults: defaults)
        XCTAssertEqual(ResumePreferenceHelpers.resolveTerminalKind(defaults: defaults), .warp)
    }

    // MARK: - SessionOpenConfig & SessionOpenPolicy

    private func makeInput(
        source: SessionSource,
        isSideChat: Bool = false,
        isClaudeDesktop: Bool = false,
        isClaudeWorkflowSubagent: Bool = false,
        isAntigravityDesktop: Bool = false,
        isAntigravityCLI: Bool = false,
        isCursorACP: Bool = false,
        isT3CodeSession: Bool = false,
        canResume: Bool = true,
        canCopyResumeCommand: Bool = true,
        isLive: Bool = false,
        canFocusTerminal: Bool = false
    ) -> SessionOpenPolicy.Input {
        SessionOpenPolicy.Input(
            source: source,
            isSideChat: isSideChat,
            isClaudeDesktop: isClaudeDesktop,
            isClaudeWorkflowSubagent: isClaudeWorkflowSubagent,
            isAntigravityDesktop: isAntigravityDesktop,
            isAntigravityCLI: isAntigravityCLI,
            isCursorACP: isCursorACP,
            isT3CodeSession: isT3CodeSession,
            canResume: canResume,
            canCopyResumeCommand: canCopyResumeCommand,
            isLive: isLive,
            canFocusTerminal: canFocusTerminal
        )
    }

    private let allInstalled = SessionOpenEnvironment(
        isCodexDesktopInstalled: true,
        isT3CodeInstalled: true,
        isCursorAppInstalled: true,
        isOpenCodeAppInstalled: true,
        isVSCodeInstalled: true
    )

    func testSessionOpenConfigDefaultsAndPersistence() {
        XCTAssertEqual(SessionOpenConfig.current(defaults: defaults), .default)

        defaults.set(SessionOpenBehavior.copyResumeCommand.rawValue, forKey: PreferencesKey.OpenAction.behavior)
        defaults.set(CodexOpenTarget.terminal.rawValue, forKey: PreferencesKey.OpenAction.codexTarget)
        defaults.set(ClaudeOpenTarget.vsCode.rawValue, forKey: PreferencesKey.OpenAction.claudeTarget)
        defaults.set(CursorOpenTarget.cursorApp.rawValue, forKey: PreferencesKey.OpenAction.cursorTarget)
        defaults.set(OpenCodeOpenTarget.openCodeApp.rawValue, forKey: PreferencesKey.OpenAction.openCodeTarget)

        let loaded = SessionOpenConfig.current(defaults: defaults)
        XCTAssertEqual(loaded.behavior, .copyResumeCommand)
        XCTAssertEqual(loaded.codexTarget, .terminal)
        XCTAssertEqual(loaded.claudeTarget, .vsCode)
        XCTAssertEqual(loaded.cursorTarget, .cursorApp)
        XCTAssertEqual(loaded.openCodeTarget, .openCodeApp)
    }

    func testDisabledAndCopyResumeCommandBehaviorsApplyAcrossHarnesses() {
        var disabled = SessionOpenConfig.default
        disabled.behavior = .disabled
        XCTAssertNil(SessionOpenPolicy.resolve(input: makeInput(source: .codex), config: disabled, environment: allInstalled))
        XCTAssertNil(SessionOpenPolicy.resolve(input: makeInput(source: .claude), config: disabled, environment: allInstalled))

        var copyOnly = SessionOpenConfig.default
        copyOnly.behavior = .copyResumeCommand
        XCTAssertEqual(
            SessionOpenPolicy.resolve(input: makeInput(source: .codex, canCopyResumeCommand: true), config: copyOnly, environment: allInstalled),
            .copyResumeCommand
        )
        XCTAssertNil(
            SessionOpenPolicy.resolve(input: makeInput(source: .antigravity, isAntigravityDesktop: true, canCopyResumeCommand: false), config: copyOnly, environment: allInstalled)
        )
    }

    func testCodexOpenTargetRoutingAndT3CodeDetection() {
        // Default auto: normal Codex -> Codex Desktop
        XCTAssertEqual(
            SessionOpenPolicy.resolve(input: makeInput(source: .codex), config: .default, environment: allInstalled),
            .codexDesktop
        )
        // Auto + T3 Code session + T3 Code installed -> T3 Code
        XCTAssertEqual(
            SessionOpenPolicy.resolve(input: makeInput(source: .codex, isT3CodeSession: true), config: .default, environment: allInstalled),
            .t3CodeApp
        )
        // Auto when Codex Desktop not installed -> falls back to Terminal resume
        var noCodexApp = allInstalled
        noCodexApp.isCodexDesktopInstalled = false
        XCTAssertEqual(
            SessionOpenPolicy.resolve(input: makeInput(source: .codex), config: .default, environment: noCodexApp),
            .resume
        )
        // Explicit Terminal CLI target (including live iTerm focus)
        var codexTerminal = SessionOpenConfig.default
        codexTerminal.codexTarget = .terminal
        XCTAssertEqual(
            SessionOpenPolicy.resolve(input: makeInput(source: .codex, isLive: true, canFocusTerminal: true), config: codexTerminal, environment: allInstalled),
            .focusTerminal
        )
        XCTAssertEqual(
            SessionOpenPolicy.resolve(input: makeInput(source: .codex), config: codexTerminal, environment: allInstalled),
            .resume
        )
        // Explicit T3 Code target
        var codexT3 = SessionOpenConfig.default
        codexT3.codexTarget = .t3Code
        XCTAssertEqual(
            SessionOpenPolicy.resolve(input: makeInput(source: .codex), config: codexT3, environment: allInstalled),
            .t3CodeApp
        )
        // Side chat always returns nil
        XCTAssertNil(
            SessionOpenPolicy.resolve(input: makeInput(source: .codex, isSideChat: true), config: .default, environment: allInstalled)
        )
    }

    func testClaudeOpenTargetRouting() {
        // Auto: CLI -> resume / live focus; Desktop -> Claude Desktop; T3 -> T3 Code
        XCTAssertEqual(
            SessionOpenPolicy.resolve(input: makeInput(source: .claude), config: .default, environment: allInstalled),
            .resume
        )
        XCTAssertEqual(
            SessionOpenPolicy.resolve(input: makeInput(source: .claude, isClaudeDesktop: true), config: .default, environment: allInstalled),
            .claudeApp
        )
        XCTAssertEqual(
            SessionOpenPolicy.resolve(input: makeInput(source: .claude, isT3CodeSession: true), config: .default, environment: allInstalled),
            .t3CodeApp
        )
        // Explicit VS Code target opens VS Code for CLI, Claude Desktop for Desktop sessions
        var claudeVSCode = SessionOpenConfig.default
        claudeVSCode.claudeTarget = .vsCode
        XCTAssertEqual(
            SessionOpenPolicy.resolve(input: makeInput(source: .claude), config: claudeVSCode, environment: allInstalled),
            .vsCode
        )
        XCTAssertEqual(
            SessionOpenPolicy.resolve(input: makeInput(source: .claude, isClaudeDesktop: true), config: claudeVSCode, environment: allInstalled),
            .claudeApp
        )
        // Explicit T3 Code target
        var claudeT3 = SessionOpenConfig.default
        claudeT3.claudeTarget = .t3Code
        XCTAssertEqual(
            SessionOpenPolicy.resolve(input: makeInput(source: .claude), config: claudeT3, environment: allInstalled),
            .t3CodeApp
        )
        // Workflow subagents never open
        XCTAssertNil(
            SessionOpenPolicy.resolve(input: makeInput(source: .claude, isClaudeWorkflowSubagent: true), config: claudeVSCode, environment: allInstalled)
        )
    }

    func testCursorAndOpenCodeOpenTargetRouting() {
        // Cursor auto: CLI -> resume; ACP -> Cursor app when installed
        XCTAssertEqual(
            SessionOpenPolicy.resolve(input: makeInput(source: .cursor), config: .default, environment: allInstalled),
            .resume
        )
        XCTAssertEqual(
            SessionOpenPolicy.resolve(input: makeInput(source: .cursor, isCursorACP: true, canResume: false), config: .default, environment: allInstalled),
            .cursorApp
        )
        var cursorApp = SessionOpenConfig.default
        cursorApp.cursorTarget = .cursorApp
        XCTAssertEqual(
            SessionOpenPolicy.resolve(input: makeInput(source: .cursor), config: cursorApp, environment: allInstalled),
            .cursorApp
        )
        // OpenCode: default Terminal vs OpenCode app
        XCTAssertEqual(
            SessionOpenPolicy.resolve(input: makeInput(source: .opencode), config: .default, environment: allInstalled),
            .resume
        )
        var ocApp = SessionOpenConfig.default
        ocApp.openCodeTarget = .openCodeApp
        XCTAssertEqual(
            SessionOpenPolicy.resolve(input: makeInput(source: .opencode), config: ocApp, environment: allInstalled),
            .openCodeApp
        )
    }

    func testT3CodeSessionLookupLoadsProviderIDsFromSQLite() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("t3-lookup-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let dbPath = dir.appendingPathComponent("statev2.sqlite").path

        var db: OpaquePointer?
        XCTAssertEqual(sqlite3_open(dbPath, &db), SQLITE_OK)
        defer { if let db { sqlite3_close(db) } }

        let schema = """
        CREATE TABLE provider_session_runtime (thread_id TEXT PRIMARY KEY, resume_cursor_json TEXT);
        CREATE TABLE projection_thread_sessions (thread_id TEXT PRIMARY KEY, provider_session_id TEXT, provider_thread_id TEXT);
        INSERT INTO provider_session_runtime VALUES ('t1', '{"threadId":"01A2678E-62B6-7243-91A7-62F08D66F2C0"}');
        INSERT INTO provider_session_runtime VALUES ('t2', '{"sessionId":"claude-sess-42"}');
        INSERT INTO projection_thread_sessions VALUES ('t3', 'legacy-sess-99', 'legacy-thread-77');
        """
        XCTAssertEqual(sqlite3_exec(db, schema, nil, nil, nil), SQLITE_OK)

        let ids = T3CodeSessionLookup.loadProviderSessionIDs(fromDatabaseAt: dbPath)
        XCTAssertTrue(ids.contains("01a2678e-62b6-7243-91a7-62f08d66f2c0"))
        XCTAssertTrue(ids.contains("claude-sess-42"))
        XCTAssertTrue(ids.contains("legacy-sess-99"))
        XCTAssertTrue(ids.contains("legacy-thread-77"))
    }
}
