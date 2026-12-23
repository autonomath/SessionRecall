import AppKit
import Foundation
import SQLite3

/// Shared helpers for resume-related preferences.
enum ResumePreferenceHelpers {
    /// Reads the iTerm preference for an agent, inheriting from Claude/Codex
    /// when the agent's own key has never been explicitly set.
    static func resolvePreferITerm(ownKey: String, defaults: UserDefaults = .standard) -> Bool {
        if let explicit = defaults.object(forKey: ownKey) as? Bool {
            return explicit
        }
        let claudeITerm = defaults.object(forKey: ClaudeResumeSettings.Keys.preferITerm) as? Bool ?? false
        let codexITerm = (defaults.string(forKey: CodexResumeSettings.Keys.defaultLaunchMode) == CodexLaunchMode.iterm.rawValue)
        return claudeITerm || codexITerm
    }

    static let terminalKindKey = "AgentSessionsResumeTerminalKind"

    /// Reads the shared terminal kind preference, migrating from legacy preferITerm booleans on first read.
    static func resolveTerminalKind(defaults: UserDefaults = .standard) -> TerminalKind {
        if let raw = defaults.string(forKey: terminalKindKey),
           let kind = TerminalKind(rawValue: raw) {
            return kind
        }
        // Migration: if any agent had preferITerm=true, default to .iterm2; else .terminalApp
        let claudeITerm = defaults.object(forKey: ClaudeResumeSettings.Keys.preferITerm) as? Bool ?? false
        let codexITerm = (defaults.string(forKey: CodexResumeSettings.Keys.defaultLaunchMode) == CodexLaunchMode.iterm.rawValue)
        return (claudeITerm || codexITerm) ? .iterm2 : .terminalApp
    }

    static func setTerminalKind(_ kind: TerminalKind, defaults: UserDefaults = .standard) {
        defaults.set(kind.rawValue, forKey: terminalKindKey)
    }
}

// MARK: - Return / Double-Click Open Action Settings & Policy

enum SessionOpenBehavior: String, CaseIterable, Identifiable {
    case openOrResume
    case copyResumeCommand
    case disabled

    var id: String { rawValue }

    var title: String {
        switch self {
        case .openOrResume:
            return String(localized: "Open or resume in agent",
                          comment: "Settings, General: Return and double-click open or resume the session in its agent.")
        case .copyResumeCommand:
            return String(localized: "Copy resume command",
                          comment: "Settings, General: Return and double-click copy the session's CLI resume command.")
        case .disabled:
            return String(localized: "Do nothing (browse only)",
                          comment: "Settings, General: Return and double-click do not open or launch anything.")
        }
    }
}

enum CodexOpenTarget: String, CaseIterable, Identifiable {
    case automatic
    case codexDesktop
    case terminal
    case t3Code

    var id: String { rawValue }

    var title: String {
        switch self {
        case .automatic:
            return String(localized: "Auto (origin app)",
                          comment: "Settings, General: automatically open sessions in the app where they originated.")
        case .codexDesktop:
            return String(localized: "Codex Desktop",
                          comment: "Settings, General: open Codex sessions in the Codex Desktop app.")
        case .terminal:
            return String(localized: "Terminal CLI",
                          comment: "Settings, General: resume sessions in the configured terminal application.")
        case .t3Code:
            return String(localized: "T3 Code",
                          comment: "Settings, General: open sessions in the T3 Code desktop app.")
        }
    }
}

enum ClaudeOpenTarget: String, CaseIterable, Identifiable {
    case automatic
    case terminal
    case vsCode
    case claudeDesktop
    case t3Code

    var id: String { rawValue }

    var title: String {
        switch self {
        case .automatic:
            return String(localized: "Auto (origin app)",
                          comment: "Settings, General: automatically open sessions in the app where they originated.")
        case .terminal:
            return String(localized: "Terminal CLI",
                          comment: "Settings, General: resume sessions in the configured terminal application.")
        case .vsCode:
            return String(localized: "VS Code",
                          comment: "Settings, General: open Claude Code sessions in Visual Studio Code.")
        case .claudeDesktop:
            return String(localized: "Claude Desktop",
                          comment: "Settings, General: open Claude sessions in the Claude Desktop app.")
        case .t3Code:
            return String(localized: "T3 Code",
                          comment: "Settings, General: open sessions in the T3 Code desktop app.")
        }
    }
}

enum CursorOpenTarget: String, CaseIterable, Identifiable {
    case automatic
    case cursorApp
    case terminal

    var id: String { rawValue }

    var title: String {
        switch self {
        case .automatic:
            return String(localized: "Auto (CLI / Cursor app)",
                          comment: "Settings, General: resume Cursor CLI sessions in Terminal or open Cursor app otherwise.")
        case .cursorApp:
            return String(localized: "Cursor app",
                          comment: "Settings, General: open Cursor sessions in the Cursor desktop app.")
        case .terminal:
            return String(localized: "Terminal CLI",
                          comment: "Settings, General: resume sessions in the configured terminal application.")
        }
    }
}

enum OpenCodeOpenTarget: String, CaseIterable, Identifiable {
    case terminal
    case openCodeApp

    var id: String { rawValue }

    var title: String {
        switch self {
        case .terminal:
            return String(localized: "Terminal CLI",
                          comment: "Settings, General: resume sessions in the configured terminal application.")
        case .openCodeApp:
            return String(localized: "OpenCode app",
                          comment: "Settings, General: open OpenCode sessions in the OpenCode desktop app.")
        }
    }
}

enum AgentDesktopBundleID {
    static let codex = "com.openai.codex"
    static let claude = "com.anthropic.claudefordesktop"
    static let antigravity = "com.google.antigravity"
    static let cursor = "com.todesktop.230313mzl4w4u92"
    static let openCode = "ai.opencode.desktop"
    static let t3Code = "com.t3tools.t3code"
}

struct SessionOpenConfig: Equatable {
    var behavior: SessionOpenBehavior
    var codexTarget: CodexOpenTarget
    var claudeTarget: ClaudeOpenTarget
    var cursorTarget: CursorOpenTarget
    var openCodeTarget: OpenCodeOpenTarget

    static let `default` = SessionOpenConfig(
        behavior: .openOrResume,
        codexTarget: .automatic,
        claudeTarget: .automatic,
        cursorTarget: .automatic,
        openCodeTarget: .terminal
    )

    static func current(defaults: UserDefaults = .standard) -> SessionOpenConfig {
        SessionOpenConfig(
            behavior: defaults.string(forKey: PreferencesKey.OpenAction.behavior).flatMap(SessionOpenBehavior.init(rawValue:)) ?? .openOrResume,
            codexTarget: defaults.string(forKey: PreferencesKey.OpenAction.codexTarget).flatMap(CodexOpenTarget.init(rawValue:)) ?? .automatic,
            claudeTarget: defaults.string(forKey: PreferencesKey.OpenAction.claudeTarget).flatMap(ClaudeOpenTarget.init(rawValue:)) ?? .automatic,
            cursorTarget: defaults.string(forKey: PreferencesKey.OpenAction.cursorTarget).flatMap(CursorOpenTarget.init(rawValue:)) ?? .automatic,
            openCodeTarget: defaults.string(forKey: PreferencesKey.OpenAction.openCodeTarget).flatMap(OpenCodeOpenTarget.init(rawValue:)) ?? .terminal
        )
    }
}

struct SessionOpenEnvironment: Equatable, Sendable {
    var isCodexDesktopInstalled: Bool
    var isT3CodeInstalled: Bool
    var isCursorAppInstalled: Bool
    var isOpenCodeAppInstalled: Bool
    var isVSCodeInstalled: Bool

    static let defaultAssumed = SessionOpenEnvironment(
        isCodexDesktopInstalled: true,
        isT3CodeInstalled: false,
        isCursorAppInstalled: false,
        isOpenCodeAppInstalled: false,
        isVSCodeInstalled: false
    )
}

/// Caches LaunchServices lookups for companion agent desktop apps so row actions
/// and context menus never block SwiftUI table updates with synchronous probes.
@MainActor
final class InstalledAgentAppsCache {
    static let shared = InstalledAgentAppsCache()

    private(set) var environment: SessionOpenEnvironment = .defaultAssumed
    private var lastRefreshedAt: Date?
    private var refreshInFlight = false

    func refreshIfStale(maxAge: TimeInterval = 60) {
        if let lastRefreshedAt, Date().timeIntervalSince(lastRefreshedAt) < maxAge {
            return
        }
        refresh()
    }

    func refresh() {
        guard !refreshInFlight else { return }
        refreshInFlight = true
        Task.detached(priority: .utility) {
            let ws = NSWorkspace.shared
            let snapshot = SessionOpenEnvironment(
                isCodexDesktopInstalled: ws.urlForApplication(withBundleIdentifier: AgentDesktopBundleID.codex) != nil,
                isT3CodeInstalled: ws.urlForApplication(withBundleIdentifier: AgentDesktopBundleID.t3Code) != nil,
                isCursorAppInstalled: ws.urlForApplication(withBundleIdentifier: AgentDesktopBundleID.cursor) != nil,
                isOpenCodeAppInstalled: ws.urlForApplication(withBundleIdentifier: AgentDesktopBundleID.openCode) != nil,
                isVSCodeInstalled: ClaudeVSCodeLauncher.editors.contains { ws.urlForApplication(withBundleIdentifier: $0.bundleIdentifier) != nil }
            )
            await MainActor.run {
                self.environment = snapshot
                self.lastRefreshedAt = Date()
                self.refreshInFlight = false
            }
        }
    }
}

/// Lightweight, read-only, mtime-cached lookup for provider session IDs managed by T3 Code
/// (`~/.t3/userdata/statev2.sqlite`). All SQLite reads run off-main; main-thread queries are O(1).
final class T3CodeSessionLookup: @unchecked Sendable {
    static let shared = T3CodeSessionLookup()

    private let lock = NSLock()
    private var cachedProviderIDs: Set<String> = []
    private var lastStatSignature: (mtime: TimeInterval, size: Int64)?
    private var refreshInFlight = false

    static var defaultDatabasePath: String {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".t3/userdata/statev2.sqlite", isDirectory: false)
            .path
    }

    func refreshIfNeeded(databasePath: String = T3CodeSessionLookup.defaultDatabasePath) {
        lock.lock()
        if refreshInFlight {
            lock.unlock()
            return
        }
        refreshInFlight = true
        let previousStat = lastStatSignature
        lock.unlock()

        Task.detached(priority: .utility) {
            let currentStat = Self.fileSignature(at: databasePath)
            let updatedIDs: Set<String>?
            if let currentStat {
                if previousStat == nil || previousStat!.mtime != currentStat.mtime || previousStat!.size != currentStat.size {
                    updatedIDs = Self.loadProviderSessionIDs(fromDatabaseAt: databasePath)
                } else {
                    updatedIDs = nil
                }
            } else {
                updatedIDs = []
            }

            self.lock.lock()
            if let updatedIDs {
                self.cachedProviderIDs = updatedIDs
            }
            self.lastStatSignature = currentStat
            self.refreshInFlight = false
            self.lock.unlock()
        }
    }

    func isT3CodeSession(_ session: Session) -> Bool {
        if let orig = session.codexOriginator?.lowercased(), orig.contains("t3code") {
            return true
        }
        if session.filePath.contains("/.t3/") {
            return true
        }
        var candidateIDs: [String] = []
        switch session.source {
        case .codex:
            if let id = session.codexInternalSessionID ?? session.codexFilenameUUID {
                candidateIDs.append(id.lowercased())
            }
        case .claude:
            if let id = ClaudeSessionIDHelper.deriveSessionID(from: session) {
                candidateIDs.append(id.lowercased())
            }
        default:
            break
        }
        guard !candidateIDs.isEmpty else { return false }
        lock.lock()
        let ids = cachedProviderIDs
        lock.unlock()
        return candidateIDs.contains(where: { ids.contains($0) })
    }

    private static func fileSignature(at path: String) -> (mtime: TimeInterval, size: Int64)? {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: path),
              let modDate = attrs[.modificationDate] as? Date,
              let size = attrs[.size] as? NSNumber else {
            return nil
        }
        return (modDate.timeIntervalSince1970, size.int64Value)
    }

    /// Pure read-only SQLite reader exposed for unit tests. Extracts provider session/thread
    /// UUIDs from T3 Code's `provider_session_runtime` and `projection_thread_sessions` tables.
    static func loadProviderSessionIDs(fromDatabaseAt path: String) -> Set<String> {
        guard FileManager.default.fileExists(atPath: path) else { return [] }
        var db: OpaquePointer?
        let flags = SQLITE_OPEN_READONLY | SQLITE_OPEN_NOMUTEX
        guard sqlite3_open_v2(path, &db, flags, nil) == SQLITE_OK, let db else {
            if let db { sqlite3_close(db) }
            return []
        }
        defer { sqlite3_close(db) }
        sqlite3_busy_timeout(db, 150)

        var result: Set<String> = []
        let queries = [
            """
            SELECT json_extract(resume_cursor_json, '$.threadId'),
                   json_extract(resume_cursor_json, '$.sessionId')
            FROM provider_session_runtime
            WHERE resume_cursor_json IS NOT NULL
            """,
            """
            SELECT provider_session_id, provider_thread_id
            FROM projection_thread_sessions
            WHERE provider_session_id IS NOT NULL OR provider_thread_id IS NOT NULL
            """
        ]

        for sql in queries {
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else {
                continue
            }
            defer { sqlite3_finalize(stmt) }
            while sqlite3_step(stmt) == SQLITE_ROW {
                for col in 0..<2 {
                    if let cStr = sqlite3_column_text(stmt, Int32(col)) {
                        let value = String(cString: cStr).trimmingCharacters(in: .whitespacesAndNewlines)
                        if !value.isEmpty {
                            result.insert(value.lowercased())
                        }
                    }
                }
            }
        }
        return result
    }
}

/// How a list row goes back to its chat; chosen by `SessionOpenPolicy.resolve(...)`.
enum RowOpenAction: Equatable {
    case codexDesktop
    case resume
    case focusTerminal
    case runningElsewhere
    case antigravityApp
    case claudeApp
    case vsCode
    case cursorApp
    case openCodeApp
    case t3CodeApp
    case copyResumeCommand
}

enum SessionOpenPolicy {
    struct Input {
        let source: SessionSource
        let isSideChat: Bool
        let isClaudeDesktop: Bool
        let isClaudeWorkflowSubagent: Bool
        let isAntigravityDesktop: Bool
        let isAntigravityCLI: Bool
        let isCursorACP: Bool
        let isT3CodeSession: Bool
        let canResume: Bool
        let canCopyResumeCommand: Bool
        let isLive: Bool
        let canFocusTerminal: Bool
    }

    static func resolve(
        input: Input,
        config: SessionOpenConfig,
        environment: SessionOpenEnvironment
    ) -> RowOpenAction? {
        switch config.behavior {
        case .disabled:
            return nil
        case .copyResumeCommand:
            return input.canCopyResumeCommand ? .copyResumeCommand : nil
        case .openOrResume:
            break
        }

        func terminalAction() -> RowOpenAction? {
            guard input.canResume else { return nil }
            if input.isLive {
                return input.canFocusTerminal ? .focusTerminal : .runningElsewhere
            }
            return .resume
        }

        switch input.source {
        case .codex:
            guard !input.isSideChat else { return nil }
            switch config.codexTarget {
            case .automatic:
                if input.isT3CodeSession, environment.isT3CodeInstalled {
                    return .t3CodeApp
                }
                if environment.isCodexDesktopInstalled {
                    return .codexDesktop
                }
                return terminalAction() ?? .codexDesktop
            case .codexDesktop:
                return .codexDesktop
            case .terminal:
                return terminalAction()
            case .t3Code:
                return .t3CodeApp
            }

        case .claude:
            guard !input.isClaudeWorkflowSubagent else { return nil }
            switch config.claudeTarget {
            case .automatic:
                if input.isClaudeDesktop { return .claudeApp }
                if input.isT3CodeSession, environment.isT3CodeInstalled { return .t3CodeApp }
                return terminalAction()
            case .terminal:
                guard !input.isClaudeDesktop else { return nil }
                return terminalAction()
            case .vsCode:
                return input.isClaudeDesktop ? .claudeApp : .vsCode
            case .claudeDesktop:
                return .claudeApp
            case .t3Code:
                return .t3CodeApp
            }

        case .cursor:
            switch config.cursorTarget {
            case .automatic:
                if !input.isCursorACP, let action = terminalAction() {
                    return action
                }
                return environment.isCursorAppInstalled ? .cursorApp : nil
            case .cursorApp:
                return .cursorApp
            case .terminal:
                guard !input.isCursorACP else { return nil }
                return terminalAction()
            }

        case .opencode:
            switch config.openCodeTarget {
            case .terminal:
                return terminalAction()
            case .openCodeApp:
                return .openCodeApp
            }

        case .antigravity:
            if input.isT3CodeSession, environment.isT3CodeInstalled {
                return .t3CodeApp
            }
            if input.isAntigravityDesktop { return .antigravityApp }
            guard input.isAntigravityCLI else { return nil }
            return terminalAction()

        case .copilot, .hermes, .pi, .kimi, .grok, .qwen, .devin, .fx, .droid, .openclaw, .cline, .deepseekHarness:
            return terminalAction()
        }
    }
}
