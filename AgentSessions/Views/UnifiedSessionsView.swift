import SwiftUI
import AppKit

/// Display mapping for subagent-type badges. Keeps long internal type names
/// (e.g. "workflow-subagent") short in the session list.
enum WorkflowSubagentBadge {
    static func displayLabel(for agentType: String) -> String {
        agentType == Session.claudeWorkflowSubagentType ? "workflow" : agentType
    }
}

enum UnifiedTableSelectionPolicy {
    static func shouldClearCanonicalSelectionOnTableDeselection(
        isDatasetChurning: Bool,
        currentSelectionID: String?,
        visibleRowIDs: Set<String>
    ) -> Bool {
        guard !isDatasetChurning else { return false }
        guard let currentSelectionID else { return false }
        return visibleRowIDs.contains(currentSelectionID)
    }

    /// The Table should mirror the canonical `selection` whenever that id is
    /// actually present in the rows currently on screen. Busy/churn state must
    /// NOT hide a selection that is genuinely still there — doing so caused the
    /// native highlight to flicker off and on during every live-session
    /// republish. Only hide it when the id is genuinely absent from the row
    /// set (e.g. mid hierarchy-rebuild before `cachedRows` catches up), which
    /// is what originally motivated this gate: avoid the Table trying to
    /// scroll/highlight a row that doesn't exist yet.
    static func shouldExposeCanonicalSelectionToTable(
        selectionPresentInRows: Bool
    ) -> Bool {
        selectionPresentInRows
    }

    static func shouldReconcileIndexingCompletion(
        selectionID: String?,
        visibleRowIDs: Set<String>,
        sourceSessionsEmpty: Bool,
        cachedRowsEmpty: Bool
    ) -> Bool {
        if let selectionID, !visibleRowIDs.contains(selectionID) {
            return true
        }
        return sourceSessionsEmpty && !cachedRowsEmpty
    }

    static func shouldReplaceMissingSelection(
        hierarchyBrowsing: Bool,
        refreshBusy: Bool,
        hasUserManuallySelected: Bool,
        datasetChurning: Bool
    ) -> Bool {
        guard !datasetChurning else { return false }
        return !(hierarchyBrowsing && refreshBusy && hasUserManuallySelected)
    }

    /// Computes the automatic default selection for the session list.
    /// - When nothing is selected and the user has not manually selected/cleared a row,
    ///   selects `firstRowID`.
    /// - While initial launch is still settling (`isInitialLaunchSettling`) and the user
    ///   is browsing newest-first without an active search, promotes an automatic selection
    ///   to `firstRowID` so slower providers or incremental launch scans replace an older
    ///   early-finishing provider's row with the actual latest conversation.
    /// - Never overrides a manual selection, a search result, a custom sort order, or any
    ///   selection after initial launch has settled.
    static func defaultSelectionCandidate(
        currentSelectionID: String?,
        firstRowID: String?,
        hasUserManuallySelected: Bool,
        isInitialLaunchSettling: Bool,
        isSearching: Bool,
        isSortedByLatestFirst: Bool
    ) -> String? {
        guard !hasUserManuallySelected, let firstRowID else { return nil }
        if currentSelectionID == nil {
            return firstRowID
        }
        guard isInitialLaunchSettling,
              !isSearching,
              isSortedByLatestFirst,
              currentSelectionID != firstRowID else {
            return nil
        }
        return firstRowID
    }
}

enum SearchFieldKeyboardPolicy {
    enum ReturnAction: Equatable {
        case runSearch
        case openSelected
    }

    /// Computes the next selected row ID and index when stepping with Up (-1) or Down (+1)
    /// while focus stays in the search field.
    static func nextSelection(
        in rowIDs: [String],
        currentSelectionID: String?,
        delta: Int
    ) -> (id: String, index: Int)? {
        guard !rowIDs.isEmpty else { return nil }
        if let current = currentSelectionID, let index = rowIDs.firstIndex(of: current) {
            let nextIndex = min(max(index + delta, 0), rowIDs.count - 1)
            return (rowIDs[nextIndex], nextIndex)
        }
        let fallbackIndex = delta >= 0 ? 0 : rowIDs.count - 1
        return (rowIDs[fallbackIndex], fallbackIndex)
    }

    /// Decides whether pressing Return in the search field flushes/runs a search or opens
    /// the selected conversation in its target app/terminal.
    static func returnAction(
        fieldText: String,
        appliedQuery: String,
        hasOpenableRow: Bool,
        forceDeepSearch: Bool
    ) -> ReturnAction {
        if forceDeepSearch { return .runSearch }
        let trimmedField = fieldText.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedApplied = appliedQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedField != trimmedApplied {
            return .runSearch
        }
        return hasOpenableRow ? .openSelected : .runSearch
    }
}

enum UnifiedRowsStabilityPolicy {
    static func shouldHoldRowsDuringRunningSearch(
        isSearchRunning: Bool,
        nextRowsEmpty: Bool,
        showActiveSessionsOnly: Bool,
        cachedRowsEmpty: Bool
    ) -> Bool {
        guard isSearchRunning else { return false }
        guard nextRowsEmpty else { return false }
        guard !showActiveSessionsOnly else { return false }
        guard !cachedRowsEmpty else { return false }
        return true
    }

    static func shouldHoldRowsDuringTransientEmptyRefresh(
        query: String,
        isSearchRunning: Bool,
        isDatasetChurning: Bool,
        isIndexing: Bool,
        nextRowsEmpty: Bool,
        showActiveSessionsOnly: Bool,
        cachedRowsEmpty: Bool,
        hasSelection: Bool
    ) -> Bool {
        guard query.isEmpty else { return false }
        guard !isSearchRunning else { return false }
        guard nextRowsEmpty else { return false }
        guard !showActiveSessionsOnly else { return false }
        guard !cachedRowsEmpty else { return false }
        guard hasSelection else { return false }
        return isDatasetChurning || isIndexing
    }
}

enum UnifiedSessionListEmptyState: Equatable {
    case indexing
    case updating
    case searching
    case failed
    case filtered
    case noSessions
}

enum UnifiedSessionListEmptyStatePolicy {
    static func indexingDetail(launchPhase: LaunchPhase) -> LocalizedStringResource? {
        guard launchPhase < .ready else { return nil }
        return launchPhase.statusDescription
    }

    static func state(
        hasRows: Bool,
        isIndexing: Bool,
        launchPhase: LaunchPhase,
        hasDisplayedSessions: Bool,
        indexingError: String?,
        isDatasetChurning: Bool,
        isSearchRunning: Bool,
        isFiltered: Bool
    ) -> UnifiedSessionListEmptyState? {
        guard !hasRows else { return nil }

        if launchPhase == .error || !(indexingError?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true) {
            return .failed
        }
        if isIndexing || launchPhase < .ready || !hasDisplayedSessions {
            return .indexing
        }
        if isDatasetChurning {
            return .updating
        }
        if isSearchRunning {
            return .searching
        }
        if isFiltered {
            return .filtered
        }
        return .noSessions
    }
}

enum SearchIndexingDisplayPolicy {
    static func footerStatusText(for progress: UnifiedSessionIndexer.SearchIndexingProgress) -> String {
        if progress.workTotal > 0 {
            if let percent = progress.percent {
                return String(
                    localized: "Indexing search \(progress.workProcessed)/\(progress.workTotal) (\(percent)%)…",
                    comment: "Footer progress while indexing sessions for full-text search."
                )
            }
            return String(
                localized: "Indexing search \(progress.workProcessed)/\(progress.workTotal)…",
                comment: "Footer progress while indexing sessions for full-text search without a percentage."
            )
        }
        return String(
            localized: "Indexing sessions for search…",
            comment: "Footer status while indexing sessions for full-text search."
        )
    }

    static func bannerCountText(for progress: UnifiedSessionIndexer.SearchIndexingProgress) -> String? {
        guard progress.workTotal > 0 else { return nil }
        if let percent = progress.percent {
            return String(
                localized: "\(progress.workProcessed) of \(progress.workTotal) (\(percent)%)",
                comment: "Banner progress count while indexing sessions for search."
            )
        }
        return String(
            localized: "\(progress.workProcessed) of \(progress.workTotal)",
            comment: "Banner progress count while indexing sessions for search without a percentage."
        )
    }
}

enum UnifiedTableIdentityPolicy {
    static func tableIdentity(columnLayoutID: UUID, reorderGeneration: Int) -> String {
        "unified-table-\(columnLayoutID.uuidString)-\(reorderGeneration)"
    }

    /// Above this many moved rows, force an O(n) Table rebuild rather than let SwiftUI
    /// diff the reorder. Measured: a full ~3,300-row re-sort (moved≈n) diffs in ~6.5s.
    /// Even under a pessimistic O(moved·n) cost model this bounds the diff-path worst case
    /// to roughly a few-hundred ms for a sub-threshold (moved<128) reorder on a 3,300-row
    /// list — a brief hitch, not a beachball — while preserving scroll position for those
    /// small/incidental reorders. A genuine column-header sort re-keys ~all rows
    /// (moved≈n ≫ 128), so it always takes the rebuild path.
    static let reorderRebuildThreshold = 128

    /// A *large* reorder = same membership, and enough rows moved that SwiftUI's move-diff
    /// (O(n^2)) would beachball. Only then is a full Table rebuild (new .id(), O(n)) worth
    /// its cost (loses scroll position). Small reorders (a few rows, or an incidental
    /// hierarchy regroup) and membership changes fall through to SwiftUI's cheap diff, which
    /// preserves scroll. The expensive Set-equality membership check runs only once the
    /// move count already crossed the threshold, so normal/idle updates pay just an O(n)
    /// scan with no allocation.
    static func isLargeReorder(old: [Session], new: [Session]) -> Bool {
        guard old.count == new.count, old.count > 1 else { return false }
        var moved = 0
        for i in 0..<old.count where old[i].id != new[i].id { moved += 1 }
        guard moved >= reorderRebuildThreshold else { return false }
        return Set(old.lazy.map(\.id)) == Set(new.lazy.map(\.id))
    }
}

enum UnifiedHierarchyCommandPolicy {
    static func parentIDForSelectedHierarchyChild(
        rowIDs: [String],
        rowMeta: [String: SubagentRowMeta],
        selectedID: String?
    ) -> String? {
        guard let selectedID,
              let selectedIndex = rowIDs.firstIndex(of: selectedID),
              selectedIndex > 0,
              rowMeta[selectedID]?.depth ?? 0 > 0 else {
            return nil
        }

        for index in stride(from: selectedIndex - 1, through: 0, by: -1) {
            let candidateID = rowIDs[index]
            let metadata = rowMeta[candidateID]
            if metadata?.depth == 0, metadata?.hasChildren == true {
                return candidateID
            }
        }
        return nil
    }
}

private extension Notification.Name {
    static let collapseInlineSearchIfEmpty = Notification.Name("UnifiedSessionsCollapseInlineSearchIfEmpty")
}

private enum CockpitNavigationUserInfoKey {
    static let source = "source"
    static let runtimeSessionID = "runtimeSessionID"
    static let logPath = "logPath"
    static let workingDirectory = "workingDirectory"
}

/// Proportional macOS typography for the session list table. Monospaced fonts are
/// reserved for code blocks and command strings in the transcript, not list prose.
enum SessionListTypography {
    static let titleFontSize: CGFloat = 13
    static let sideChatParentFontSize: CGFloat = 11.5
    static let excerptFontSize: CGFloat = 11.5
    static let alsoMatchesFontSize: CGFloat = 10.5
    static let metadataFontSize: CGFloat = 12
    static let worktreeFontSize: CGFloat = 10.5
    static let agentFontSize: CGFloat = 12
    static let badgeFontSize: CGFloat = 10
    static let childCountFontSize: CGFloat = 11
    static let inlineActionFontSize: CGFloat = 11

    static func titleFontWeight(hasExcerpt: Bool) -> Font.Weight {
        hasExcerpt ? .medium : .regular
    }

    static func titleFont(hasExcerpt: Bool) -> Font {
        .system(size: titleFontSize, weight: titleFontWeight(hasExcerpt: hasExcerpt))
    }

    static func agentFont(isSubagentRow: Bool) -> Font {
        .system(size: agentFontSize, weight: isSubagentRow ? .regular : .medium)
    }

    static let sideChatParentFont = Font.system(size: sideChatParentFontSize, weight: .regular)
    static let excerptFont = Font.system(size: excerptFontSize, weight: .regular)
    static let alsoMatchesFont = Font.system(size: alsoMatchesFontSize, weight: .regular)
    static let metadataFont = Font.system(size: metadataFontSize, weight: .regular)
    static let tabularMetadataFont = Font.system(size: metadataFontSize, weight: .regular).monospacedDigit()
    static let worktreeFont = Font.system(size: worktreeFontSize, weight: .regular)
    static let badgeFont = Font.system(size: badgeFontSize, weight: .medium)
    static let badgeEmphasizedFont = Font.system(size: badgeFontSize, weight: .semibold)
    static let childCountFont = Font.system(size: childCountFontSize, weight: .medium).monospacedDigit()
    static let inlineActionFont = Font.system(size: inlineActionFontSize, weight: .medium)

    /// Matching AppKit font for measuring Date/numeric column widths in tests and layout helpers.
    static var tabularMetadataNSFont: NSFont {
        NSFont.monospacedDigitSystemFont(ofSize: metadataFontSize, weight: .regular)
    }
}

private enum UnifiedSessionsStyle {
    static let selectionAccent = Color(hex: "007acc")
    static let timestampColor = Color(hex: "8E8E93")
    static let agentPillFill = Color(nsColor: .controlBackgroundColor)
    static let agentPillStroke = Color(nsColor: .separatorColor).opacity(0.35)
    static let agentTabFont = Font.system(size: 12, weight: .medium)
    static let agentDotSize: CGFloat = 8
    static let toolbarGroupSpacing: CGFloat = 12
    static let toolbarItemSpacing: CGFloat = 4
    static let toolbarButtonSize: CGFloat = 32
    static let toolbarIconSize: CGFloat = 16
    static let toolbarButtonCornerRadius: CGFloat = 8
    static let toolbarHoverOpacity: Double = 0.06
    static let toolbarIconFont = Font.system(size: 16, weight: .semibold)
    static let toolbarFocusRingColor = Color(nsColor: .keyboardFocusIndicatorColor)
}

/// Memoized relative/absolute strings for the Date column. `.help()` takes an eager
/// String (not a lazily-evaluated closure), so before this cache BOTH `Session.modifiedRelative`
/// (lock-guarded formatter) and the absolute `Date.FormatStyle` string were computed on every
/// body pass -- 2 formatter calls + a lock per visible row per render during fast scroll, even
/// though only one is shown at a time. Cached per (session id, session.modifiedAt, current
/// minute): the relative string only rolls over on minute boundaries, and the compound key
/// invalidates immediately if a session's modifiedAt actually changes (e.g. new activity),
/// so a cache hit is never stale. `NSCacheMemo` (LRUCache.swift) is the existing string-keyed
/// memoization wrapper used elsewhere (SessionTranscriptBuilder, ToolTextBlockNormalizer).
private enum DateCellStrings {
    private struct Cached { let minuteBucket: Int64; let relative: String; let absolute: String }
    private static let cache = NSCacheMemo<Cached>(countLimit: 4096)

    static func strings(for session: Session) -> (relative: String, absolute: String) {
        let bucket = Int64(Date().timeIntervalSinceReferenceDate / 60)
        let key = "\(session.id)|\(session.modifiedAt.timeIntervalSinceReferenceDate)" as NSString
        if let hit = cache.object(forKey: key), hit.minuteBucket == bucket {
            return (hit.relative, hit.absolute)
        }
        let relative = session.modifiedRelative
        let absolute = AppDateFormatting.dateTimeShort(session.modifiedAt)
        cache.setObject(Cached(minuteBucket: bucket, relative: relative, absolute: absolute), forKey: key)
        return (relative, absolute)
    }
}

private struct WindowKeyObserver: NSViewRepresentable {
    var onBecameKey: ((NSWindow) -> Void)?
    var onResignedKey: ((NSWindow) -> Void)?
    var onWillClose: ((NSWindow) -> Void)?

    func makeCoordinator() -> Coordinator {
        Coordinator(
            onBecameKey: onBecameKey,
            onResignedKey: onResignedKey,
            onWillClose: onWillClose
        )
    }

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async { [weak view] in
            context.coordinator.attach(to: view?.window)
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        context.coordinator.updateCallbacks(
            onBecameKey: onBecameKey,
            onResignedKey: onResignedKey,
            onWillClose: onWillClose
        )
        DispatchQueue.main.async { [weak nsView] in
            context.coordinator.attach(to: nsView?.window)
        }
    }

    final class Coordinator {
        private var onBecameKey: ((NSWindow) -> Void)?
        private var onResignedKey: ((NSWindow) -> Void)?
        private var onWillClose: ((NSWindow) -> Void)?
        private var window: NSWindow?
        private var becameKeyObserver: NSObjectProtocol?
        private var resignedKeyObserver: NSObjectProtocol?
        private var willCloseObserver: NSObjectProtocol?

        init(
            onBecameKey: ((NSWindow) -> Void)?,
            onResignedKey: ((NSWindow) -> Void)?,
            onWillClose: ((NSWindow) -> Void)?
        ) {
            self.onBecameKey = onBecameKey
            self.onResignedKey = onResignedKey
            self.onWillClose = onWillClose
        }

        deinit {
            detach()
        }

        func updateCallbacks(
            onBecameKey: ((NSWindow) -> Void)?,
            onResignedKey: ((NSWindow) -> Void)?,
            onWillClose: ((NSWindow) -> Void)?
        ) {
            self.onBecameKey = onBecameKey
            self.onResignedKey = onResignedKey
            self.onWillClose = onWillClose
        }

        func attach(to newWindow: NSWindow?) {
            guard let newWindow else { return }
            if window === newWindow { return }

            detach()
            window = newWindow

            becameKeyObserver = NotificationCenter.default.addObserver(
                forName: NSWindow.didBecomeKeyNotification,
                object: newWindow,
                queue: .main
            ) { [weak self] _ in
                guard let self, let window = self.window else { return }
                self.onBecameKey?(window)
            }

            resignedKeyObserver = NotificationCenter.default.addObserver(
                forName: NSWindow.didResignKeyNotification,
                object: newWindow,
                queue: .main
            ) { [weak self] _ in
                guard let self, let window = self.window else { return }
                self.onResignedKey?(window)
            }

            willCloseObserver = NotificationCenter.default.addObserver(
                forName: NSWindow.willCloseNotification,
                object: newWindow,
                queue: .main
            ) { [weak self] _ in
                guard let self, let window = self.window else { return }
                self.onWillClose?(window)
                self.detach()
            }

            if newWindow.isKeyWindow {
                DispatchQueue.main.async { [weak self, weak newWindow] in
                    guard let self, let window = newWindow else { return }
                    self.onBecameKey?(window)
                }
            }
        }

        private func detach() {
            if let observer = becameKeyObserver {
                NotificationCenter.default.removeObserver(observer)
            }
            if let observer = resignedKeyObserver {
                NotificationCenter.default.removeObserver(observer)
            }
            if let observer = willCloseObserver {
                NotificationCenter.default.removeObserver(observer)
            }
            becameKeyObserver = nil
            resignedKeyObserver = nil
            willCloseObserver = nil
            window = nil
        }
    }
}

struct UnifiedSessionsView: View {
    @ObservedObject var unified: UnifiedSessionIndexer
    /// Replaces twelve positional indexer properties. The concrete accessors below resolve
    /// through it; nothing about this view's observation changed except that eleven of the
    /// twelve indexers were never observed here to begin with (they were plain `let`s).
    let catalog: SessionProviderCatalog
    /// Antigravity stays an explicit `@ObservedObject` because the transcript
    /// overlay reads its unreadable-session state. Row-level preview staleness
    /// is observed only by the Antigravity refresh child in SessionTitleCell.
    @ObservedObject var antigravityIndexer: AntigravitySessionIndexer
    private var codexIndexer: SessionIndexer { catalog.indexer(.codex, as: SessionIndexer.self) }
    private var claudeIndexer: ClaudeSessionIndexer { catalog.indexer(.claude, as: ClaudeSessionIndexer.self) }
    private var opencodeIndexer: OpenCodeSessionIndexer { catalog.indexer(.opencode, as: OpenCodeSessionIndexer.self) }
    private var hermesIndexer: HermesSessionIndexer { catalog.indexer(.hermes, as: HermesSessionIndexer.self) }
    private var copilotIndexer: CopilotSessionIndexer { catalog.indexer(.copilot, as: CopilotSessionIndexer.self) }
    private var droidIndexer: DroidSessionIndexer { catalog.indexer(.droid, as: DroidSessionIndexer.self) }
    private var openclawIndexer: OpenClawSessionIndexer { catalog.indexer(.openclaw, as: OpenClawSessionIndexer.self) }
    private var cursorIndexer: CursorSessionIndexer { catalog.indexer(.cursor, as: CursorSessionIndexer.self) }
    private var piIndexer: PiSessionIndexer { catalog.indexer(.pi, as: PiSessionIndexer.self) }
    private var kimiIndexer: KimiSessionIndexer { catalog.indexer(.kimi, as: KimiSessionIndexer.self) }
    private var grokIndexer: GrokSessionIndexer { catalog.indexer(.grok, as: GrokSessionIndexer.self) }
    private var qwenIndexer: QwenSessionIndexer { catalog.indexer(.qwen, as: QwenSessionIndexer.self) }
    private var devinIndexer: DevinSessionIndexer { catalog.indexer(.devin, as: DevinSessionIndexer.self) }
    private var fxIndexer: FxSessionIndexer { catalog.indexer(.fx, as: FxSessionIndexer.self) }
    private var clineIndexer: ClineSessionIndexer { catalog.indexer(.cline, as: ClineSessionIndexer.self) }
    private var deepSeekHarnessIndexer: DeepSeekHarnessSessionIndexer {
        catalog.indexer(.deepseekHarness, as: DeepSeekHarnessSessionIndexer.self)
    }
    @EnvironmentObject var codexUsageModel: CodexUsageModel
    @EnvironmentObject var claudeUsageModel: ClaudeUsageModel
    @Environment(CodexActiveSessionsModel.self) var activeCodexSessions
    @EnvironmentObject var updaterController: UpdaterController
    @EnvironmentObject var columnVisibility: ColumnVisibilityStore
    @EnvironmentObject var onboardingCoordinator: OnboardingCoordinator
    /// Gates the Quota Meter card and scopes what activation may switch on — it
    /// reports Codex and Claude quota only.
    @State private var quotaMeterProviders = QuotaMeterProviderAvailability()
    @State private var topSlotAudienceReady = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var systemColorScheme
    @Environment(\.openWindow) private var openWindow

    let layoutMode: LayoutMode
    let analyticsReady: Bool
    let analyticsPhase: AnalyticsIndexPhase
    let analyticsIsStale: Bool
    let onToggleLayout: () -> Void

    @State private var selection: String?
    // Advances only when the 150ms selectionPropagationTask fires (or on
    // first population) — the transcript pane renders from THIS, not the raw
    // `selection`, so key-repeat scrubbing never re-renders/rebuilds the pane.
    // Row highlighting stays bound to `selection` directly (instant).
    @State private var settledSelection: String?
    @State private var settledSelectionSource: SessionSource?
    @State private var selectionSource: SessionSource? = nil
    @State private var lastSelectedSource: SessionSource = .codex
		@State private var sortOrder: [KeyPathComparator<Session>] = []
		@State private var cachedRows: [Session] = []
        @State private var cachedRowIDs: [String] = []
        @State private var cachedVisibleRowIDs: Set<String> = []
        @State private var cachedTotalSessionCount: Int = 0
	    @State private var collapsedParents: Set<String> = []
    @State private var groupFolding: SessionGroupFolding = .standard
	    @State private var hasLoadedPersistedCollapsedParents: Bool = false
        @State private var hierarchyRowMeta: [String: SubagentRowMeta] = [:]
        @State private var sideChatParentContextByID: [String: String] = [:]
        @State private var cachedExpandableParentIDs: Set<String> = []
        // O(1) id -> row lookup, rebuilt alongside cachedRows in the same apply
        // step. Lets per-click paths (handleSelectionChange, selectedSession)
        // avoid an O(n) `cachedRows.first(where:)` scan.
        @State private var cachedRowByID: [String: Session] = [:]
        // Precomputed `staticSurfacePills(for:)` per row, rebuilt alongside
        // cachedRows (SessionRowsBuilder.build already iterates every session).
        // `cellSource(for:)` reads this instead of calling `surfacePills`
        // per row-body call (W7 Task 1 -- see SessionRowsBuilder.RowsOutput).
        @State private var cachedSurfacePillsBySessionID: [String: [CodexSurfacePill]] = [:]
        // Bumped on every updateCachedRows() trigger (both the synchronous and
        // the off-main async paths) BEFORE any async work starts. The async
        // path's apply step checks its captured generation against the current
        // value; a mismatch means a newer trigger has since started/finished and
        // this stale result must be dropped (superseded, never interleaved).
        @State private var rowsRebuildGeneration: Int = 0
        @State private var appliedRowsRebuildGeneration: Int = 0
	// Bumped whenever cachedRows is reassigned as a *wholesale reorder* (same id-set,
	// different order — i.e. a sort). Feeding this into the Table's .id() forces SwiftUI
	// to REBUILD the table (O(n)) instead of DIFFING the reorder, whose move-computation
	// (AppKitOutlineTableCoordinator -> remove(atOffsets:)/move(fromOffsets:toOffset:))
	// is O(n^2) and beachballs for multiple seconds at ~3,300 rows. See docs/perf-master-plan.md W4.
	@State private var tableReorderGeneration: Int = 0
    @AppStorage("UnifiedShowActiveSessionsOnly") private var showActiveSessionsOnly: Bool = false
    @AppStorage(PreferencesKey.Unified.showSubagentHierarchy) private var showSubagentHierarchy: Bool = true
    @AppStorage(TranscriptTelemetryPresentation.visibilityKey) private var showSessionInfo = false
    @AppStorage(PreferencesKey.Unified.showTranscriptWindow) private var showTranscriptWindow: Bool = true
    @AppStorage(PreferencesKey.Unified.collapsedHierarchyParents) private var collapsedHierarchyParentsRaw: String = ""
    @AppStorage(PreferencesKey.Cockpit.codexActiveSessionsEnabled) private var liveSessionsFeatureEnabled: Bool = true
	@AppStorage("StripMonochromeMeters") private var stripMonochrome: Bool = false
	@AppStorage("ModifiedDisplay") private var modifiedDisplayRaw: String = SessionIndexer.ModifiedDisplay.relative.rawValue
	@AppStorage("AppAppearance") private var appAppearanceRaw: String = AppAppearance.system.rawValue
	@AppStorage(PreferencesKey.codexUsageEnabled) private var codexUsageEnabled: Bool = false
	@AppStorage(PreferencesKey.claudeUsageEnabled) private var claudeUsageEnabled: Bool = false
	/// Footer usage meters on/off. @AppStorage rather than a raw UserDefaults read so
	/// flipping the toggle in Preferences applies to an open window immediately.
	@AppStorage(PreferencesKey.Unified.showFooterUsage) private var showFooterUsage: Bool = true
	@AppStorage(PreferencesKey.OpenAction.behavior) private var sessionOpenBehaviorRaw: String = SessionOpenBehavior.openOrResume.rawValue
	@AppStorage(PreferencesKey.OpenAction.codexTarget) private var sessionOpenCodexTargetRaw: String = CodexOpenTarget.automatic.rawValue
	@AppStorage(PreferencesKey.OpenAction.claudeTarget) private var sessionOpenClaudeTargetRaw: String = ClaudeOpenTarget.automatic.rawValue
	@AppStorage(PreferencesKey.OpenAction.cursorTarget) private var sessionOpenCursorTargetRaw: String = CursorOpenTarget.automatic.rawValue
	@AppStorage(PreferencesKey.OpenAction.openCodeTarget) private var sessionOpenOpenCodeTargetRaw: String = OpenCodeOpenTarget.terminal.rawValue
	// Only Codex and Claude keep a named @AppStorage mirror, because the footer usage
	// meters are Codex/Claude-specific and read them by name. Every other per-agent
	// enablement question in this view goes through `unified.isAgentEnabled(_:)` (whose
	// `enablementBySource` is @Published, so the toolbar still redraws on a toggle), and
	// the *change* notification for every registered source comes from `agentEnablementObserver`.
	// Re-declaring the other ten as @AppStorage would only give this view a second,
	// separately-defaulted copy of the same answer.
	@AppStorage(PreferencesKey.Agents.codexEnabled) private var codexAgentEnabled: Bool = true
	@AppStorage(PreferencesKey.Agents.claudeEnabled) private var claudeAgentEnabled: Bool = true
	/// One receiver in place of the seven `.onChange(of: <x>AgentEnabled)` modifiers this
	/// view used to carry (§8.4). Those covered only 7 of the 12 sources, so toggling
	/// Hermes, Droid, OpenClaw, Cursor or Pi never flashed the "some agents are hidden"
	/// notice; the key list is derived from `SessionSource.allCases`, so it cannot drift
	/// again. Same pattern as `AgentSessionsApp`'s own enablement observer.
	@State private var agentEnablementObserver = FilteredDefaultsObserver(keys: AgentEnablement.allEnablementKeys)
	    @State private var autoSelectEnabled: Bool = true
	    @State private var isDatasetChurning: Bool = false
	    // Set by updateCachedRows() exactly when the canonical selection id was
	    // missing from the fresh rows AND UnifiedTableSelectionPolicy suppressed
	    // replacement solely because isDatasetChurning was true at that moment.
	    // Consulted by the post-churn onChange(of: unified.sessions) pass to know
	    // whether a second updateCachedRows() call is actually needed (see there).
	    @State private var selectionReplacementDeferredDuringChurn: Bool = false
	    @State private var isAutoSelectingFromSearch: Bool = false
	    @State private var searchSelectionFocusGeneration: Int = 0
	    @State private var shouldAutoSelectFirstSearchResult: Bool = false
	    @State private var scrollToSelectionToken: Int = 0
    @State private var hasEverHadSessions: Bool = false
    @State private var hasUserManuallySelected: Bool = false
    @State private var hasSettledInitialLaunchSelection: Bool = false
    @State private var showAgentEnablementNotice: Bool = false
    @State private var hiddenProjectNotice: ProjectSelection?
    @State private var isWindowKey: Bool = false
    @State private var activeConsumerID = UUID()
    @State private var cachedFallbackPresenceBySessionKey: [String: CodexActivePresence] = [:]
#if DEBUG
    @State private var debugActiveOnlyUpdateRowsCount: UInt64 = 0
    @State private var debugActiveOnlyUpdateRowsTotalMs: Double = 0
    @State private var debugActiveOnlyUpdateRowsMaxMs: Double = 0
    @State private var debugActiveOnlyLastReportAt: Date = .distantPast
#endif

    private enum SourceColorStyle: String, CaseIterable { case none, text, background } // deprecated

    @StateObject private var searchCoordinator: SearchCoordinator
    @StateObject private var datasetSearchRestartCoalescer = SearchDatasetRestartCoalescer()
    @StateObject private var focusCoordinator = WindowFocusCoordinator()
    @StateObject private var headerDragGate = SessionTableHeaderDragGate()
    @StateObject private var searchState = UnifiedSearchState()
    @StateObject private var windowCommands: SessionWindowCommands
    // Debounced selection-propagation task (see handleSelectionChange). Key-repeat
    // scrubbing fires selection changes every ~30-90ms; without this, each one used
    // to schedule transcript teardown/reload on the next runloop turn, which always
    // lands between key-repeat events — every scrubbed row did full propagation work.
    @State private var selectionPropagationTask: Task<Void, Never>? = nil
    @State private var restoreCandidate: Session? = nil
    @State private var showRestoredRelaunch = false
    // Search results stay best match first until the user picks a column to sort by.
    @State private var searchSortChosen = false
    @AppStorage(SearchPreferences.Key.bestMatchFirst) private var searchBestMatchFirst = true
    @AppStorage(SearchPreferences.Key.excerptLines) private var searchExcerptLines = 2
    private var rows: [Session] {
        let baseRows: [Session]
        let q = unified.queryDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        if !q.isEmpty || searchCoordinator.isRunning {
            // SearchCoordinator already applied filters to authoritative sessions.
            // Its display rows omit events, so filtering them again can hide valid
            // command and operator-scoped matches. Only preserve display ordering:
            // best match first for ranked results until the user picks a column.
            baseRows = unified.sortSearchResultsForDisplay(
                searchCoordinator.results,
                keepOrder: searchCoordinator.isRanked && !searchSortChosen && searchBestMatchFirst)
        } else {
            baseRows = unified.sessions
        }

        guard showActiveSessionsOnly else { return baseRows }
        return baseRows.filter { isSessionLive($0) }
    }

    init(unified: UnifiedSessionIndexer,
         catalog: SessionProviderCatalog,
         analyticsReady: Bool,
         analyticsPhase: AnalyticsIndexPhase,
         analyticsIsStale: Bool,
         layoutMode: LayoutMode,
         onToggleLayout: @escaping () -> Void) {
        self.unified = unified
        _windowCommands = StateObject(wrappedValue: SessionWindowCommands(archiveIndexer: unified))
        self.catalog = catalog
        self.antigravityIndexer = catalog.indexer(.antigravity, as: AntigravitySessionIndexer.self)
        self.analyticsReady = analyticsReady
        self.analyticsPhase = analyticsPhase
        self.analyticsIsStale = analyticsIsStale
        self.layoutMode = layoutMode
        self.onToggleLayout = onToggleLayout
        // Every adapter entry now lives in its own source's `makeRuntime`, transcribed
        // verbatim; this dictionary is assembled from the registry instead of hand-listed,
        // so a new source cannot be searchable-but-missing here.
        let store = SearchSessionStore(adapters: Dictionary(
            uniqueKeysWithValues: SessionSourceRegistry.ordered.map {
                ($0.descriptor.source, catalog[$0.descriptor.source].searchAdapter)
            }
        ))
        _searchCoordinator = StateObject(wrappedValue: SearchCoordinator(store: store))
    }

    private var preferredColorScheme: ColorScheme? {
        switch AppAppearance(rawValue: appAppearanceRaw) ?? .system {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }

    private var effectiveColorScheme: ColorScheme {
        let current = AppAppearance(rawValue: appAppearanceRaw) ?? .system
        return current.effectiveColorScheme(systemScheme: systemColorScheme)
    }

	var body: some View {
		let base = AnyView(
			rootContent
				.preferredColorScheme(preferredColorScheme)
				.toolbar { toolbarContent }
                .focusedSceneObject(windowCommands)
                .onChange(of: windowCommandAvailability, initial: true) { _, availability in
                    updateWindowCommands(availability)
                }
                .onDisappear { windowCommands.clear() }
				.overlay(alignment: .topTrailing) { topTrailingNotices }
				.background(
					WindowKeyObserver(
						onBecameKey: { _ in
							handleWindowDidBecomeKey()
						},
						onResignedKey: { _ in
							handleWindowDidResignKey()
						},
						onWillClose: { _ in
							handleWindowWillClose()
						}
					)
				)
		)

			let lifecycle = AnyView(
				base
				                .onAppear {
				                    activeCodexSessions.setUnifiedConsumerVisible(true, consumerID: activeConsumerID)
				                    updateFooterUsageVisibility()
				                    if sortOrder.isEmpty { sortOrder = [KeyPathComparator(\Session.modifiedAt, order: .reverse)] }
				                    if !liveSessionsFeatureEnabled { showActiveSessionsOnly = false }
                                    loadPersistedCollapsedParentsIfNeeded()
				                    updateCachedRows()
				                    ensureDefaultSelectionIfNeeded()
				                    if settledSelection == nil, let selection {
                                        settledSelection = selection
                                        settledSelectionSource = cachedRowByID[selection]?.source ?? selectionSource
                                    }
				                    unified.setAppActive(NSApp.isActive)
			                    updateFocusedSessionIfNeeded(selectedSession)
			                    refreshSelectionSourceFromCachedRows()
                                tryHandlePendingCockpitNavigationIfNeeded()
		                    searchCoordinator.setAppActive(NSApp.isActive)
                                InstalledAgentAppsCache.shared.refreshIfStale()
                                T3CodeSessionLookup.shared.refreshIfNeeded()
			                }
			                .onDisappear {
			                    activeCodexSessions.setUnifiedConsumerVisible(false, consumerID: activeConsumerID)
			                    codexUsageModel.setStripVisible(false)
			                    claudeUsageModel.setStripVisible(false)
			                    selectionPropagationTask?.cancel()
			                    selectionPropagationTask = nil
                                datasetSearchRestartCoalescer.cancel()
			                }
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                    unified.setAppActive(true)
                    searchCoordinator.setAppActive(true)
                    InstalledAgentAppsCache.shared.refreshIfStale()
                    T3CodeSessionLookup.shared.refreshIfNeeded()
                }
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in
                    unified.setAppActive(false)
                    searchCoordinator.setAppActive(false)
                }
		)

		let afterSelection = lifecycle
			.onChange(of: selection) { _, id in
				handleSelectionChange(id)
			}

        let afterSearchScopes = afterSelection
            .onChange(of: unified.showArchivedCodexDesktopOnly) { _, _ in restartSearchForActiveQuery() }
            .onChange(of: unified.showArchivedClaudeDesktopOnly) { _, _ in restartSearchForActiveQuery() }
            .onChange(of: unified.searchDatasetMembershipRevision) { _, _ in
                restartSearchForDatasetMembershipChangeIfNeeded()
            }

        let afterActiveOnly = afterSearchScopes
            .onChange(of: unified.allowedSearchSources()) { _, _ in restartSearchForActiveQuery() }
            .onChange(of: unified.showFavoritesOnly) { _, _ in restartSearchForActiveQuery() }
            .onChange(of: unified.hasCommandsOnly) { _, _ in restartSearchForActiveQuery() }
            .onChange(of: showActiveSessionsOnly) { _, _ in
                if !liveSessionsFeatureEnabled {
                    showActiveSessionsOnly = false
                }
                restartSearchForActiveQuery()
                updateCachedRows()
                ensureDefaultSelectionIfNeeded()
                refreshSelectionSourceFromCachedRows()
                updateFocusedSessionIfNeeded(selectedSession)
            }

        let afterLiveFeature = afterActiveOnly
            .onChange(of: liveSessionsFeatureEnabled) { _, enabled in
                if !enabled { showActiveSessionsOnly = false }
                updateCachedRows()
                ensureDefaultSelectionIfNeeded()
                refreshSelectionSourceFromCachedRows()
                updateFocusedSessionIfNeeded(selectedSession)
            }
            .onChange(of: showSubagentHierarchy) { _, newValue in
                if !newValue { persistCollapsedParents() }
                updateCachedRows()
            }
            .onChange(of: groupFolding) { _, _ in updateCachedRows() }
            .onChange(of: collapsedParents) { _, _ in
                persistCollapsedParents()
                updateCachedRows()
            }

			let afterUsage = afterLiveFeature
				.onChange(of: codexUsageEnabled) { _, _ in updateFooterUsageVisibility() }
				.onChange(of: claudeUsageEnabled) { _, _ in updateFooterUsageVisibility() }
				.onChange(of: showFooterUsage) { _, _ in updateFooterUsageVisibility() }
					.onChange(of: searchState.query) { _, newValue in
						if newValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
							cancelAutoJump()
	                        updateCachedRows()
	                        ensureDefaultSelectionIfNeeded()
						}
					}

		// §8.4: one receiver for every registered enablement key. The seven `.onChange`
		// modifiers this replaces were an ad-hoc subset (codex, claude, antigravity,
		// opencode, copilot, kimi, grok) — the other five sources changed nothing.
		// `updateFooterUsageVisibility()` was previously attached only to the codex and
		// claude arms; it recomputes from `codexAgentEnabled`/`claudeAgentEnabled` and the
		// usage toggles, so running it on any enablement write re-asserts the same two
		// values rather than adding an effect.
		let afterAgents = afterUsage
			.onReceive(agentEnablementObserver.mainPublisher) { _ in
				flashAgentEnablementNoticeIfNeeded()
				updateFooterUsageVisibility()
			}

		let afterSessions = afterAgents
            .onChange(of: unified.hiddenProjectRoots) { _, roots in
                if let project = hiddenProjectNotice, !roots.contains(project.identity.canonicalRootPath) {
                    hiddenProjectNotice = nil
                }
                restartSearchForActiveQuery()
            }
			.onReceive(unified.$sessions) { sessions in
				if !sessions.isEmpty {
					hasEverHadSessions = true
				}
                tryHandlePendingCockpitNavigationIfNeeded()
			}

		let afterSessionSearch = afterSessions
			.onReceive(NotificationCenter.default.publisher(for: .openSessionsSearchFromMenu)) { _ in
				// Force a focus transition even if Search is already active so the menu action
				// reliably focuses the search field.
				focusCoordinator.perform(.closeAllSearch)
				focusCoordinator.perform(.openSessionSearch)
			}

			let afterTranscriptFind = afterSessionSearch
				.onReceive(NotificationCenter.default.publisher(for: .openTranscriptFindFromMenu)) { _ in
					focusCoordinator.perform(.openTranscriptFind)
				}

			let afterNavigateFromImages = afterTranscriptFind
					.onReceive(NotificationCenter.default.publisher(for: .navigateToSessionFromImages)) { n in
						guard let id = n.object as? String else { return }
						let eventID = n.userInfo?["eventID"] as? String
						let userPromptIndex = n.userInfo?["userPromptIndex"] as? Int
						let source = cachedRows.first(where: { $0.id == id })?.source
						setActiveSelection(id, source: source, userInitiated: true)
						CodexImagesWindowController.shared.sendToBack()
					NSApp.activate(ignoringOtherApps: true)
					if let main = NSApp.windows.first(where: { $0.isVisible && AppWindowRouter.isAgentSessionsWindow($0) }) ?? NSApp.mainWindow {
						main.makeKeyAndOrderFront(nil)
					}
					DispatchQueue.main.async {
						var payload: [AnyHashable: Any] = [:]
						if let eventID, !eventID.isEmpty {
							payload["eventID"] = eventID
						} else if let userPromptIndex {
							payload["userPromptIndex"] = userPromptIndex
						} else {
							return
						}
						NotificationCenter.default.post(
							name: .navigateToSessionEventFromImages,
							object: id,
							userInfo: payload
						)
					}
				}

				let afterNavigateFromCockpit = afterNavigateFromImages
					.onReceive(NotificationCenter.default.publisher(for: .navigateToSessionFromCockpit)) { n in
						handleNavigateToSessionFromCockpit(n)
					}

					let afterShowImages = afterNavigateFromCockpit
						.onReceive(NotificationCenter.default.publisher(for: .showImagesFromMenu)) { _ in
							showImagesForSelectedSession(showNoSelectionAlert: true)
						}

                    let afterShowImagesForInlineImage = afterShowImages
                            .onReceive(NotificationCenter.default.publisher(for: .showImagesForInlineImage)) { n in
								guard let id = n.object as? String else { return }
							let requestedItemID = n.userInfo?["selectedItemID"] as? String

							let source = cachedRows.first(where: { $0.id == id })?.source
							setActiveSelection(id, source: source, userInitiated: true)

						guard let session = selectedSession else {
							NSSound.beep()
							return
						}
						let allSessions: [Session]
						allSessions = unified.allSessions
						CodexImagesWindowController.shared.show(session: session, allSessions: allSessions)

						guard let requestedItemID else { return }
						DispatchQueue.main.async {
							NotificationCenter.default.post(
								name: .selectImagesBrowserItem,
								object: id,
								userInfo: ["selectedItemID": requestedItemID, "forceScope": CodexImagesScope.singleSession.rawValue]
							)
						}
					}
                    .onReceive(activeCodexSessions.membershipTicks) { _ in
                        // A live-presence bump changes Agent live-state dots (active/open),
                        // never the underlying session list — the visible row SET comes from
                        // unified.sessions, not the presence poll. So when Active-only filtering
                        // is OFF, the full updateCachedRows() rebuild (hierarchy + side-chat +
                        // derived-state + cachedRows reassignment, ~5-6 O(n) passes over 3,300
                        // rows) cannot change anything the user sees and is the dominant W1
                        // beachball contributor. Take a cheap path that only refreshes the
                        // fallback-presence map; direct dots refresh because this onReceive
                        // firing re-diffs the body, and each source-cell's .id(...) is keyed on
                        // that row's own (liveState, lastSeenAt) signature (see
                        // livePresenceSignature) so only rows whose visible dot actually changed
                        // get a new cell identity — not every row on every tick. Cross-workspace
                        // fallback dots read cachedFallbackPresenceBySessionKey (rebuilt here).
                        // NOTE: reverted "C5" skipped this fallback rebuild too and broke
                        // fallback dots — we must keep it.
#if DEBUG
                        let _memSpan = Perf.begin("membershipTick", thresholdMs: 8,
                                                  showActiveSessionsOnly ? "activeOnly-full" : "cheap-dotsOnly")
                        defer { Perf.end(_memSpan) }
#endif
                        if showActiveSessionsOnly {
                            // Active-only: the visible SET depends on live membership, so a
                            // structural rebuild is genuinely required. This fires on the
                            // same live-poll cadence as the unified.sessions republish, so
                            // it gets the same off-main treatment (Task 2) — a user with
                            // Active-only enabled shouldn't pay ~110ms on main every tick.
                            updateCachedRowsAsync { _, applied in
                                guard applied else { return }
                                ensureDefaultSelectionIfNeeded()
                                refreshSelectionSourceFromCachedRows()
                                updateFocusedSessionIfNeeded(selectedSession)
                            }
                        } else {
                            // Cheap path: SET + order unchanged, only dots move.
                            rebuildCachedFallbackPresences()
                            updateFocusedSessionIfNeeded(selectedSession)
                        }
                    }

				return AnyView(afterShowImagesForInlineImage)
			}

	private var topTrailingNotices: some View {
		VStack(alignment: .trailing, spacing: 8) {
            if let project = hiddenProjectNotice {
                HStack(spacing: LayoutTokens.sm) {
                    Text("Hidden project: \(project.displayName)")
                        .font(.footnote)
                    Button("Undo") {
                        HiddenProjects.unhide(project.identity.canonicalRootPath)
                        hiddenProjectNotice = nil
                    }
                    .controlSize(.small)
                }
                .padding(LayoutTokens.sm)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: LayoutTokens.md))
                .task(id: project) {
                    try? await Task.sleep(for: .seconds(8))
                    guard !Task.isCancelled else { return }
                    hiddenProjectNotice = nil
                }
            }
			if showAgentEnablementNotice {
				Text("Showing active agents only")
					.font(.footnote)
					.padding(10)
					.background(.regularMaterial)
					.clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
					.transition(.move(edge: .top).combined(with: .opacity))
			}
			ForEach(Array(unified.newlyAvailableProviders.enumerated()), id: \.element) { index, source in
				newProviderBanner(for: source)
					.transition(.move(edge: .top).combined(with: .opacity))
					.animation(
						.easeOut(duration: 0.3).delay(Double(index) * 0.3),
						value: unified.newlyAvailableProviders
					)
			}
		}
		.padding(.top, 8)
		.padding(.trailing, 8)
	}

	private func newProviderBanner(for source: SessionSource) -> some View {
		HStack(spacing: 10) {
			Image(systemName: source.iconName)
				.font(.title3)
			Text("\(source.displayName) sessions found")
				.font(.footnote.weight(.medium))
			Spacer(minLength: 8)
			Button("Enable") {
				withAnimation(.easeInOut(duration: 0.3)) {
					unified.dismissNewProviderBanner(for: source, enable: true)
				}
			}
			.buttonStyle(.borderedProminent)
			.controlSize(.small)
			.accessibilityLabel("Enable \(source.displayName)")
			Button("Dismiss") {
				withAnimation(.easeInOut(duration: 0.3)) {
					unified.dismissNewProviderBanner(for: source, enable: false)
				}
			}
			.buttonStyle(.bordered)
			.controlSize(.small)
			.accessibilityLabel("Dismiss \(source.displayName) notification")
		}
		.padding(10)
		.background(.regularMaterial)
		.clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
		.accessibilityElement(children: .contain)
	}

	    private var rootContent: some View {
	        VStack(spacing: 0) {
	            // Cap ETA banner disabled (calculations retained; UI disabled)
	            mainSplitView
	            cockpitFooter
	        }
	    }

    /// List controls and onboarding sit above the scrolling table, inside the list pane.
    private var listPaneWithTopSlot: some View {
        VStack(spacing: 0) {
            SessionListHeader(
                unified: unified, search: searchCoordinator, focus: focusCoordinator,
                searchState: searchState, filters: sessionListFilterModel, scope: sessionScope,
                runSearch: { runSessionSearch(deepScan: $0) },
                onMoveSelection: { moveSelectionFromSearch(delta: $0) },
                hasOpenableSelection: { hasOpenableSessionForSearchReturn },
                onOpenSelected: { openSelectedSessionFromSearch() }
            )
            .background(Self.listPaneBackground)
            .overlay(alignment: .bottom) { paneHairline(.horizontal) }

            if !unified.queryDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                SearchFilterBar(search: searchCoordinator,
                                searchIndexingStatus: unified.searchIndexingStatus,
                                query: unified.queryDraft.trimmingCharacters(in: .whitespacesAndNewlines),
                                hasRows: !cachedRows.isEmpty,
                                recentProjects: { RecentProjects.names(unified.allSessions) },
                                setQuery: { setSearchQuery($0) },
                                openOptions: { NotificationCenter.default.post(name: .openSearchOptionsFromMenu, object: nil) },
                                openSettings: {
                                    PreferencesWindowController.shared.show(indexer: codexIndexer,
                                                                            updaterController: updaterController,
                                                                            initialTab: .search)
                                })
                    .background(Self.listPaneBackground)
                    .overlay(alignment: .bottom) { paneHairline(.horizontal) }
            }

            SearchIndexingBannerContainer(status: unified.searchIndexingStatus)

            OnboardingListTopSlot(
                coordinator: onboardingCoordinator,
                providers: quotaMeterProviders,
                audienceReady: topSlotAudienceReady
            )
            listPane
        }
	        .onboardingSheets(
	            coordinator: onboardingCoordinator,
	            quotaMeterProviders: quotaMeterProviders
	        )
	        // Recomputed only when the index changes, never per render: the miss
	        // cases (no Codex/Claude sessions at all, and the steward tally, which
	        // cannot short-circuit) are the ones that scan the whole list, and they
	        // are also the ones that would repeat every frame.
	        .onReceive(unified.$allSessions) { sessions in
	            quotaMeterProviders = QuotaMeterProviderAvailability(
	                hasCodex: sessions.contains { $0.source == .codex },
	                hasClaude: sessions.contains { $0.source == .claude }
	            )
	            // Tallied through `StewardAskEligibility` rather than inline: it is
	            // the tested path, and a second copy here would be the one that
	            // silently disagrees with it.
	            let counts = StewardAskEligibility.sessionCounts(in: sessions.lazy.map(\.source))
	            // Guarded assignment: this is `@Published` on an object this view
	            // observes, so writing it unconditionally would rebuild the whole
	            // session list on every index change even when the answer has not
	            // moved. The line above is `@State`, which SwiftUI compares for us.
	            let stewardTarget = StewardAskEligibility.target(sessionCounts: counts)
	            if onboardingCoordinator.stewardAskTarget != stewardTarget {
	                onboardingCoordinator.stewardAskTarget = stewardTarget
	            }
	        }
	        // `$allSessions` publishes its initial empty value immediately. That is
	        // not an audience snapshot: choosing then would either target nobody or
	        // freeze an empty selection before the launch scan finds their sessions.
	        // Arm selection only after every active source has finished its first
	        // pass (or reported an error) and the merged list has been published.
	        .onReceive(unified.$launchState) { state in
	            if state.isAudienceReady {
	                topSlotAudienceReady = true
	            }
	            if state.isInitialSessionsSettled, !hasSettledInitialLaunchSelection {
	                DispatchQueue.main.async {
	                    settleInitialLaunchSelectionIfReady()
	                }
	            }
	        }
	    }

	    @ViewBuilder
	    private var mainSplitView: some View {
	        if !showTranscriptWindow {
	            listPaneWithTopSlot
	                .frame(minWidth: 320, maxWidth: .infinity, maxHeight: .infinity)
	                .transaction { $0.animation = nil }
	        } else if layoutMode == .vertical {
	            HSplitView {
	                // Native macOS split idiom: panes read as distinct via a one-step
	                // background value difference (list on window gray, transcript on
	                // the brighter text background) + a single crisp hairline. Each
	                // pane is inset by `paneGutter` so neither the list content nor the
	                // transcript stripes butt against the line — equal margin both sides.
	                listPaneWithTopSlot
	                    .frame(minWidth: SessionListToolbarLayout.sideBySideListMinWidth, maxWidth: 1200)
	                    .padding(.trailing, Self.paneGutter)
	                    .background(Self.listPaneBackground)
	                    .overlay(alignment: .trailing) { paneHairline(.vertical) }
	                transcriptPane
	                    .frame(minWidth: 450)
	                    .padding(.leading, Self.paneGutter)
	                    .background(Color(nsColor: .textBackgroundColor))
	            }
	            .background(SplitViewAutosave(key: "UnifiedSplit-H"))
	            .transaction { $0.animation = nil }
	        } else {
	            VSplitView {
	                listPaneWithTopSlot
	                    .frame(minHeight: 180)
	                    .padding(.bottom, Self.paneGutter)
	                    .background(Self.listPaneBackground)
	                    .overlay(alignment: .bottom) { paneHairline(.horizontal) }
	                transcriptPane
	                    .frame(minHeight: 240)
	                    .padding(.top, Self.paneGutter)
	                    .background(Color(nsColor: .textBackgroundColor))
	            }
	            .background(SplitViewAutosave(key: "UnifiedSplit-V"))
	            .transaction { $0.animation = nil }
	        }
	    }

	    /// Content inset from the list/transcript hairline so neither pane's content
	    /// touches the separator. Each pane's own background fills the inset up to
	    /// the line, so the two panes read as distinct panels (AgentsView-style).
	    private static let paneGutter: CGFloat = LayoutTokens.sm

	    /// Flat "sidebar" tone for the Session-list pane — the standard window/chrome
	    /// gray, one value step off the transcript's brighter text background, so the
	    /// panes read as distinct without depending on column widths.
	    private static let listPaneBackground = Surface.chrome

	    /// A single 1px hairline at the list/transcript boundary, in the system
	    /// `separatorColor` so it matches every other divider in the window and
	    /// adapts to light/dark. Pane value contrast (see `mainSplitView`) does the
	    /// heavy lifting; this just crisps the seam.
	    @ViewBuilder
	    private func paneHairline(_ axis: Axis) -> some View {
	        let line = Color(nsColor: .separatorColor)
	        switch axis {
	        case .vertical:
	            line.frame(width: 1).frame(maxHeight: .infinity)
	        case .horizontal:
	            line.frame(height: 1).frame(maxWidth: .infinity)
	        }
	    }

	    private var cockpitFooter: some View {
	        UnifiedCockpitFooterHost(
	            searchIndexingStatus: unified.searchIndexingStatus,
	            baseIsBusy: footerIsBusy,
	            baseStatusText: footerStatusText,
	            quotas: footerQuotas,
	            visibleCount: cachedRows.count,
	            totalCount: cachedTotalSessionCount,
	            isFiltered: footerIsFiltered,
	            hasSearchQuery: hasSessionSearchQuery,
	            unindexedSearchCount: searchCoordinator.unindexedCount,
	            updatingSearchCount: searchCoordinator.updatingCount,
	            skippedSearchCount: searchCoordinator.skippedCount,
	            showFavoritesOnly: unified.showFavoritesOnly,
	            clearFilters: footerIsFiltered ? { clearListFilters() } : nil
	        )
	    }

	    private var tableColumnCustomizationBinding: Binding<TableColumnCustomization<Session>> {
	        Binding(
	            get: {
	                _ = columnVisibility.customizationRevision
	                return columnVisibility.tableCustomization
	            },
	            set: { columnVisibility.applyTableCustomization($0) }
	        )
	    }

	    private var listPane: some View {
        let modifiedDisplay = SessionIndexer.ModifiedDisplay(rawValue: modifiedDisplayRaw) ?? .relative
        let starWidth = ColumnVisibilityStore.Column.star.widthSpec()
        let sourceWidth = ColumnVisibilityStore.Column.source.widthSpec()
        let titleWidth = ColumnVisibilityStore.Column.title.widthSpec()
        let dateWidth = ColumnVisibilityStore.Column.modified.widthSpec(modifiedDisplay: modifiedDisplay)
        let projectWidth = ColumnVisibilityStore.Column.project.widthSpec()
        let msgsWidth = ColumnVisibilityStore.Column.messages.widthSpec()
        let sizeWidth = ColumnVisibilityStore.Column.size.widthSpec()
        let tableIdentity = UnifiedTableIdentityPolicy.tableIdentity(
            columnLayoutID: columnVisibility.layoutResetToken,
            reorderGeneration: tableReorderGeneration
        )
	        return ZStack(alignment: .bottom) {
		        SessionTableHeaderDragHold(gate: headerDragGate) {
		        Table(
                    cachedRows,
                    selection: tableSingleSelection,
                    sortOrder: $sortOrder,
                    columnCustomization: tableColumnCustomizationBinding
                ) {
            TableColumn("★") { cellFavorite(for: $0) }
                .width(min: starWidth.min, ideal: starWidth.ideal, max: starWidth.max)
                .customizationID(ColumnVisibilityStore.Column.star.customizationID)

            TableColumn("Agent", value: \Session.sourceKey) { s in
                cellSource(for: s)
            }
            .width(min: sourceWidth.min, ideal: sourceWidth.ideal, max: sourceWidth.max)
            .customizationID(ColumnVisibilityStore.Column.source.customizationID)

            TableColumn("Session", value: \Session.listTitle) { s in
                SessionTitleCell(
                    session: s,
                    displayTitleOverride: unified.claudeDesktopTitle(for: s),
                    searchHit: searchCoordinator.hits[SearchCoordinator.SessionKey(s)],
                    excerptLines: searchExcerptLines,
                    showAlso: searchCoordinator.field == nil,
                    antigravityIndexer: antigravityIndexer,
                    rowMeta: hierarchyRowMeta[s.id],
                    sideChatParentContext: sideChatParentContextByID[s.id],
                    isExpanded: !groupFolding.isCollapsed(s.id, standard: collapsedParents),
                    onToggleExpand: { id in
                        collapsedParents = groupFolding.standardCollapsedParents(
                            afterToggling: id,
                            expandableParentIDs: currentExpandableParentIDs,
                            standard: collapsedParents
                        )
                        groupFolding = .standard
                    }
                    )
                    .equatable()
	                    .contentShape(Rectangle())
	                    .onTapGesture {
	                        // Explicitly select the tapped row to avoid relying solely on Table's mouse handling.
	                        setActiveSelection(s.id, source: s.source, userInitiated: true)
	                        autoSelectEnabled = false
	                        NotificationCenter.default.post(name: .collapseInlineSearchIfEmpty, object: nil)
	                    }
                    // The tap above can keep the table from seeing a double-click in this
                    // cell, so the cell opens the chat itself; OpenThrottle drops a repeat.
                    .simultaneousGesture(TapGesture(count: 2).onEnded { openChatFromList([s.id]) })
            }
            .width(min: titleWidth.min, ideal: titleWidth.ideal, max: titleWidth.max)
            .customizationID(ColumnVisibilityStore.Column.title.customizationID)

            TableColumn("Date", value: \Session.modifiedAt) { s in
                // Both strings come from DateCellStrings, memoized per (session id,
                // modifiedAt, current minute) -- avoids recomputing the lock-guarded
                // relative formatter and the absolute Date.FormatStyle string on every
                // body pass during fast scroll (see DateCellStrings doc comment above).
                let strings = DateCellStrings.strings(for: s)
                let primary = (modifiedDisplay == .relative) ? strings.relative : strings.absolute
                let helpText = (modifiedDisplay == .relative) ? strings.absolute : strings.relative
                Text(primary)
                    .font(SessionListTypography.tabularMetadataFont)
                    .foregroundStyle(UnifiedSessionsStyle.timestampColor)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .help(helpText)
            }
            .width(min: dateWidth.min, ideal: dateWidth.ideal, max: dateWidth.max)
            .customizationID(ColumnVisibilityStore.Column.modified.customizationID)

            TableColumn("Project", value: \Session.rowRepoDisplay) { s in
                let display: String = {
                    if s.source == .antigravity {
                        if let name = s.rowRepoName, !name.isEmpty { return name }
                        return "—"
                    } else {
                        return s.rowRepoDisplay
                    }
                }()
                let isNestedHierarchyRow = showSubagentHierarchy
                    && searchState.query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    && (hierarchyRowMeta[s.id]?.depth ?? 0) > 0
                ProjectCellView(
                    id: s.id,
                    display: display,
                    worktree: isNestedHierarchyRow ? nil : s.rowProjectWorktreeDisplayName
                )
            }
            .width(min: projectWidth.min, ideal: projectWidth.ideal, max: projectWidth.max)
            .customizationID(ColumnVisibilityStore.Column.project.customizationID)

            TableColumn("Msgs", value: \Session.messageCount) { s in
                Text(String(s.messageCount))
                    .font(SessionListTypography.tabularMetadataFont)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .width(min: msgsWidth.min, ideal: msgsWidth.ideal, max: msgsWidth.max)
            .customizationID(ColumnVisibilityStore.Column.messages.customizationID)

            // File size column
            TableColumn("Size", value: \Session.fileSizeSortKey) { s in
                let display: String = {
                    if let b = s.fileSizeBytes { return formattedSize(b) }
                    return "—"
                }()
                Text(display)
                    .font(SessionListTypography.tabularMetadataFont)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .width(min: sizeWidth.min, ideal: sizeWidth.ideal, max: sizeWidth.max)
            .customizationID(ColumnVisibilityStore.Column.size.customizationID)

            // Removed separate Refresh column to avoid churn
	        }
	        .id(tableIdentity)
	        }
	        .background(
                SessionTableScrollBridge(
                    targetRowIndex: selectedRowIndexInCachedRows,
                    expectedRowCount: cachedRows.count,
                    scrollToken: scrollToSelectionToken
                )
            )
            .background(
                SessionTableColumnBridge(
                    columnVisibility: columnVisibility,
                    modifiedDisplay: modifiedDisplay,
                    tableIdentity: tableIdentity,
                    headerDragGate: headerDragGate
                )
            )
	        .tableStyle(.inset(alternatesRowBackgrounds: false))
            // Transparent table so the flat "sidebar" pane background shows through;
            // system white zebra is dropped (see listPaneBackground).
            .scrollContentBackground(.hidden)
            .tint(UnifiedSessionsStyle.selectionAccent)
	        .environment(\.defaultMinListRowHeight, 28)
            // Return opens the selected chat. If the table's primary action also reacts
            // to Return, OpenThrottle drops the second request.
            .onKeyPress(.return) {
                guard let id = selection, let session = cachedRowByID[id], rowOpenAction(for: session) != nil else {
                    return .ignored
                }
                openChat(session)
                return .handled
            }
		        .simultaneousGesture(TapGesture().onEnded {
		            NotificationCenter.default.post(name: .collapseInlineSearchIfEmpty, object: nil)
		        })
		        if let emptyState = sessionListEmptyState {
		            sessionListEmptyStateView(emptyState)
		                .frame(maxWidth: .infinity, maxHeight: .infinity)
		                .background(Self.listPaneBackground)
		                .allowsHitTesting(false)
		        }
		        }
		        .contextMenu(forSelectionType: String.self) { ids in
			            if ids.count == 1, let id = ids.first, let s = cachedRows.first(where: { $0.id == id }) {
			                Button(s.isFavorite ? "Remove from Saved" : "Save") { unified.toggleFavorite(s) }
			                Divider()
	                // Derive Antigravity conversation ID once to avoid repeated disk reads
	                let antigravityCLISessionID = (s.source == .antigravity) ? AntigravitySessionIDHelper.deriveSessionID(from: s) : nil
                    if AntigravitySessionIDHelper.isDesktop(s) {
                        Button("Open Antigravity") { openAntigravityDesktop() }
                        Divider()
                    }
                    if s.source == .codex, !s.isSideChat {
                        Button("Continue in Codex Desktop") { openInCodexApp(s) }
                            .disabled(CodexResumeCoordinator.appSessionID(for: s) == nil)
                            .keyboardShortcut("o", modifiers: .command)
                            .help("Continue this session in the local Codex Desktop. Codex Desktop must use the same session storage.")
                        Divider()
                    }
                    if s.source == .cursor, InstalledAgentAppsCache.shared.environment.isCursorAppInstalled {
                        Button("Open in Cursor") { openCursorDesktop(for: s) }
                            .help("Open the session’s workspace folder in Cursor.")
                        Divider()
                    }
                    if s.source == .opencode, InstalledAgentAppsCache.shared.environment.isOpenCodeAppInstalled {
                        Button("Open in OpenCode") { openOpenCodeDesktop() }
                            .help("Bring the OpenCode desktop app to the front.")
                        Divider()
                    }
                    if [.codex, .claude, .antigravity].contains(s.source),
                       !s.isSideChat,
                       InstalledAgentAppsCache.shared.environment.isT3CodeInstalled {
                        Button("Open in T3 Code") { openT3CodeDesktop() }
                            .help("Bring T3 Code to the front.")
                        Divider()
                    }
	                if canResumeSession(s, antigravityCLISessionID: antigravityCLISessionID) {
	                    Button("Resume in \(resumeAgentLabel(s.source)) (\(CodexLaunchMode.selectedResumeTerminalTitle()))") { resume(s) }
	                        .keyboardShortcut("r", modifiers: [.command, .control])
	                        .help("Resume the selected session in its original CLI (⌃⌘R)")
	                    if s.source == .claude {
	                        Button("Open in VS Code") { openInVSCode(s) }
	                            .disabled(!ClaudeVSCodeLauncher.isEditorInstalled)
	                            .help("Open the session’s folder in VS Code and verify the Claude Code workspace before sending the resume link.")
	                    }
	                    Divider()
	                }
                    if activeCodexSessions.supportsLiveSessions(for: s.source) {
                        let availability = terminalFocusAvailability(for: s)
                        Button("Focus in iTerm2") {
                            focusActiveTerminal(for: s)
                        }
                        .disabled(!availability.canFocus)
                        .help(availability.helpText)
                        Divider()
                    }
	                Button("Open Working Directory") { openDir(s) }
	                    .keyboardShortcut("o", modifiers: [.command, .shift])
	                    .help("Reveal working directory in Finder (⌘⇧O)")
	                Button("Reveal Session Log") { revealSessionFile(s) }
	                    .keyboardShortcut("l", modifiers: [.command, .option])
                    .help("Show session log file in Finder (⌥⌘L)")
                if AntigravitySessionIDHelper.isDesktop(s) {
                    copyAntigravityConversationIDAction(s)
                } else if let copyID = copyableSessionID(for: s) {
                    Button("Copy Session ID") { copySessionID(copyID) }
                        .help(s.isSideChat ? "Copy the parent session ID to the clipboard" : "Copy the session ID to the clipboard")
                } else {
                    Button("Copy Session ID") {}
                        .disabled(true)
                        .help("No parent session ID is available for this side chat")
                }
                if !AntigravitySessionIDHelper.isDesktop(s) {
                    Button("Copy Resume Command") { copyResumeCommand(s, antigravityCLISessionID: antigravityCLISessionID) }
                        .disabled(!canCopyResumeCommand(s, antigravityCLISessionID: antigravityCLISessionID))
                        .help("Copy a terminal-agnostic resume command to the clipboard")
                }
                if let selection = ProjectSelection.makeSelection(for: s, among: cachedRows) {
                    Divider()
                    Button("Filter by Project: \(selection.displayName)") { applyProjectSelection(selection) }
                        .keyboardShortcut("p", modifiers: [.command, .option])
                        .help("Show only sessions from \(selection.displayName) (⌥⌘P)")
                    if !unified.hiddenProjectRoots.contains(selection.identity.canonicalRootPath) {
                        Button("Hide Project: \(selection.displayName)") { hideProject(selection) }
                            .help("Hide this project's sessions from the list and search")
                    }
                }
                if unified.isArchivedClaudeDesktop(s) {
                    let canRestore = UserDefaults.standard.bool(forKey: PreferencesKey.Advanced.allowClaudeArchiveRestore)
                    Button("Restore from Archive") { restoreCandidate = s }
                        .disabled(!canRestore)
                        .help(canRestore
                              ? "Set this Claude session back to active in Claude Desktop"
                              : "Enable 'Allow restoring archived Claude sessions' in Preferences -> Advanced")
                    Divider()
                }
            } else {
                Button("Resume") {}
                    .disabled(true)
                Button("Open Working Directory") {}
                    .disabled(true)
                    .help("Select a session to open its working directory")
                Button("Reveal Session Log") {}
                    .disabled(true)
                    .help("Select a session to reveal its log file")
                Button("Copy Session ID") {}
                    .disabled(true)
                    .help("Select exactly one session to copy its ID")
                Button("Copy Resume Command") {}
                    .disabled(true)
                    .help("Select exactly one session to copy its resume command")
                Button("Filter by Project") {}
                    .disabled(true)
                    .help("Select a session with project metadata to filter")
            }
        } primaryAction: { ids in
            openChatFromList(ids)
        }
        .confirmationDialog(
            "Restore from Archive?",
            isPresented: Binding(get: { restoreCandidate != nil }, set: { if !$0 { restoreCandidate = nil } }),
            presenting: restoreCandidate
        ) { session in
            // Defer so the dialog dismisses before the relaunch alert presents.
            Button("Restore") { restoreCandidate = nil; DispatchQueue.main.async { restoreFromArchive(session) } }
            Button("Cancel", role: .cancel) { restoreCandidate = nil }
        } message: { _ in
            Text("Relaunch Claude Desktop afterward to see this session. Your transcript isn’t changed.")
        }
        .alert("Restored", isPresented: $showRestoredRelaunch) {
            Button("OK") {}
        } message: {
            Text("Relaunch Claude Desktop to see it.")
        }
        .onChange(of: sortOrder) { _, newValue in
            if !unified.queryDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                searchSortChosen = true
            }
            if let first = newValue.first {
                let key: UnifiedSessionIndexer.SessionSortDescriptor.Key
                if first.keyPath == \Session.modifiedAt { key = .modified }
                else if first.keyPath == \Session.messageCount { key = .msgs }
                else if first.keyPath == \Session.rowRepoDisplay { key = .repo }
                else if first.keyPath == \Session.fileSizeSortKey { key = .size }
                else if first.keyPath == \Session.sourceKey { key = .agent }
                else if first.keyPath == \Session.listTitle { key = .title }
                else { key = .title }
                // Setting sortDescriptor drives the sort-only Combine fast path
                // (re-sorts the already-filtered set off-main). Do NOT also call
                // recomputeNow() here — a full filter+sort pass would run ~150ms
                // later and overwrite the fast-path result, negating the optimization.
                unified.sortDescriptor = .init(key: key, ascending: first.order == .forward)
            }
            // No immediate updateCachedRows() here: the sortDescriptor fast path
            // re-sorts off-main and republishes unified.sessions, whose onChange
            // rebuilds rows + reconciles selection. An immediate rebuild here ran
            // against the pre-sort array — pure waste (~115 ms) plus a Table diff.
        }
#if DEBUG
				.onReceive(NotificationCenter.default.publisher(for: PerfBench.toggleSortNotification)) { _ in
					// Perf harness (AS_PERF_BENCH=sort): toggle the sort key to exercise the full
					// real sort path — onChange(of: sortOrder) -> updateCachedRows -> Table reorder.
					if sortOrder.first?.keyPath == \Session.messageCount {
						sortOrder = [KeyPathComparator(\Session.modifiedAt, order: .reverse)]
					} else {
						sortOrder = [KeyPathComparator(\Session.messageCount, order: .reverse)]
					}
				}
				.onReceive(NotificationCenter.default.publisher(for: PerfBench.selectWalkNotification)) { _ in
					// Perf harness (AS_PERF_BENCH=select): advance selection to the next row via
					// the real setActiveSelection(...) path — exercises handleSelectionChange's
					// full pipeline (debounce window, focus, reload, prewarm), not a bypass, so
					// captures show whether key-repeat-rate selection changes coalesce as intended.
					guard !cachedRows.isEmpty else { return }
					let stride = PerfBench.selectWalkStride
					let nextIndex: Int
					if let current = selection, let idx = cachedRows.firstIndex(where: { $0.id == current }) {
						nextIndex = (idx + stride) % cachedRows.count
					} else {
						nextIndex = 0
					}
					let next = cachedRows[nextIndex]
					Perf.event("selectWalkStep", "index=\(nextIndex) stride=\(stride) id=\(next.id.prefix(8))")
					setActiveSelection(next.id, source: next.source, userInitiated: true)
				}
#endif
				.onChange(of: unified.isIndexing) { wasIndexing, isIndexing in
					// The unified.sessions handler owns the row rebuild and applies its
					// generation-checked result. Indexing completion is only a state
					// transition; rebuilding the same large table here duplicated that
					// work and blocked the main actor after every refresh. Keep the
					// correctness-only reconciliation for a held-empty result or a
					// selection that disappeared while indexing was in flight.
					if wasIndexing, !isIndexing {
						let needsReconciliation = UnifiedTableSelectionPolicy.shouldReconcileIndexingCompletion(
							selectionID: selection,
							visibleRowIDs: cachedVisibleRowIDs,
							sourceSessionsEmpty: unified.sessions.isEmpty,
							cachedRowsEmpty: cachedRows.isEmpty
						)
						#if DEBUG
						Perf.event(
							needsReconciliation ? "indexingEndedRowsRebuild" : "indexingEndedRowsRebuildSkipped",
							"rows=\(cachedRows.count)"
						)
						#endif
						if needsReconciliation {
							updateCachedRows()
						}
						ensureDefaultSelectionIfNeeded()
						refreshSelectionSourceFromCachedRows()
					}
				}
				.onChange(of: unified.sessions) { _, _ in
					// Update cached rows first, then reconcile canonical selection with fresh data.
					// The heavy hierarchy/derived-state computation runs off-main
					// (SessionRowsBuilder via updateCachedRowsAsync) so this republish
					// — which fires on the live ~2s poll cadence, not just user
					// actions — never blocks the main thread for the full rebuild
					// cost. The apply (and everything below that reads fresh
					// cachedRows) runs in the completion, on main, in one turn.
					selectionTrace("sessions changed begin selection=\(selection ?? "nil") cachedRows=\(cachedRows.count)")
                    restartSearchForSideChatDatasetChangeIfNeeded()
					isDatasetChurning = true
					updateCachedRowsAsync { heldRows, applied in
						guard applied else {
							// Superseded by a newer trigger; that trigger's own
							// completion carries the churn-flag reset and any
							// needed second pass. Nothing to do here.
							return
						}
						let deferredReplacement = selectionReplacementDeferredDuringChurn
						ensureDefaultSelectionIfNeeded()
						refreshSelectionSourceFromCachedRows()
						updateFocusedSessionIfNeeded(selectedSession)
						DispatchQueue.main.async {
							isDatasetChurning = false
							// Correctness: shouldReplaceMissingSelection() defers a
							// missing-selection replacement while isDatasetChurning is true
							// (Fix 2), so a genuinely-deleted session's selection can only be
							// cleaned up once churn drops. Cost: re-running updateCachedRows()
							// unconditionally on every republish reintroduced the double-call
							// class Task 5 eliminated (~115ms at 3.3k rows on the ~2s live
							// cadence). Only pay for the second pass when it can actually
							// matter: rows were held stale, or this pass is the one that will
							// finally apply a deferred selection replacement.
							if heldRows || deferredReplacement {
								updateCachedRows()
								ensureDefaultSelectionIfNeeded()
								refreshSelectionSourceFromCachedRows()
								updateFocusedSessionIfNeeded(selectedSession)
							}
							selectionTrace("sessions changed end selection=\(selection ?? "nil") cachedRows=\(cachedRows.count)")
						}
					}
				}
        .onChange(of: columnVisibility.layoutResetToken) { _, _ in refreshColumnLayout() }
        .onChange(of: searchCoordinator.isRunning) { _, _ in
            updateCachedRows()
            let q = unified.queryDraft.trimmingCharacters(in: .whitespacesAndNewlines)
            if q.isEmpty {
                ensureDefaultSelectionIfNeeded()
                refreshSelectionSourceFromCachedRows()
            }
        }
        .onChange(of: searchCoordinator.results) { _, _ in
            let shouldSelectTop = shouldAutoSelectFirstSearchResult
            withPreservedSearchFocus {
                updateCachedRows()
                let hasValidSelection = selection.map { cachedRowByID[$0] != nil } ?? false
                if let first = cachedRows.first, (shouldSelectTop || !hasValidSelection) {
                    shouldAutoSelectFirstSearchResult = false
                    setActiveSelection(first.id, source: first.source, userInitiated: false)
                    scrollToSelectionToken &+= 1
                }
                refreshSelectionSourceFromCachedRows()
            }
        }
        .onChange(of: unified.queryDraft) { _, newValue in
            searchSortChosen = false
            shouldAutoSelectFirstSearchResult = !newValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
	    }

	    private var footerIsBusy: Bool {
	        unified.isIndexing
	        || unified.isProcessingTranscripts
	        || searchCoordinator.isRunning
	        || unified.launchState.overallPhase < .ready
	    }

	    private var sessionListEmptyState: UnifiedSessionListEmptyState? {
	        // An empty single-field search is explained by the scope bar, which offers Everything instead.
	        if searchCoordinator.field != nil, searchCoordinator.isRanked, !searchCoordinator.isRunning,
	           !unified.queryDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return nil }
	        return UnifiedSessionListEmptyStatePolicy.state(
	            hasRows: !cachedRows.isEmpty,
	            isIndexing: unified.isIndexing,
	            launchPhase: unified.launchState.overallPhase,
	            hasDisplayedSessions: unified.launchState.hasDisplayedSessions,
	            indexingError: unified.indexingError,
	            isDatasetChurning: isDatasetChurning,
	            isSearchRunning: searchCoordinator.isRunning,
                isFiltered: hasSessionSearchQuery || !sessionScope.isEmpty
	        )
	    }

	    @ViewBuilder
	    private func sessionListEmptyStateView(_ state: UnifiedSessionListEmptyState) -> some View {
	        VStack(spacing: LayoutTokens.sm) {
	            switch state {
	            case .indexing:
	                ProgressView()
	                    .controlSize(.small)
	                Text("Indexing sessions…")
	                    .font(.headline)
	                if unified.coreIndexingProgress.total > 0 {
	                    Text("\(unified.coreIndexingProgress.processed) of \(unified.coreIndexingProgress.total) sessions",
	                         comment: "Empty state progress count while scanning sessions.")
	                        .font(.callout)
	                        .monospacedDigit()
	                        .foregroundStyle(.secondary)
	                } else if let detail = UnifiedSessionListEmptyStatePolicy.indexingDetail(
                        launchPhase: unified.launchState.overallPhase) {
	                    Text(String(localized: detail))
	                        .font(.callout)
	                        .foregroundStyle(.secondary)
	                }
	            case .updating:
	                ProgressView()
	                    .controlSize(.small)
	                Text("Updating sessions…")
	                    .font(.headline)
	            case .searching:
	                ProgressView()
	                    .controlSize(.small)
	                Text("Searching…")
	                    .font(.headline)
	            case .failed:
	                Image(systemName: "exclamationmark.triangle")
	                    .font(.title2)
	                    .foregroundStyle(.secondary)
	                Text("Session index unavailable")
	                    .font(.headline)
	                Text("Refresh to try indexing again.")
	                    .font(.callout)
	                    .foregroundStyle(.secondary)
	            case .filtered:
	                Image(systemName: "line.3.horizontal.decrease.circle")
	                    .font(.title2)
	                    .foregroundStyle(.secondary)
	                Text("No matching sessions")
	                    .font(.headline)
                    SessionScopeMenu(scope: sessionScope)
                    if footerIsFiltered {
                        Button("Clear filters", action: clearListFilters)
                    }
	            case .noSessions:
	                Image(systemName: "text.bubble")
	                    .font(.title2)
	                    .foregroundStyle(.secondary)
	                Text("No sessions yet")
	                    .font(.headline)
	                Text("Sessions will appear here after an agent records one.")
	                    .font(.callout)
	                    .foregroundStyle(.secondary)
                    Button("Refresh") { unified.refresh() }
	            }
        }
	        .multilineTextAlignment(.center)
	        .padding(LayoutTokens.xl)
	    }

	    private var footerStatusText: String {
	        if unified.launchState.overallPhase < .ready {
	            return String(localized: unified.launchState.overallPhase.statusDescription)
	        }
	        if unified.coreIndexingDisplayMode == .syncing {
	            let progress = unified.coreIndexingProgress
	            if progress.total > 0, let percent = progress.percent {
	                return String(localized: "Syncing updates \(progress.processed)/\(progress.total) (\(percent)%)…", comment: "Footer progress while syncing changed sessions.")
	            }
	            if progress.processed > 0 {
	                return String(localized: "Syncing updates (\(progress.processed))…", comment: "Footer progress while syncing sessions when the total is unknown.")
	            }
	            return String(localized: "Syncing updates…", comment: "Footer status while syncing changed sessions.")
	        }
	        if unified.coreIndexingDisplayMode == .indexing || unified.isIndexing {
	            let progress = unified.coreIndexingProgress
	            if progress.total > 0 {
	                if let percent = progress.percent {
	                    return String(localized: "Indexing \(progress.processed)/\(progress.total) sessions (\(percent)%)…", comment: "Footer progress while indexing sessions.")
	                }
	                return String(localized: "Indexing \(progress.processed)/\(progress.total) sessions…", comment: "Footer progress while indexing sessions without a percentage.")
	            }
	            if progress.processed > 0 {
	                return String(localized: "Indexing \(progress.processed) sessions…", comment: "Footer progress while indexing sessions when the total is unknown.")
	            }
	            return String(localized: "Indexing sessions…", comment: "Footer status while indexing sessions.")
	        }
	        if unified.isProcessingTranscripts {
	            return String(localized: "Processing transcripts (core index)…", comment: "Footer status while indexing transcript content.")
	        }
	        if searchCoordinator.isRunning {
	            return String(localized: "Searching…", comment: "Footer status while session search is running.")
	        }
	        return ""
	    }

	    /// True while a filter the footer can actually undo is narrowing the list.
	    /// Deliberately NOT "cachedRows.count != cachedTotalSessionCount": rows also
	    /// lag behind during search churn, and offering to clear filters when none
	    /// are set produces a control that changes nothing when pressed. This set
	    /// must stay in step with `clearListFilters()`.
    private var footerIsFiltered: Bool {
        hasSessionSearchQuery || !sessionScope.recoveries.isEmpty
    }

    private var hasSessionSearchQuery: Bool {
        !unified.queryDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var sessionScope: SessionScope {
        var scope = SessionScope()
        scope.hiddenRoots = unified.hiddenProjectRoots
        if unified.showFavoritesOnly {
            scope.add(String(localized: "Saved Only"), String(localized: "Show unsaved sessions")) {
                unified.showFavoritesOnly = false
            }
        }
        if showActiveSessionsOnly {
            scope.add(String(localized: "Live sessions only"), String(localized: "Show inactive sessions")) {
                showActiveSessionsOnly = false
            }
        }
        if let project = unified.projectSelection {
            let label = project.disambiguationPath.map { "\(project.displayName) (\($0))" } ?? project.displayName
            scope.add(label, String(localized: "Show all projects")) { applyProjectSelection(nil) }
        }
        if unified.showArchivedCodexDesktopOnly, unified.isSourceActive(.codex) {
            scope.add(String(localized: "Codex archived only"), String(localized: "Include non-archived Codex sessions")) {
                unified.showArchivedCodexDesktopOnly = false
            }
        }
        if unified.showArchivedClaudeDesktopOnly, unified.isSourceActive(.claude) {
            scope.add(String(localized: "Claude archived only"), String(localized: "Include non-archived Claude sessions")) {
                unified.showArchivedClaudeDesktopOnly = false
            }
        }
        if unified.hasCommandsOnly {
            scope.add(String(localized: "Commands only"), String(localized: "Include sessions without commands")) {
                unified.hasCommandsOnly = false
            }
        }
        if unified.dateFrom != nil || unified.dateTo != nil {
            scope.add(String(localized: "Date range"), String(localized: "Clear date range")) {
                unified.dateFrom = nil
                unified.dateTo = nil
                restartSearchForActiveQuery()
            }
        }
        if let model = unified.selectedModel {
            scope.add(model, String(localized: "Show all models")) {
                unified.selectedModel = nil
                restartSearchForActiveQuery()
            }
        }
        if unified.selectedKinds != Set(SessionEventKind.allCases) {
            scope.add(String(localized: "Event types"), String(localized: "Show all event types")) {
                unified.selectedKinds = Set(SessionEventKind.allCases)
                restartSearchForActiveQuery()
            }
        }
        for source in SessionSource.allCases where unified.isAgentEnabled(source) && !unified.isSourceActive(source) {
            scope.add(String(localized: "\(source.displayName) hidden"), String(localized: "Show \(source.displayName)")) {
                includeBinding(for: source).wrappedValue = true
            }
        }
        return scope
    }

    private func clearListFilters() {
        unified.queryDraft = ""
        unified.query = ""
        for recovery in sessionScope.recoveries {
            recovery.apply()
        }
        unified.recomputeNow()
        searchCoordinator.clear()
    }

	    private var footerQuotas: [QuotaData] {
	        // Footer switched off: no meters, whatever tracking is doing. Tracking itself
	        // keeps running for the menu bar and the Quota Meter.
	        guard showFooterUsage else { return [] }
	        var out: [QuotaData] = []
	        if codexAgentEnabled && codexUsageEnabled {
	            out.append(.codex(from: codexUsageModel))
	        }
	        if claudeAgentEnabled && claudeUsageEnabled {
	            out.append(.claude(from: claudeUsageModel))
	        }
	        return out
	    }

	    @MainActor
	    private func updateFooterUsageVisibility() {
	        // `stripVisible` is only the FOOTER's claim on polling — the menu bar and a
	        // visible/pinned Quota Meter register their own (see propagateVisibility), so
	        // hiding the footer stops it asking for refreshes without starving them.
	        codexUsageModel.setStripVisible(showFooterUsage && codexAgentEnabled && codexUsageEnabled)
	        claudeUsageModel.setStripVisible(showFooterUsage && claudeAgentEnabled && claudeUsageEnabled)
	    }

    private func restoreFromArchive(_ session: Session) {
        guard let path = unified.claudeArchiveSidecarPath(for: session) else { return }
        do {
            try ClaudeArchiveRestore.restore(sidecarPath: path) // reads the gate via isEnabled
            showRestoredRelaunch = true
            // Optimistic overlay mutation: clear the archived flag in place.
            if let key = session.claudeArchiveJoinKey, var rec = unified.claudeArchive[key] {
                rec = ClaudeDesktopSidecarRecord(cliSessionID: rec.cliSessionID, title: rec.title,
                                                 isArchived: false, autoArchiveExempt: true,
                                                 sidecarPath: rec.sidecarPath, modifiedAt: rec.modifiedAt)
                unified.applyOptimisticClaudeArchive(rec, for: key)
            }
        } catch {
            NSLog("Claude archive restore failed: \(error)")
        }
    }

    private func copySessionID(_ id: String) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(id, forType: .string)
    }

    private func copyableSessionID(for session: Session) -> String? {
        if session.isSideChat {
            return nonEmptySessionID(session.parentSessionID)
        }
        if session.source == .antigravity {
            return AntigravitySessionIDHelper.deriveSessionID(from: session)
        }
        if session.source == .openclaw, session.id.hasPrefix("openclaw:") {
            // Internal key is "openclaw:<agent>:<uuid>"; the OpenClaw session id is the uuid.
            let parts = session.id.split(separator: ":", maxSplits: 2, omittingEmptySubsequences: false)
            if parts.count == 3 { return nonEmptySessionID(String(parts[2])) }
        }
        return nonEmptySessionID(session.id)
    }

    private func nonEmptySessionID(_ value: String?) -> String? {
        guard let value = value?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else {
            return nil
        }
        return value
    }

    /// Same shape as `canResumeSession`: the registry gate is a source-level pre-filter,
    /// and the per-source arms below stay because several of them are narrower than it
    /// (codex additionally needs a resolvable session id, antigravity a derivable one).
    private func canCopyResumeCommand(_ session: Session, antigravityCLISessionID: String? = nil) -> Bool {
        guard session.source.descriptor.supportsResume else { return false }
        switch session.source {
        case .claude:
            return true // falls back to --continue
        case .codex:
            return canResumeCodexInCLI(session)
                && (session.codexInternalSessionID != nil || session.codexFilenameUUID != nil)
        case .opencode:
            return true // session.id is the SQLite session ID; falls back to --continue
        case .hermes:
            return true
        case .copilot:
            return true // session.id from session.start; falls back to --continue
        case .cursor:
            return session.surface != .acp // ACP persists through ACP session/load, not Cursor CLI resume
        case .pi:
            return true // session file path or id; falls back to --continue
        case .kimi:
            // session.id is the on-disk session dir. `--continue` is only a
            // valid fallback when the working directory is known, so
            // copyResumeCommand may still decline; see its .kimi arm.
            return true
        case .grok:
            // session.id is the on-disk session dir (a bare UUIDv7).
            // `--continue` is only a valid fallback when the working directory
            // is known, so copyResumeCommand may still decline; see its .grok arm.
            return true
        case .qwen:
            // The installed CLI resolves IDs only from active `chats`.
            return QwenResumeEligibility.canCopyResumeCommand(session)
        case .devin:
            // session.id is the `sessions.id` slug, which `--resume` accepts
            // directly. `--continue` remains the fallback when it is absent.
            // A probe that advertised neither flag yields no plan; mirror that
            // here so the menu item disables instead of silently doing nothing.
            // Must stay the pure predicate: `copyCommandPlan` heals a stale cache
            // by writing published state and spawning a probe, which is not
            // something a ViewBuilder may do.
            return DevinSettings.shared.canBuildCopyCommandPlan(sessionID: session.id)
        case .fx:
            // session.id is the on-disk session directory name, which
            // `--resume <id>` accepts directly. `--continue` remains the
            // fallback when it is absent. A probe that advertised neither flag
            // yields no plan; mirror that here so the menu item disables
            // instead of silently doing nothing.
            // Must stay the pure predicate: `copyCommandPlan` heals a stale cache
            // by writing published state and spawning a probe, which is not
            // something a ViewBuilder may do.
            return FxSettings.shared.canBuildCopyCommandPlan(sessionID: session.id)
        case .antigravity:
            return AntigravitySessionIDHelper.isCLI(session)
                && (antigravityCLISessionID ?? AntigravitySessionIDHelper.deriveSessionID(from: session)) != nil
        case .droid, .openclaw, .cline, .deepseekHarness:
            // Old `default: return false` — no resume command exists to copy. Unreachable
            // behind the `supportsResume` guard; explicit so a new source must decide.
            return false
        }
    }

    private func copyResumeCommand(_ session: Session, antigravityCLISessionID: String? = nil) {
        // Clear only when there is something to write. Several arms below bail
        // out on a `guard` -- an unresolvable session id, a Kimi session with no
        // working directory -- and clearing up front meant those refusals wiped
        // whatever the user already had on the clipboard and put nothing back.
        let write: (String) -> Void = { command in
            let pasteboard = NSPasteboard.general
            pasteboard.clearContents()
            pasteboard.setString(command, forType: .string)
        }

        guard session.source.descriptor.supportsResume else { return }
        guard session.surface != .acp else { return }

        switch session.source {
        case .claude:
            let settings = ClaudeResumeSettings.shared
            let sid = ClaudeSessionIDHelper.deriveSessionID(from: session)
            let wd = ClaudeSessionIDHelper.projectRoot(for: session)
            let binary = settings.binaryPath.isEmpty ? "claude" : settings.binaryPath
            let builder = ClaudeResumeCommandBuilder()
            let core: String
            if let id = sid, !id.isEmpty {
                core = "\(builder.shellQuoteIfNeeded(binary)) --resume \(builder.shellQuoteIfNeeded(id))"
            } else {
                core = "\(builder.shellQuoteIfNeeded(binary)) --continue"
            }
            let command = wd.map { "cd \(builder.shellQuoteIfNeeded($0.path)) && \(core)" } ?? core
            write(command)

        case .codex:
            let settings = CodexResumeSettings.shared
            guard let sid = session.codexInternalSessionID ?? session.codexFilenameUUID else { return }
            let wd = settings.effectiveWorkingDirectory(for: session)
            let binary = settings.binaryOverride.isEmpty ? "codex" : settings.binaryOverride
            let builder = CodexResumeCommandBuilder()
            let core = "\(builder.shellQuoteIfNeeded(binary)) resume \(builder.shellQuoteIfNeeded(sid))"
            let command = wd.map { "cd \(builder.shellQuoteIfNeeded($0)) && \(core)" } ?? core
            write(command)

        case .opencode:
            let settings = OpenCodeSettings.shared
            let sid = session.id
            let wd = settings.effectiveWorkingDirectory(for: session)
            let binary = settings.binaryPath.isEmpty ? "opencode" : settings.binaryPath
            let builder = OpenCodeResumeCommandBuilder()
            let core: String
            if !sid.isEmpty {
                core = "\(builder.shellQuoteIfNeeded(binary)) --session \(builder.shellQuoteIfNeeded(sid))"
            } else {
                core = "\(builder.shellQuoteIfNeeded(binary)) --continue"
            }
            let command = wd.map { "cd \(builder.shellQuoteIfNeeded($0.path)) && \(core)" } ?? core
            write(command)

        case .hermes:
            let settings = HermesSettings.shared
            let sid = session.id
            let wd = effectiveWorkingDirectoryURL(for: session)
            let binary = settings.binaryPath.isEmpty ? "hermes" : settings.binaryPath
            let builder = HermesResumeCommandBuilder()
            let core = !sid.isEmpty
                ? "\(builder.shellQuoteIfNeeded(binary)) --resume \(builder.shellQuoteIfNeeded(sid))"
                : "\(builder.shellQuoteIfNeeded(binary)) --continue"
            let command = wd.map { "cd \(builder.shellQuoteIfNeeded($0.path)) && \(core)" } ?? core
            write(command)

        case .copilot:
            let settings = CopilotSettings.shared
            let sid = session.id
            let wd = settings.effectiveWorkingDirectory(for: session)
            let binary = settings.binaryPath.isEmpty ? "copilot" : settings.binaryPath
            let builder = CopilotResumeCommandBuilder()
            let core: String
            if !sid.isEmpty {
                core = "\(builder.shellQuoteIfNeeded(binary)) --resume=\(builder.shellQuoteIfNeeded(sid))"
            } else {
                core = "\(builder.shellQuoteIfNeeded(binary)) --continue"
            }
            let command = wd.map { "cd \(builder.shellQuoteIfNeeded($0.path)) && \(core)" } ?? core
            write(command)

        case .cursor:
            let settings = CursorSettings.shared
            let sid = session.id
            let wd = settings.effectiveWorkingDirectory(for: session)
            let plan = settings.copyCommandPlan(sessionID: sid)
            let builder = CursorResumeCommandBuilder()
            guard let core = try? builder.makeCoreCommand(strategy: plan.strategy, binaryCommand: plan.binary) else { return }
            let command = wd.map { "cd \(builder.shellQuoteIfNeeded($0.path)) && \(core)" } ?? core
            write(command)

        case .pi:
            let settings = PiSettings.shared
            let sid = session.id
            let wd = settings.effectiveWorkingDirectory(for: session)
            guard let plan = settings.copyCommandPlan(sessionID: sid) else { return }
            let builder = PiResumeCommandBuilder()
            guard let core = try? builder.makeCoreCommand(strategy: plan.strategy,
                                                          binaryCommand: plan.binary,
                                                          sessionDirectory: plan.sessionDirectory?.path) else { return }
            let command = wd.map { "cd \(builder.shellQuoteIfNeeded($0.path)) && \(core)" } ?? core
            write(command)

        case .kimi:
            let settings = KimiSettings.shared
            let wd = effectiveWorkingDirectoryURL(for: session)
            guard let plan = settings.copyCommandPlan(sessionID: session.id) else { return }
            // Same refusal as KimiResumeCoordinator: `--continue` resolves
            // against the working directory, so without a `cd` it would hand the
            // user a command that reopens an unrelated session.
            if case .continueMostRecent = plan.strategy, wd == nil { return }
            let builder = KimiResumeCommandBuilder()
            guard let core = try? builder.makeCoreCommand(strategy: plan.strategy,
                                                          binaryCommand: plan.binary) else { return }
            let command = wd.map { "cd \(builder.shellQuoteIfNeeded($0.path)) && \(core)" } ?? core
            write(command)

        case .grok:
            let settings = GrokSettings.shared
            let wd = effectiveWorkingDirectoryURL(for: session)
            guard let plan = settings.copyCommandPlan(sessionID: session.id) else { return }
            // Same refusal as GrokResumeCoordinator: `--continue` resolves
            // against the working directory, so without a `cd` it would hand the
            // user a command that reopens an unrelated session.
            if case .continueMostRecent = plan.strategy, wd == nil { return }
            let builder = GrokResumeCommandBuilder()
            guard let core = try? builder.makeCoreCommand(strategy: plan.strategy,
                                                          binaryCommand: plan.binary) else { return }
            let command = wd.map { "cd \(builder.shellQuoteIfNeeded($0.path)) && \(core)" } ?? core
            write(command)

        case .qwen:
            let storageContext = QwenResumeEligibility.configuredStorageContext()
            guard QwenResumeEligibility.canCopyResumeCommand(
                session,
                storageContext: storageContext
            ) else { return }
            let settings = QwenSettings.shared
            let wd = effectiveWorkingDirectoryURL(for: session)
            guard let plan = settings.copyCommandPlan(sessionID: session.id) else { return }
            if case .continueMostRecent = plan.strategy, wd == nil { return }
            let builder = QwenResumeCommandBuilder()
            guard let core = try? builder.makeCoreCommand(strategy: plan.strategy,
                                                          binaryCommand: plan.binary,
                                                          storageEnvironmentOverride: storageContext.environmentOverride) else { return }
            let command = wd.map { "cd \(ShellQuoting.quoteIfNeeded($0.path)) && \(core)" } ?? core
            write(command)

        case .devin:
            let settings = DevinSettings.shared
            let wd = effectiveWorkingDirectoryURL(for: session)
            guard let plan = settings.copyCommandPlan(sessionID: session.id) else { return }
            // Same refusal as DevinResumeCoordinator: `--continue` resolves
            // against the working directory, so without a `cd` it would hand the
            // user a command that reopens an unrelated session.
            if case .continueMostRecent = plan.strategy, wd == nil { return }
            let builder = DevinResumeCommandBuilder()
            guard let core = try? builder.makeCoreCommand(strategy: plan.strategy,
                                                          binaryCommand: plan.binary) else { return }
            let command = wd.map { "cd \(builder.shellQuoteIfNeeded($0.path)) && \(core)" } ?? core
            write(command)

        case .fx:
            let settings = FxSettings.shared
            let wd = effectiveWorkingDirectoryURL(for: session)
            guard let plan = settings.copyCommandPlan(sessionID: session.id) else { return }
            // Same refusal as FxResumeCoordinator: `--continue` reopens the
            // latest session for the workspace, so without a `cd` it would hand
            // the user a command that reopens an unrelated session.
            if case .continueMostRecent = plan.strategy, wd == nil { return }
            let builder = FxResumeCommandBuilder()
            guard let core = try? builder.makeCoreCommand(strategy: plan.strategy,
                                                          binaryCommand: plan.binary) else { return }
            let command = wd.map { "cd \(builder.shellQuoteIfNeeded($0.path)) && \(core)" } ?? core
            write(command)

        case .antigravity:
            guard AntigravitySessionIDHelper.isCLI(session) else { return }
            let settings = AntigravityCLISettings.shared
            guard let sid = antigravityCLISessionID ?? AntigravitySessionIDHelper.deriveSessionID(from: session) else { return }
            let wd = settings.effectiveWorkingDirectory(for: session)
            let binary = settings.binaryOverride.isEmpty ? "agy" : settings.binaryOverride
            let builder = AntigravityResumeCommandBuilder()
            let core = "\(builder.shellQuoteIfNeeded(binary)) --conversation \(builder.shellQuoteIfNeeded(sid))"
            let command = wd.map { "cd \(builder.shellQuoteIfNeeded($0.path)) && \(core)" } ?? core
            write(command)

        case .droid, .openclaw, .cline, .deepseekHarness:
            // Old `default: break` — neither ships a resume command to copy. Unreachable
            // behind the `supportsResume` guard above; explicit so a new source
            // cannot silently become a no-op here.
            break
        }
    }

    private var transcriptPane: some View {
		        return ZStack {
	            // Base host is always mounted to keep a stable split subview identity
	            TranscriptHostView(kind: settledSelectedSession?.source
                                   ?? settledSelectionSource
                                   ?? lastSelectedSource,
	                               selection: settledSelection,
	                               catalog: catalog)
                .environmentObject(focusCoordinator)
                .environmentObject(searchState)
                .id("transcript-host")
                .transaction { txn in txn.disablesAnimations = true }
                // Keep provider views mounted, but let this pane alone own the
                // empty-selection message instead of painting two placeholders.
                .opacity(settledSelection == nil ? 0 : 1)
                .allowsHitTesting(settledSelection != nil)
                .accessibilityHidden(settledSelection == nil)

            if shouldShowLaunchOverlay {
                launchBlockingTranscriptOverlay()
            } else if let s = settledSelectedSession {
                if !s.isSideChat && !CodexRolloutStorage.exists(atPath: s.filePath) {
                    let providerName: String = s.source.descriptor.shortLabel
                    let accent: Color = sourceAccent(s)
                    VStack(spacing: 12) {
                        Label("Session file not found", systemImage: "exclamationmark.triangle.fill")
                            .font(.headline)
                            .foregroundStyle(accent)
                        Text("This \(providerName) session was removed by the system or CLI.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        HStack(spacing: 12) {
                            Button("Remove") { if let id = settledSelection { unified.removeSession(id: id) } }
                                .buttonStyle(.borderedProminent)
                            Button("Re-scan") { unified.refresh() }
                                .buttonStyle(.bordered)
                            Button("Locate…") { revealParentOfMissing(s) }
                                .buttonStyle(.bordered)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color(nsColor: .textBackgroundColor))
                } else if s.source == .antigravity, antigravityIndexer.unreadableSessionIDs.contains(s.id) {
                    VStack(spacing: 12) {
                        Label("Could not open session", systemImage: "exclamationmark.triangle.fill")
                            .font(.headline)
                            .foregroundStyle(sourceAccent(s))
                        Text("This Antigravity session could not be parsed. It may be truncated or corrupted.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        HStack(spacing: 12) {
                            Button("Open in Finder") { revealSessionFile(s) }
                                .buttonStyle(.borderedProminent)
                            Button("Re-scan") { unified.refresh() }
                                .buttonStyle(.bordered)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color(nsColor: .textBackgroundColor))
                }
            } else if settledSelection == nil {
                Text("Select a session to view transcript")
                    .foregroundColor(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .transaction { txn in txn.disablesAnimations = true }
        .simultaneousGesture(TapGesture().onEnded {
            NotificationCenter.default.post(name: .collapseInlineSearchIfEmpty, object: nil)
        })
    }

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        if #available(macOS 26.0, *) {
            ToolbarItemGroup(placement: .primaryAction) {
                sessionActionControls
            }
            .sharedBackgroundVisibility(.hidden)
        } else {
            ToolbarItemGroup(placement: .automatic) {
                sessionActionControls
            }
        }
    }

    /// Session-list controls shared by all split layouts.
    private var sessionListFilterModel: SessionListFilterModel {
        var pinned: [AgentToolbarSpec] = []
        if codexAgentEnabled {
            pinned.append(AgentToolbarSpec(id: SessionSource.codex.rawValue, title: "Codex", color: .agentCodex,
                                           isOn: $unified.includeCodex, shortcut: "1"))
        }
        if claudeAgentEnabled {
            pinned.append(AgentToolbarSpec(id: SessionSource.claude.rawValue, title: "Claude", color: .agentClaude,
                                           isOn: $unified.includeClaude, shortcut: "2"))
        }
        return SessionListFilterModel(
            liveOnly: $showActiveSessionsOnly,
            liveFeatureEnabled: liveSessionsFeatureEnabled,
            hierarchy: $showSubagentHierarchy,
            isHierarchyBrowsing: isHierarchyBrowsing,
            folding: foldingBinding,
            hasGroups: !currentExpandableParentIDs.isEmpty,
            pinnedAgents: pinned,
            otherAgents: enabledOtherAgentSpecs,
            isMonochrome: stripMonochrome,
            hiddenProjectRoots: unified.hiddenProjectRoots
        )
    }

    // Ranked by how often a control is reached for without thinking. Three
    // action glyphs, two view toggles, and one menu for everything that is
    // looked for rather than reflexed at — a named menu row is more
    // discoverable than an unlabelled glyph, not less.
    @ViewBuilder
    private var sessionActionControls: some View {
            ToolbarIconButton(
                help: liveSessionsFeatureEnabled
                    ? "Open the Quota Meter."
                    : "Enable live session detection (Beta) in Settings → Quota Meter."
            ) { _ in
                ToolbarIcon(systemName: "rectangle.3.group")
            } action: {
                QuotaMeterPresentationCoordinator.shared.showQuotaMeter()
            }
            .disabled(!liveSessionsFeatureEnabled)
            .accessibilityLabel(Text("Quota Meter"))

            resumeControl

            ToolbarGroupDivider()

            ToolbarIconToggle(
                isOn: $showTranscriptWindow,
                onSymbol: "sidebar.right",
                offSymbol: "sidebar.right",
                help: showTranscriptWindow ? "Hide Transcript window" : "Show Transcript window",
                activeColor: .primary,
                accessibilityLabel: "Transcript Window"
            )

            // A meter, not an "about" glyph: the panel reports what the session
            // consumed. `info.circle` reads as Help everywhere else in macOS and
            // sat one slot from the sidebar toggle at identical weight.
            ToolbarIconToggle(
                isOn: $showSessionInfo,
                onSymbol: "gauge.with.needle.fill",
                offSymbol: "gauge.with.needle",
                help: showSessionInfo ? "Hide Session info (⇧⌘I)" : "Show Session info (⇧⌘I)",
                activeColor: .primary,
                accessibilityLabel: "Session info"
            )
            .disabled(!showTranscriptWindow)

            ToolbarGroupDivider()

            mainOverflowMenu

            // Menu content is built lazily, so a shortcut declared only inside
            // `mainOverflowMenu` is dead until the menu is first opened. Same
            // workaround the source pills already use when they collapse into
            // AgentOverflowMenu.
            overflowMenuShortcuts
    }

    private var windowCommandAvailability: SessionWindowCommands.Availability {
        let session = selectedSession
        return .init(
            resume: canResumeSelectedSession,
            copyResumeCommand: session.map { canCopyResumeCommand($0) } ?? false,
            open: session.map { rowOpenAction(for: $0) != nil } ?? false,
            setFolding: !currentExpandableParentIDs.isEmpty
        )
    }

    private func updateWindowCommands(_ availability: SessionWindowCommands.Availability) {
        windowCommands.update(
            availability,
            resume: { if canResumeSelectedSession { resumeSelectedSession() } },
            copyResumeCommand: {
                if let session = selectedSession, canCopyResumeCommand(session) { copyResumeCommand(session) }
            },
            open: {
                if let session = selectedSession { openChat(session) }
            },
            setFolding: { applyGroupFolding($0) }
        )
    }

    @ViewBuilder
    private var resumeControl: some View {
        if let session = selectedSession, AntigravitySessionIDHelper.isDesktop(session) {
            Menu {
                Button("Open Antigravity") { openAntigravityDesktop() }
                copyAntigravityConversationIDAction(session)
            } label: {
                Label("Antigravity", systemImage: "macwindow")
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
        } else {
            terminalResumeControl
        }
    }

    private func copyAntigravityConversationIDAction(_ session: Session) -> some View {
        let id = AntigravitySessionIDHelper.deriveSessionID(from: session)
        return Button("Copy Conversation ID") {
            if let id { copySessionID(id) }
        }
        .disabled(id == nil)
    }

    private var terminalResumeControl: some View {
        HStack(spacing: LayoutTokens.xs) {
            Button(action: resumeSelectedSession) {
                HStack(spacing: LayoutTokens.xs) {
                    Image(systemName: "terminal")
                    Text("Resume")
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(Text(resumeUnavailableReason ?? String(localized: "Resume in \(CodexLaunchMode.selectedResumeTerminalTitle())")))

            Menu {
                resumeMenuActions
            } label: {
                Image(systemName: "chevron.down")
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, LayoutTokens.xs)
                    .contentShape(Rectangle())
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Resume options")
            .accessibilityLabel(Text("Resume options"))
        }
        .agentPillSurface(horizontal: 10, vertical: 5)
        .fixedSize(horizontal: true, vertical: false)
    }

    @ViewBuilder
    private var resumeMenuActions: some View {
        if let session = selectedSession {
            Button("Resume in \(CodexLaunchMode.selectedResumeTerminalTitle())") { resume(session) }
                .disabled(!canResumeSelectedSession)
            if let reason = resumeUnavailableReason { Text(reason) }
            if session.source == .codex, !session.isSideChat {
                Button("Continue in Codex Desktop") { openInCodexApp(session) }
                    .disabled(CodexResumeCoordinator.appSessionID(for: session) == nil)
            }
            Button("Copy Resume Command") { copyResumeCommand(session) }
                .disabled(!canCopyResumeCommand(session))
        } else {
            Text("Select a session to resume")
        }
    }

    private var resumeUnavailableReason: String? {
        guard let session = selectedSession else { return String(localized: "Select a session to resume") }
        guard !canResumeSelectedSession else { return nil }
        if session.isSideChat || session.isClaudeWorkflowSubagent {
            return String(localized: "Resume the parent session to continue this work")
        }
        if !session.source.descriptor.supportsResume {
            return String(localized: "\(session.source.displayName) does not support Resume here")
        }
        return String(localized: "This session cannot be resumed in a terminal")
    }

    private func resumeSelectedSession() {
        if let reason = resumeUnavailableReason {
            showActionAlert(message: reason)
        } else if let session = selectedSession {
            resume(session)
        }
    }

    @ViewBuilder
    private var overflowMenuShortcuts: some View {
        hiddenShortcut(key: "k", modifiers: .command) {
            NotificationCenter.default.post(name: .toggleAnalyticsWindow, object: nil)
        }
        hiddenShortcut(key: "o", modifiers: [.command, .shift]) {
            if let s = selectedSession { openDir(s) }
        }
        hiddenShortcut(key: "r", modifiers: .command) {
            guard !unified.isIndexing, !unified.isProcessingTranscripts else { return }
            activeCodexSessions.refreshNow()
            unified.refresh()
        }
    }

    private func hiddenShortcut(key: KeyEquivalent,
                                modifiers: EventModifiers,
                                action: @escaping () -> Void) -> some View {
        Button("", action: action)
            .keyboardShortcut(key, modifiers: modifiers)
            .opacity(0)
            .frame(width: 0, height: 0)
            .accessibilityHidden(true)
    }

    /// The analytics build state used to be a badge on a glyph. As a menu row it
    /// says the state in words instead, which is the whole reason the item moved.
    private var layoutMenuTitle: String {
        layoutMode == .vertical
            ? String(localized: "Switch to Horizontal Split")
            : String(localized: "Switch to Vertical Split")
    }

    private var analyticsMenuTitle: String {
        switch analyticsPhase {
        case .queued, .building: return String(localized: "Analytics (building…)")
        case .failed: return String(localized: "Analytics (last build failed)")
        case .canceled: return String(localized: "Analytics (build canceled)")
        case .ready, .idle:
            if analyticsIsStale { return String(localized: "Analytics (update available)") }
            return analyticsReady
                ? String(localized: "Analytics")
                : String(localized: "Analytics (build required)")
        }
    }

    /// Everything below daily use. Each item keeps its shortcut and gains a name.
    @ViewBuilder
    private var mainOverflowMenu: some View {
        Menu {
            Button(analyticsMenuTitle) {
                NotificationCenter.default.post(name: .toggleAnalyticsWindow, object: nil)
            }

            Divider()

            Button("Reveal Working Directory in Finder") {
                if let s = selectedSession { openDir(s) }
            }
            .disabled(selectedSession == nil)

            Button("Image Browser") { showImagesForSelectedSession(showNoSelectionAlert: true) }
                .disabled(selectedSession == nil)

            Button(layoutMenuTitle) { onToggleLayout() }

            Divider()

            Button(unified.isIndexing || unified.isProcessingTranscripts
                   ? "Reindexing…" : "Reindex Now") {
                activeCodexSessions.refreshNow()
                unified.refresh()
            }
            .disabled(unified.isIndexing || unified.isProcessingTranscripts)

            Divider()

            Button(effectiveColorScheme == .dark ? "Switch to Light Mode" : "Switch to Dark Mode") {
                codexIndexer.toggleDarkLight(systemScheme: systemColorScheme)
            }

            Button("Settings…") {
                PreferencesWindowController.shared.show(indexer: codexIndexer,
                                                        updaterController: updaterController)
            }
        } label: {
            ToolbarIcon(systemName: "ellipsis")
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize(horizontal: true, vertical: false)
        .help("More options")
        .accessibilityLabel(Text("More options"))
    }

    /// Enabled agents other than Codex/Claude (which always render as segmented pills),
    /// in the fixed order they've historically appeared in the toolbar.
    ///
    /// Derived from the registry (K10): a source shows an "other agent" pill exactly when
    /// its descriptor carries a `PillSpec`, which is true for the ten non-Codex/Claude
    /// sources and nobody else. `SessionSourceRegistry.ordered` *is* the historical toolbar
    /// order once Codex and Claude drop out, and title / color / ⌘-shortcut all come from
    /// the descriptor, so adding a source no longer means editing this file. The pinned
    /// values live in `SessionSourceRegistryTests` (pill colors, shortcuts, short labels)
    /// and `ViewRegistryDerivationTests` (the derivation itself).
    private var enabledOtherAgentSpecs: [AgentToolbarSpec] {
        SessionSourceRegistry.ordered.compactMap { adapter -> AgentToolbarSpec? in
            let descriptor = adapter.descriptor
            guard let pill = descriptor.otherAgentPill else { return nil }
            guard unified.isAgentEnabled(descriptor.source) else { return nil }
            return AgentToolbarSpec(
                id: descriptor.source.rawValue,
                title: descriptor.shortLabel,
                color: pill.color,
                isOn: includeBinding(for: descriptor.source),
                // ⌘3–⌘9 are frozen history and run out before hermes/kimi/grok, which is
                // why `PillSpec.shortcut` is optional rather than derived.
                shortcut: pill.shortcut.flatMap(\.first).map { KeyEquivalent($0) }
            )
        }
    }

    /// The source-filter toggle a pill drives. THE one place this view names the registered
    /// `include…` properties, and exhaustive on purpose: a new source has to say
    /// which toggle its pill flips rather than falling through a `default:`.
    private func includeBinding(for source: SessionSource) -> Binding<Bool> {
        switch source {
        case .codex:       return $unified.includeCodex
        case .claude:      return $unified.includeClaude
        case .antigravity: return $unified.includeAntigravity
        case .opencode:    return $unified.includeOpenCode
        case .hermes:      return $unified.includeHermes
        case .copilot:     return $unified.includeCopilot
        case .droid:       return $unified.includeDroid
        case .openclaw:    return $unified.includeOpenClaw
        case .cursor:      return $unified.includeCursor
        case .pi:          return $unified.includePi
        case .kimi:        return $unified.includeKimi
        case .grok:        return $unified.includeGrok
        case .qwen:        return $unified.includeQwen
        case .devin:       return $unified.includeDevin
        case .fx:          return $unified.includeFx
        case .cline:       return $unified.includeCline
        case .deepseekHarness: return $unified.includeDeepSeekHarness
        }
    }

            private var selectedSession: Session? { selection.flatMap { id in cachedRowByID[id] } }
            private var selectedRowIndexInCachedRows: Int? {
                guard let id = selection else { return nil }
                return cachedRowIDs.firstIndex(of: id)
            }
            private var settledSelectedSession: Session? {
                settledSelection.flatMap { id in cachedRowByID[id] }
            }

            private func withPreservedSearchFocus(_ body: () -> Void) {
                searchSelectionFocusGeneration &+= 1
                let gen = searchSelectionFocusGeneration
                isAutoSelectingFromSearch = true
                body()
                DispatchQueue.main.async {
                    if searchSelectionFocusGeneration == gen {
                        isAutoSelectingFromSearch = false
                    }
                }
            }

            private func moveSelectionFromSearch(delta: Int) {
                guard let next = SearchFieldKeyboardPolicy.nextSelection(
                    in: cachedRowIDs,
                    currentSelectionID: selection,
                    delta: delta
                ), let session = cachedRowByID[next.id] else {
                    return
                }
                shouldAutoSelectFirstSearchResult = false
                withPreservedSearchFocus {
                    setActiveSelection(session.id, source: session.source, userInitiated: true)
                    scrollToSelectionToken &+= 1
                }
            }

            private var targetSessionForSearchReturn: Session? {
                if let selected = selectedSession {
                    return rowOpenAction(for: selected) != nil ? selected : nil
                }
                if let first = cachedRows.first, rowOpenAction(for: first) != nil {
                    return first
                }
                return nil
            }

            private var hasOpenableSessionForSearchReturn: Bool {
                targetSessionForSearchReturn != nil
            }

            private func openSelectedSessionFromSearch() -> Bool {
                guard let target = targetSessionForSearchReturn else { return false }
                if selection != target.id {
                    withPreservedSearchFocus {
                        setActiveSelection(target.id, source: target.source, userInitiated: true)
                        scrollToSelectionToken &+= 1
                    }
                }
                openChat(target)
                return true
            }

            static func sideChatParentContexts(for rows: [Session],
                                                       allSessions: [Session]) -> [String: String] {
                let candidates = rows + allSessions
                var titleByParentKey: [String: String] = [:]
                titleByParentKey.reserveCapacity(candidates.count * 2)
                for session in candidates where !session.isSideChat {
                    let title = session.listTitle.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !title.isEmpty else { continue }
                    titleByParentKey[session.id] = title
                    if let internalID = session.codexInternalSessionIDHint?.trimmingCharacters(in: .whitespacesAndNewlines),
                       !internalID.isEmpty {
                        titleByParentKey[internalID] = title
                    }
                }

                var contexts: [String: String] = [:]
                for session in rows where session.isSideChat {
                    guard let parentID = session.parentSessionID?.trimmingCharacters(in: .whitespacesAndNewlines),
                          !parentID.isEmpty else {
                        continue
                    }
                    contexts[session.id] = titleByParentKey[parentID] ?? shortenedParentID(parentID)
                }
                return contexts
            }

            private static func shortenedParentID(_ id: String) -> String {
                guard id.count > 12 else { return id }
                return "\(id.prefix(8))…"
            }

            private var currentExpandableParentIDs: Set<String> {
                guard isHierarchyBrowsing else { return [] }
                return cachedExpandableParentIDs
            }

            private var parentIDForSelectedHierarchyChild: String? {
                UnifiedHierarchyCommandPolicy.parentIDForSelectedHierarchyChild(
                    rowIDs: cachedRowIDs,
                    rowMeta: hierarchyRowMeta,
                    selectedID: selection
                )
            }

            private var foldingBinding: Binding<SessionGroupFolding> {
                Binding(get: { groupFolding }, set: { applyGroupFolding($0) })
            }

            private func applyGroupFolding(_ folding: SessionGroupFolding) {
                guard isHierarchyBrowsing, folding != groupFolding else { return }
                if folding == .collapsed {
                    if let ancestor = parentIDForSelectedHierarchyChild,
                       let parent = cachedRowByID[ancestor] {
                        setActiveSelection(ancestor, source: parent.source, userInitiated: false)
                    }
                }
                groupFolding = folding
            }

            private func loadPersistedCollapsedParentsIfNeeded() {
                guard !hasLoadedPersistedCollapsedParents else { return }
                hasLoadedPersistedCollapsedParents = true
                collapsedParents = Self.decodeCollapsedHierarchyParents(collapsedHierarchyParentsRaw)
            }

            private func persistCollapsedParents() {
                collapsedHierarchyParentsRaw = Self.encodeCollapsedHierarchyParents(collapsedParents)
            }

            private static func encodeCollapsedHierarchyParents(_ ids: Set<String>) -> String {
                ids.sorted().joined(separator: "\n")
            }

            private static func decodeCollapsedHierarchyParents(_ raw: String) -> Set<String> {
                Set(raw.split(separator: "\n").map(String.init))
            }

		    private var tableSingleSelection: Binding<String?> {
	        Binding(
	            get: {
	                guard let id = selection else { return nil }
                    guard UnifiedTableSelectionPolicy.shouldExposeCanonicalSelectionToTable(
                        selectionPresentInRows: cachedVisibleRowIDs.contains(id)
                    ) else {
                        return nil
                    }
	                return id
	            },
	                    set: { newID in
						if let newID {
							let source = cachedRowByID[newID]?.source
							selectionTrace("table set newID=\(newID) source=\(source?.rawValue ?? "nil")")
	                    setActiveSelection(newID, source: source, userInitiated: true)
	                    autoSelectEnabled = false
	                    NotificationCenter.default.post(name: .collapseInlineSearchIfEmpty, object: nil)
	                    return
	                }

	                let shouldClearSelection = UnifiedTableSelectionPolicy
	                    .shouldClearCanonicalSelectionOnTableDeselection(
	                        isDatasetChurning: isDatasetChurning,
	                        currentSelectionID: selection,
		                        visibleRowIDs: cachedVisibleRowIDs
		                    )
	                let userInitiated = isLikelyUserInitiatedTableDeselection()
	                selectionTrace(
		                    "table clear-request current=\(selection ?? "nil") shouldClear=\(shouldClearSelection) userInitiated=\(userInitiated) churning=\(isDatasetChurning) visibleCount=\(cachedVisibleRowIDs.count)"
	                )
	                guard userInitiated else { return }
	                guard shouldClearSelection else { return }
	                setActiveSelection(nil, userInitiated: true)
	                autoSelectEnabled = false
	                NotificationCenter.default.post(name: .collapseInlineSearchIfEmpty, object: nil)
	            }
	        )
	    }

	    @MainActor
	    private func setActiveSelection(_ id: String?, source: SessionSource? = nil, userInitiated: Bool) {
		        selectionTrace("setActiveSelection id=\(id ?? "nil") source=\(source?.rawValue ?? "nil") userInitiated=\(userInitiated)")
	        if userInitiated {
	            hasUserManuallySelected = true
	        }
	        selection = id

	        guard let id else { return }

	        if let source {
	            selectionSource = source
	            lastSelectedSource = source
	            return
	        }

	        if let row = cachedRows.first(where: { $0.id == id }) {
	            selectionSource = row.source
	            lastSelectedSource = row.source
	        }
	    }

	    private var isRowsRebuildInFlight: Bool {
	        appliedRowsRebuildGeneration != rowsRebuildGeneration
	    }

	    private var isSearchingForDefaultSelection: Bool {
	        !unified.queryDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
	            || searchCoordinator.isRunning
	    }

	    private var isSortedByLatestFirst: Bool {
	        unified.sortDescriptor == .init(key: .modified, ascending: false)
	    }

	    @MainActor
	    private func ensureDefaultSelectionIfNeeded() {
	        guard let first = cachedRows.first else { return }
	        guard let candidateID = UnifiedTableSelectionPolicy.defaultSelectionCandidate(
	            currentSelectionID: selection,
	            firstRowID: first.id,
	            hasUserManuallySelected: hasUserManuallySelected,
	            isInitialLaunchSettling: !hasSettledInitialLaunchSelection,
	            isSearching: isSearchingForDefaultSelection,
	            isSortedByLatestFirst: isSortedByLatestFirst
	        ), candidateID == first.id else { return }

	        let applySelection = {
	            setActiveSelection(first.id, source: first.source, userInitiated: false)
	        }
	        // If the user focused search (e.g. via ⌃⌥⌘R or ⌥⌘F) while launch was still
	        // settling, promote the background transcript without stealing search focus.
	        if focusCoordinator.activeFocus == .sessionSearch {
	            withPreservedSearchFocus(applySelection)
	        } else {
	            applySelection()
	        }
	    }

	    @MainActor
	    private func settleInitialLaunchSelectionIfReady() {
	        guard !hasSettledInitialLaunchSelection else { return }
	        guard !isRowsRebuildInFlight else { return }
	        guard unified.launchState.isInitialSessionsSettled else { return }
	        ensureDefaultSelectionIfNeeded()
	        hasSettledInitialLaunchSelection = true
	    }

	    @MainActor
	    private func refreshSelectionSourceFromCachedRows() {
	        guard let id = selection else { return }
	        guard let row = cachedRows.first(where: { $0.id == id }) else { return }
	        selectionSource = row.source
	        lastSelectedSource = row.source
	        selectionTrace("refreshSelectionSource id=\(id) source=\(row.source.rawValue)")
	    }

	    private func isLikelyUserInitiatedTableDeselection() -> Bool {
	        guard let event = NSApp.currentEvent else { return false }
	        switch event.type {
	        case .leftMouseDown, .leftMouseUp,
	             .rightMouseDown, .rightMouseUp,
	             .otherMouseDown, .otherMouseUp,
	             .keyDown:
	            return true
	        default:
	            return false
	        }
	    }

	    private var selectionTraceEnabled: Bool {
	        ProcessInfo.processInfo.environment["AGENTSESSIONS_TRACE_SELECTION"] == "1"
	            || UserDefaults.standard.bool(forKey: "DebugTraceSelection")
	    }

	    private func selectionTrace(_ message: @autoclosure () -> String) {
	        #if DEBUG
	        guard selectionTraceEnabled else { return }
	        print("🧭[Selection] \(message())")
	        #endif
	    }

    private func showImagesForSelectedSession(showNoSelectionAlert: Bool) {
        guard let session = selectedSession else {
            if showNoSelectionAlert {
                showActionAlert(message: "Select a session to view images.")
            }
            return
        }
        CodexImagesWindowController.shared.show(session: session, allSessions: unified.allSessions)
    }

    /// Every resume coordinator returns a result carrying a user-facing error
    /// string, and every call site used to discard it — so a CLI that could not
    /// be found, a Warp that refused the launch, or a session with no working
    /// directory all produced the same thing on screen: nothing at all. Removing
    /// the launch-failure retry made that worse, since users previously got at
    /// least *a* terminal.
    private func reportResumeFailure(launched: Bool, error: String?, source: SessionSource, in window: NSWindow?) {
        guard !launched else { return }
        showActionAlert(message: error ?? "\(resumeAgentLabel(source)) could not resume this session.",
                        in: window)
    }

    /// `preferredWindow` is the window the action started from. Attaching the
    /// sheet there keeps a late failure tied to its origin, and lets it wait
    /// politely if the user has since switched apps, rather than throwing an
    /// app-modal panel over whatever they are now looking at.
    private func showActionAlert(message: String, in preferredWindow: NSWindow? = nil) {
        let alert = NSAlert()
        alert.messageText = message
        if let window = preferredWindow ?? NSApp.keyWindow, window.isVisible {
            alert.beginSheetModal(for: window)
        } else {
            alert.runModal()
        }
    }

	    private func handleSelectionChange(_ id: String?) {
		        guard let id, let s = cachedRowByID[id] else {
                SearchResponsivenessMetrics.shared.clearSelection()
	            cancelAutoJump()
	            selectionPropagationTask?.cancel()
	            selectionPropagationTask = nil
	            settledSelection = nil
	            settledSelectionSource = nil
	            updateFocusedSessionIfNeeded(nil)
		            return
		        }
	        let metrics = SearchResponsivenessMetrics.shared
	        let operation = metrics.operation(source: s.source.rawValue, sessionID: s.id, start: true)
	        metrics.record(.selectionAccepted, operationID: operation, context: .session(s), status: .accepted)
	        ListScrubSignal.shared.noteSelectionChange()
        // Only the cheap, selection-visual-relevant work runs synchronously in
        // this SwiftUI update turn: the row lookup and presence-probe deferral.
        // This is what lets the native selection highlight paint on the NEXT
        // runloop turn instead of waiting behind transcript-pane teardown/reload —
        // see the deferred block below. Search auto-jump is requested from inside
        // that deferred block too (once selection settles), not here.
        activeCodexSessions.deferExpensiveProbesForSelectionOpen()
	        selectionSource = s.source
	        lastSelectedSource = s.source

        if searchState.query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            cancelAutoJump()
        }
        // If a large, unparsed session is clicked during an active search, promote it in the coordinator.
        let sizeBytes = s.fileSizeBytes ?? 0
        if searchCoordinator.isRunning, s.events.isEmpty, sizeBytes >= 10 * 1024 * 1024 {
            searchCoordinator.promote(id: s.id)
        }

        // Everything below triggers transcript-pane work (focus transition,
        // per-source reload/parse, transcript prewarm). It waits for a short
        // stability window instead of just the next runloop turn: key-repeat
        // events during list scrubbing arrive every ~30-90ms, and a next-turn
        // defer always lands between two of them, so the staleness guard used
        // to pass for EVERY scrubbed row — each one fired a full transcript
        // teardown+reload (measured 120-290% CPU, ~1s perceived latency,
        // independent of list size). Debouncing to 150ms — comfortably above
        // the key-repeat interval, but still imperceptible for a single
        // click/arrow-key press — coalesces a whole scrub into one propagation
        // for the row the user actually rests on.
        selectionPropagationTask?.cancel()
        // Sample the flag now, synchronously: isAutoSelectingFromSearch is reset by a
        // DispatchQueue.main.async on the very next runloop turn after search auto-selection
        // sets it, which always fires well before this task's 150ms sleep wakes. Re-reading
        // the @State var inside the propagation body would therefore always observe false.
        let wasAutoSelectingFromSearch = isAutoSelectingFromSearch
        selectionPropagationTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 150_000_000)
            guard !Task.isCancelled, selection == id else { return }
            Perf.event("selectionPropagate", "id=\(id.prefix(8))")
            settledSelection = id
            settledSelectionSource = s.source
            // Count a session-open for the feedback-ask trigger (debounced settle
            // fires once per rested selection, not per key-repeat scrub).
            onboardingCoordinator.noteSessionOpened(id: id)
            // Auto-jump to the first search-term occurrence in the transcript, but only once
            // the transcript pane's own selection (settledSelection) is about to match this id —
            // TranscriptPlainView gates its match on searchState.autoJumpSessionID == session.id,
            // where session.id tracks settledSelection, not the raw (possibly still-scrubbing)
            // selection. Requesting the jump here (instead of eagerly in the raw-selection
            // branch above) keeps the two in lockstep so manual clicks/arrows land the same
            // instant auto-jump the first search-selected result already gets.
            scheduleAutoJump(for: id, anchor: searchCoordinator.hits[SearchCoordinator.SessionKey(s)]?.anchor)
            // When selection is changed due to search auto-selection, do not steal focus or collapse inline search
            if !wasAutoSelectingFromSearch {
                // CRITICAL: Selecting session FORCES cleanup of all search UI (Apple Notes behavior)
                focusCoordinator.perform(.selectSession(id: id))
                NotificationCenter.default.post(name: .collapseInlineSearchIfEmpty, object: nil)
            }
            // Lazy load full session per source. Parse + model build run off-main and the
            // windowed build paints only the tail window, so hydration always proceeds
            // immediately on selection (no manual "Show full transcript" gate).
		            let requestedSelectionReload = reloadSessionForSource(s)
            searchCoordinator.prewarmTranscriptIfNeeded(for: s, allowParsingLightweight: !requestedSelectionReload)
            updateFocusedSessionIfNeeded(s)
        }
    }

    private struct CockpitNavigationTarget {
        let unifiedSessionID: String
        let source: SessionSource?
        let runtimeSessionID: String?
        let logPath: String?
        let workingDirectory: String?
    }

    private func handleNavigateToSessionFromCockpit(_ notification: Notification) {
        guard let unifiedSessionID = notification.object as? String else { return }
        let sourceRaw = notification.userInfo?[CockpitNavigationUserInfoKey.source] as? String
        let source = sourceRaw.flatMap(SessionSource.init(rawValue:))
        let target = CockpitNavigationTarget(
            unifiedSessionID: unifiedSessionID,
            source: source,
            runtimeSessionID: notification.userInfo?[CockpitNavigationUserInfoKey.runtimeSessionID] as? String,
            logPath: notification.userInfo?[CockpitNavigationUserInfoKey.logPath] as? String,
            workingDirectory: notification.userInfo?[CockpitNavigationUserInfoKey.workingDirectory] as? String
        )
        _ = handleCockpitNavigation(target, emitBeepOnFailure: false)
    }

    @discardableResult
    private func handleCockpitNavigation(_ target: CockpitNavigationTarget, emitBeepOnFailure: Bool) -> Bool {
        guard let session = resolveCockpitNavigationTarget(target) else {
            if emitBeepOnFailure {
                NSSound.beep()
            }
            return false
        }

        let wasVisible = cachedRows.contains(where: { $0.id == session.id })
        if !wasVisible {
            applyAutoRevealFiltersForCockpitNavigation(session)
            _ = updateCachedRows()
        }

        guard cachedRows.contains(where: { $0.id == session.id }) else {
            if emitBeepOnFailure {
                NSSound.beep()
            }
            return false
        }

        let selectedSource = cachedRows.first(where: { $0.id == session.id })?.source ?? session.source
        setActiveSelection(session.id, source: selectedSource, userInitiated: true)
        focusCoordinator.perform(.selectSession(id: session.id))
        NotificationCenter.default.post(name: .collapseInlineSearchIfEmpty, object: nil)
        updateFocusedSessionIfNeeded(session)
        CockpitNavigationBridge.clearIfMatching(unifiedSessionID: target.unifiedSessionID)

        NSApp.activate(ignoringOtherApps: true)
		if let main = NSApp.windows.first(where: { $0.isVisible && AppWindowRouter.isAgentSessionsWindow($0) }) ?? NSApp.mainWindow {
            main.makeKeyAndOrderFront(nil)
        }
        return true
    }

    private func tryHandlePendingCockpitNavigationIfNeeded() {
        guard let pending = CockpitNavigationBridge.load() else { return }
        if Date().timeIntervalSince(pending.createdAt) > 45 {
            CockpitNavigationBridge.clear()
            return
        }

        let source = pending.sourceRawValue.flatMap(SessionSource.init(rawValue:))
        let target = CockpitNavigationTarget(
            unifiedSessionID: pending.unifiedSessionID,
            source: source,
            runtimeSessionID: pending.runtimeSessionID,
            logPath: pending.logPath,
            workingDirectory: pending.workingDirectory
        )
        _ = handleCockpitNavigation(target, emitBeepOnFailure: false)
    }

    private func resolveCockpitNavigationTarget(_ target: CockpitNavigationTarget) -> Session? {
        let scoped = unified.allSessions.filter { session in
            guard let source = target.source else { return true }
            return session.source == source
        }

        if let direct = scoped.first(where: { $0.id == target.unifiedSessionID }) {
            return direct
        }

        if let logPath = target.logPath?.trimmingCharacters(in: .whitespacesAndNewlines),
           !logPath.isEmpty {
            let normalized = CodexActiveSessionsModel.normalizePath(logPath)
            if let match = scoped.first(where: {
                CodexActiveSessionsModel.normalizePath($0.filePath) == normalized
            }) {
                return match
            }
        }

        if let runtimeSessionID = target.runtimeSessionID?.trimmingCharacters(in: .whitespacesAndNewlines),
           !runtimeSessionID.isEmpty {
            if let match = scoped.first(where: {
                CodexActiveSessionsModel.liveSessionIDCandidates(for: $0).contains(runtimeSessionID)
            }) {
                return match
            }
        }

        // cwd-only fallback intentionally omitted — prefer "no navigation"
        // over navigating to a potentially wrong session from the same directory.
        return nil
    }

    private func applyAutoRevealFiltersForCockpitNavigation(_ session: Session) {
        ensureSourceIncludedForCockpitNavigation(session.source)

        if showActiveSessionsOnly, !isSessionLive(session) {
            showActiveSessionsOnly = false
        }
        if unified.showFavoritesOnly {
            unified.showFavoritesOnly = false
        }
        if unified.showArchivedCodexDesktopOnly, session.source == .codex, !session.isArchivedCodexDesktopSession {
            unified.showArchivedCodexDesktopOnly = false
        }

        if !unified.queryDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !unified.query.isEmpty {
            unified.queryDraft = ""
            unified.query = ""
            searchCoordinator.clear()
        }

        if unified.projectSelection != nil { unified.projectSelection = nil }
        if unified.dateFrom != nil { unified.dateFrom = nil }
        if unified.dateTo != nil { unified.dateTo = nil }
        if unified.selectedModel != nil { unified.selectedModel = nil }
        let allKinds = Set(SessionEventKind.allCases)
        if unified.selectedKinds != allKinds {
            unified.selectedKinds = allKinds
        }
        unified.recomputeNow()
    }

    private func ensureSourceIncludedForCockpitNavigation(_ source: SessionSource) {
        switch source {
        case .codex:
            if !unified.includeCodex { unified.includeCodex = true }
        case .claude:
            if !unified.includeClaude { unified.includeClaude = true }
        case .antigravity:
            if !unified.includeAntigravity { unified.includeAntigravity = true }
        case .opencode:
            if !unified.includeOpenCode { unified.includeOpenCode = true }
        case .hermes:
            if !unified.includeHermes { unified.includeHermes = true }
        case .copilot:
            if !unified.includeCopilot { unified.includeCopilot = true }
        case .droid:
            if !unified.includeDroid { unified.includeDroid = true }
        case .openclaw:
            if !unified.includeOpenClaw { unified.includeOpenClaw = true }
        case .cursor:
            if !unified.includeCursor { unified.includeCursor = true }
        case .pi:
            if !unified.includePi { unified.includePi = true }
        case .kimi:
            if !unified.includeKimi { unified.includeKimi = true }
        case .grok:
            if !unified.includeGrok { unified.includeGrok = true }
        case .qwen:
            if !unified.includeQwen { unified.includeQwen = true }
        case .devin:
            if !unified.includeDevin { unified.includeDevin = true }
        case .fx:
            if !unified.includeFx { unified.includeFx = true }
        case .cline:
            if !unified.includeCline { unified.includeCline = true }
        case .deepseekHarness:
            if !unified.includeDeepSeekHarness { unified.includeDeepSeekHarness = true }
        }
    }

    private func handleWindowDidBecomeKey() {
        isWindowKey = true
        updateFocusedSessionIfNeeded(selectedSession)
    }

    private func handleWindowDidResignKey() {
        isWindowKey = false
    }

    private func handleWindowWillClose() {
        isWindowKey = false
        unified.setFocusedSession(nil)
    }

    private func updateFocusedSessionIfNeeded(_ session: Session?) {
        guard isWindowKey else { return }
        unified.setFocusedSession(session)
    }

    /// Per-source lazy reload of a session's full content. Returns true if a reload was started.
    @discardableResult
    private func reloadSessionForSource(_ s: Session) -> Bool {
        let id = s.id
        // Mirror the agent-enabled guards on the canonical focused-reload dispatch
        // (UnifiedSessionIndexer.focusedMonitorCapabilityBySource): don't reload a
        // source the user has disabled.
        switch s.source {
        case .codex:
            // isPartiallyHydrated (Task 9e stage 0 tail-first paint) must not look
            // "already loaded" here — otherwise a second selection-change on the
            // same still-hydrating session (re-fired list selection, etc.) would
            // skip re-dispatching reloadSession. reloadSession's own
            // reloadingSessionIDs guard already de-dupes a genuinely in-flight
            // parse, so this is a safety net, not the primary de-dupe.
            if unified.codexAgentEnabled, let e = codexIndexer.allSessions.first(where: { $0.id == id }), e.events.isEmpty || e.isPartiallyHydrated { codexIndexer.reloadSession(id: id); return true }
        case .claude:
            if unified.claudeAgentEnabled, let e = claudeIndexer.allSessions.first(where: { $0.id == id }), e.events.isEmpty { claudeIndexer.reloadSession(id: id); return true }
        case .antigravity:
            if unified.antigravityAgentEnabled, let e = antigravityIndexer.allSessions.first(where: { $0.id == id }), e.events.isEmpty { antigravityIndexer.reloadSession(id: id); return true }
        case .opencode:
            if unified.openCodeAgentEnabled, let e = opencodeIndexer.allSessions.first(where: { $0.id == id }), e.events.isEmpty { opencodeIndexer.reloadSession(id: id); return true }
        case .hermes:
            if unified.hermesAgentEnabled, let e = hermesIndexer.allSessions.first(where: { $0.id == id }), e.events.isEmpty { hermesIndexer.reloadSession(id: id); return true }
        case .copilot:
            if unified.copilotAgentEnabled, let e = copilotIndexer.allSessions.first(where: { $0.id == id }), e.events.isEmpty { copilotIndexer.reloadSession(id: id); return true }
        case .droid:
            if unified.droidAgentEnabled, let e = droidIndexer.allSessions.first(where: { $0.id == id }), e.events.isEmpty { droidIndexer.reloadSession(id: id); return true }
        case .openclaw:
            if unified.openClawAgentEnabled, let e = openclawIndexer.allSessions.first(where: { $0.id == id }), e.events.isEmpty { openclawIndexer.reloadSession(id: id); return true }
        case .cursor:
            if unified.cursorAgentEnabled, let e = cursorIndexer.allSessions.first(where: { $0.id == id }), e.events.isEmpty, !CursorSessionIndexer.isDBOnlySession(e) { cursorIndexer.reloadSession(id: id); return true }
        case .pi:
            if unified.piAgentEnabled, let e = piIndexer.allSessions.first(where: { $0.id == id }), e.events.isEmpty { piIndexer.reloadSession(id: id); return true }
        case .kimi:
            if unified.kimiAgentEnabled, let e = kimiIndexer.allSessions.first(where: { $0.id == id }), e.events.isEmpty { kimiIndexer.reloadSession(id: id); return true }
        case .grok:
            if unified.grokAgentEnabled, let e = grokIndexer.allSessions.first(where: { $0.id == id }), e.events.isEmpty { grokIndexer.reloadSession(id: id); return true }
        case .qwen:
            if unified.qwenAgentEnabled, let e = qwenIndexer.allSessions.first(where: { $0.id == id }), e.events.isEmpty { qwenIndexer.reloadSession(id: id); return true }
        case .devin:
            if unified.devinAgentEnabled, let e = devinIndexer.allSessions.first(where: { $0.id == id }), e.events.isEmpty { devinIndexer.reloadSession(id: id); return true }
        case .fx:
            if unified.fxAgentEnabled, let e = fxIndexer.allSessions.first(where: { $0.id == id }), e.events.isEmpty { fxIndexer.reloadSession(id: id); return true }
        case .cline:
            if unified.clineAgentEnabled, let e = clineIndexer.allSessions.first(where: { $0.id == id }), e.events.isEmpty { clineIndexer.reloadSession(id: id); return true }
        case .deepseekHarness:
            if unified.deepSeekHarnessAgentEnabled,
               let e = deepSeekHarnessIndexer.allSessions.first(where: { $0.id == id }),
               e.events.isEmpty {
                deepSeekHarnessIndexer.reloadSession(id: id)
                return true
            }
        }
        return false
    }

        /// Phases 0-3 of a rows rebuild: cheap main-actor bookkeeping (fallback
        /// presences, `nextRows` filter/sort, hold-rows-during-churn checks). Shared
        /// by both the synchronous path (`updateCachedRows()`) and the off-main
        /// path (`updateCachedRowsAsync()`) so the two never diverge on what
        /// counts as "hold" vs "rebuild".
        ///
        /// Returns nil when the rebuild should be held (rows left exactly as-is);
        /// otherwise the `SessionRowsBuilder.RowsInput` snapshot for the heavy
        /// phase, ready to run sync or via `Task.detached`.
        private func prepareRowsRebuild() -> SessionRowsBuilder.RowsInput? {
            selectionReplacementDeferredDuringChurn = false
            // Cheap main-actor step only: the direct-join lookup itself must run
            // here (CodexActiveSessionsModel.presence(for:) reads main-actor-only
            // lookup caches), but the heavy fallback-presence grouping/sorting
            // moves into SessionRowsBuilder.build, off-main (W7 Task 1 Step 6c;
            // was `rebuildCachedFallbackPresences()`, computed unconditionally on
            // main under the "fallbackPresences" span every rebuild).
            let allSessionsForFallback = unified.allSessions
            let presencesForFallback = activeCodexSessions.presences
            let directJoinFallbackKeys = directJoinFallbackKeys(for: allSessionsForFallback)
            let nextRows: [Session]
            if FeatureFlags.coalesceListResort {
                // unified.sessions is already sorted by the view model's descriptor
                nextRows = rows
            } else {
                nextRows = rows.sorted(using: sortOrder)
            }
            cachedTotalSessionCount = unified.sessions.count

            let query = unified.queryDraft.trimmingCharacters(in: .whitespacesAndNewlines)
            let shouldHoldRowsDuringRunningSearch = UnifiedRowsStabilityPolicy.shouldHoldRowsDuringRunningSearch(
                isSearchRunning: searchCoordinator.isRunning,
                nextRowsEmpty: nextRows.isEmpty,
                showActiveSessionsOnly: showActiveSessionsOnly,
                cachedRowsEmpty: cachedRows.isEmpty
            )
            let shouldHoldRowsDuringTransientEmptyRefresh = UnifiedRowsStabilityPolicy.shouldHoldRowsDuringTransientEmptyRefresh(
                query: query,
                isSearchRunning: searchCoordinator.isRunning,
                isDatasetChurning: isDatasetChurning,
                isIndexing: unified.isIndexing,
                nextRowsEmpty: nextRows.isEmpty,
                showActiveSessionsOnly: showActiveSessionsOnly,
                cachedRowsEmpty: cachedRows.isEmpty,
                hasSelection: selection != nil
            )
            guard !(shouldHoldRowsDuringRunningSearch || shouldHoldRowsDuringTransientEmptyRefresh) else {
                return nil
            }

            return SessionRowsBuilder.RowsInput(
                nextRows: nextRows,
                allSessions: allSessionsForFallback,
                previousCachedRows: cachedRows,
                collapsedParents: collapsedParents,
                folding: groupFolding,
                showSubagentHierarchy: showSubagentHierarchy,
                searchActive: !query.isEmpty,
                isHierarchyBrowsing: isHierarchyBrowsing,
                presences: presencesForFallback,
                directJoinFallbackKeys: directJoinFallbackKeys
            )
        }

        /// Apply a `SessionRowsBuilder` result on the main actor: assign
        /// cachedRows/hierarchy/derived state, bump `tableReorderGeneration` for a
        /// large reorder, then run the UNCHANGED selection-reconciliation block.
        /// `heldRows` reflects whether `prepareRowsRebuild()` held rows for this
        /// trigger (output is nil in that case — nothing to assign).
        @MainActor
        private func applyRowsOutput(_ output: SessionRowsBuilder.RowsOutput?) {
            if let output {
                if output.isLargeReorder {
                    tableReorderGeneration &+= 1
#if DEBUG
	                    Perf.event("reorderRebuild", "rows=\(output.cachedRows.count) gen=\(tableReorderGeneration)")
#endif
	                }
	                cachedRows = output.cachedRows
                hierarchyRowMeta = output.hierarchyRowMeta
                sideChatParentContextByID = output.sideChatParentContextByID
                cachedRowIDs = output.cachedRowIDs
                cachedVisibleRowIDs = output.cachedVisibleRowIDs
                cachedExpandableParentIDs = output.cachedExpandableParentIDs
                cachedRowByID = output.cachedRowByID
                cachedSurfacePillsBySessionID = output.surfacePillsBySessionID
                cachedFallbackPresenceBySessionKey = output.fallbackPresenceBySessionKey
            }

            if let selectedID = selection,
               !cachedRows.contains(where: { $0.id == selectedID }) {
                if UnifiedTableSelectionPolicy.shouldReplaceMissingSelection(
                    hierarchyBrowsing: isHierarchyBrowsing,
                    refreshBusy: isRefreshBusyForSelection,
                    hasUserManuallySelected: hasUserManuallySelected,
                    datasetChurning: isDatasetChurning
                ) {
                    if let first = cachedRows.first {
                        setActiveSelection(first.id, source: first.source, userInitiated: false)
                    } else {
                        setActiveSelection(nil, userInitiated: false)
                    }
                } else if isDatasetChurning {
                    // Replacement would have happened but was suppressed solely by the
                    // churn gate — flag it so the post-churn pass knows to retry.
                    selectionReplacementDeferredDuringChurn = true
                }
            }

            ensureDefaultSelectionIfNeeded()
            if output != nil {
                settleInitialLaunchSelectionIfReady()
            }
            refreshSelectionSourceFromCachedRows()
        }

        /// Synchronous rows rebuild — used by every call site except the heavy
        /// `unified.sessions` republish path (see `updateCachedRowsAsync()`).
        /// Returns `heldRows` (rows were intentionally left stale this call).
	    @discardableResult
	    private func updateCachedRows() -> Bool {
        rowsRebuildGeneration &+= 1
        let generation = rowsRebuildGeneration
#if DEBUG
        // Snapshot the row count NOW: Perf detail closures are evaluated lazily in end()
        // (after cachedRows is reassigned below), so capture the pre-update value in a let.
        let _rowsBefore = cachedRows.count
        let _perfSpan = Perf.begin("updateCachedRows", thresholdMs: 8, "n=\(_rowsBefore) activeOnly=\(showActiveSessionsOnly)")
        defer { Perf.end(_perfSpan) }
        let startedAt = Date()
        defer {
            if showActiveSessionsOnly {
                let elapsedMs = Date().timeIntervalSince(startedAt) * 1000.0
                debugActiveOnlyUpdateRowsCount &+= 1
                debugActiveOnlyUpdateRowsTotalMs += elapsedMs
                debugActiveOnlyUpdateRowsMaxMs = max(debugActiveOnlyUpdateRowsMaxMs, elapsedMs)

                if elapsedMs > 25 {
                    print("[UnifiedSessionsView][perf] updateCachedRows active-only took \(String(format: "%.1f", elapsedMs))ms rows=\(cachedRows.count)")
                }

                let now = Date()
                if now.timeIntervalSince(debugActiveOnlyLastReportAt) >= 10, debugActiveOnlyUpdateRowsCount > 0 {
                    let avgMs = debugActiveOnlyUpdateRowsTotalMs / Double(debugActiveOnlyUpdateRowsCount)
                    print(
                        "[UnifiedSessionsView][perf] active-only updateCachedRows " +
                        "count=\(debugActiveOnlyUpdateRowsCount) avgMs=\(String(format: "%.1f", avgMs)) maxMs=\(String(format: "%.1f", debugActiveOnlyUpdateRowsMaxMs))"
                    )
                    debugActiveOnlyUpdateRowsCount = 0
                    debugActiveOnlyUpdateRowsTotalMs = 0
                    debugActiveOnlyUpdateRowsMaxMs = 0
                    debugActiveOnlyLastReportAt = now
                }
            }
        }
#endif
        guard let input = prepareRowsRebuild() else {
            appliedRowsRebuildGeneration = generation
            applyRowsOutput(nil)
            return true
        }
#if DEBUG
        let _hbSpan = Perf.begin("hierarchyBuild", thresholdMs: 4, "rows=\(input.nextRows.count)")
#endif
        let output = SessionRowsBuilder.build(input: input)
#if DEBUG
        Perf.end(_hbSpan)
#endif
        appliedRowsRebuildGeneration = generation
        applyRowsOutput(output)
        return false
	    }

        /// Off-main rows rebuild for the heavy `unified.sessions` republish path
        /// (Task 2): computes `SessionRowsBuilder.build` on a detached task, then
        /// applies the result on main IF this trigger's generation is still
        /// current — a newer trigger (another republish, or a synchronous
        /// `updateCachedRows()` call from a different onChange firing in between)
        /// supersedes it and this result is dropped, never interleaved.
        ///
        /// The hold/no-hold decision itself is cheap and made on main before the
        /// async hop, so callers needing `heldRows` get it via `completion`
        /// rather than a return value — only the heavy hierarchy/derived-state
        /// computation moves off-main.
        /// - Parameter completion: invoked on the main actor exactly once, either
        ///   synchronously before returning (rows held, nothing to compute) or
        ///   after the off-main compute applies. `heldRows` matches the
        ///   synchronous `updateCachedRows()` return value; `applied` is false
        ///   when a newer trigger superseded this one (the completion still
        ///   fires so callers can run their "did this pass finish" bookkeeping,
        ///   but must not treat a superseded pass as having produced fresh rows).
        private func updateCachedRowsAsync(completion: @escaping (_ heldRows: Bool, _ applied: Bool) -> Void) {
            rowsRebuildGeneration &+= 1
            let generation = rowsRebuildGeneration
#if DEBUG
            let _rowsBefore = cachedRows.count
            let _perfSpan = Perf.begin("updateCachedRows", thresholdMs: 8, "n=\(_rowsBefore) activeOnly=\(showActiveSessionsOnly) async=1")
            defer { Perf.end(_perfSpan) }
#endif
            guard let input = prepareRowsRebuild() else {
                appliedRowsRebuildGeneration = generation
                applyRowsOutput(nil)
                completion(true, true)
                return
            }
            Task.detached(priority: .userInitiated) {
#if DEBUG
                let _hbSpan = Perf.begin("hierarchyBuild", thresholdMs: 4, "rows=\(input.nextRows.count) offMain=1")
#endif
                let output = SessionRowsBuilder.build(input: input)
#if DEBUG
                Perf.end(_hbSpan)
#endif
                await MainActor.run { [self] in
                    // Staleness discipline: only apply if no newer trigger has
                    // started since this one (a newer updateCachedRows()/
                    // updateCachedRowsAsync() call bumps rowsRebuildGeneration
                    // before this closure can run). A stale result is dropped
                    // silently — the newer trigger's own apply (sync or async)
                    // is authoritative and already reflects the latest input.
                    guard self.rowsRebuildGeneration == generation else {
#if DEBUG
                        Perf.event("rowsRebuildSuperseded", "gen=\(generation) current=\(self.rowsRebuildGeneration)")
#endif
                        completion(false, false)
                        return
                    }
                    self.appliedRowsRebuildGeneration = generation
                    self.applyRowsOutput(output)
                    completion(false, true)
                }
            }
        }

    private var isHierarchyBrowsing: Bool {
        showSubagentHierarchy && searchState.query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var isRefreshBusyForSelection: Bool {
        isDatasetChurning || unified.isIndexing || searchCoordinator.isRunning
    }

    // Called only from within the 150ms-settled selection-propagation task, i.e. once
    // `settledSelection` (and therefore the transcript pane's resolved session.id) is about
    // to match `sessionID`. Firing here — rather than eagerly off the raw selection stream —
    // is what keeps this request in lockstep with TranscriptPlainView's
    // `searchState.autoJumpSessionID == session.id` gate; see the call site for the full
    // rationale.
    private func scheduleAutoJump(for sessionID: String, anchor: String?) {
        cancelAutoJump()
        let q = searchState.query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return }
        searchState.requestAutoJump(sessionID: sessionID, anchor: anchor)
    }

    private func cancelAutoJump() {
        // Clear any outstanding request so a transcript pane that hasn't caught up yet
        // (e.g. selection was cleared, or search was cleared mid-settle) doesn't apply a
        // stale jump once it does.
        searchState.autoJumpSessionID = nil
    }

	    private func refreshColumnLayout() {
	        updateCachedRows()
	        ensureDefaultSelectionIfNeeded()
	        refreshSelectionSourceFromCachedRows()
	    }


    @ViewBuilder
    private func launchBlockingTranscriptOverlay() -> some View {
        launchAnimationView
            .allowsHitTesting(false)
    }

    private var shouldShowLaunchOverlay: Bool {
        false
    }

    private var launchAnimationView: some View {
        LoadingAnimationView(
            codexColor: Color.agentColor(for: .codex, monochrome: stripMonochrome),
            claudeColor: Color.agentColor(for: .claude, monochrome: stripMonochrome)
        )
    }

    @ViewBuilder
    private func cellFavorite(for session: Session) -> some View {
        if columnVisibility.showStarColumn {
            Button(action: { unified.toggleFavorite(session) }) {
                Image(systemName: session.isFavorite ? "star.fill" : "star")
                    .imageScale(.medium)
                    .foregroundStyle(.primary)
            }
            .buttonStyle(.plain)
            .help(starHelpText(isStarred: session.isFavorite))
            .accessibilityLabel(session.isFavorite ? "Remove from Saved" : "Save")
        } else {
            EmptyView()
        }
    }

    private func cellSource(for session: Session) -> some View {
        let label: String
        let isSelected = selection == session.id
        let presence: CodexActivePresence? = {
            guard activeCodexSessions.supportsLiveSessions(for: session.source) else { return nil }
            return livePresence(for: session)
        }()
        let liveState: CodexLiveState? = {
            guard let presence else { return nil }
            return activeCodexSessions.liveState(for: presence)
        }()
        let rowTextColor: Color = {
            if isSelected { return .white }
            return !stripMonochrome ? sourceAccent(session) : .secondary
        }()
        let rowDotColor: Color = {
            if let liveState {
                switch liveState {
                case .activeWorking:
                    return Color(hex: "30d158")
                case .openIdle:
                    return effectiveColorScheme == .dark ? Color(hex: "ffb340") : Color(hex: "e08600")
                }
            }
            if isSelected { return .white.opacity(0.95) }
            return !stripMonochrome ? sourceAccent(session) : .primary
        }()
        let liveOpacity: Double = liveState == .openIdle ? 0.60 : 1.0
        // Static part precomputed once per rows rebuild (SessionRowsBuilder.build);
        // only the live Claude Desktop archived bit is patched in here. Falls back
        // to the full per-call computation if the row hasn't been through a rebuild
        // yet (cache miss should not happen in steady state, but must never crash).
        let staticPills = cachedSurfacePillsBySessionID[session.id] ?? Self.staticSurfacePills(for: session)
        let surfacePills = Self.applyingLiveClaudeArchiveState(
            to: staticPills,
            session: session,
            isClaudeArchived: unified.isArchivedClaudeDesktop(session)
        )
        label = session.source.descriptor.shortLabel
        let isSubagentRow = (hierarchyRowMeta[session.id]?.depth ?? 0) > 0
        return HStack(spacing: 6) {
            if isSubagentRow {
                Spacer().frame(width: 12)
            }
            if let liveState {
                CodexLiveStatusDot(
                    state: liveState,
                    color: rowDotColor,
                    size: 7,
                    lastSeenAt: presence?.lastSeenAt
                )
                    .accessibilityLabel(Text("\(label) \(liveState == .activeWorking ? "active" : "open") session"))
            }
            Text(label)
                .font(SessionListTypography.agentFont(isSubagentRow: isSubagentRow))
                .foregroundStyle(isSubagentRow ? rowTextColor.opacity(0.7) : rowTextColor)
                .lineLimit(1)
                .truncationMode(.tail)
            ForEach(surfacePills, id: \.identity) { surfacePill in
                Text(surfacePill.label)
                    .font(surfacePill.font)
                    // Never truncate the pill itself: it is a 3-6 character token
                    // whose whole value is being readable at a glance. Subagent
                    // rows spend 12pt on their indent, which is enough to clip a
                    // 6-character label like "cowork" into "cowo…".
                    .fixedSize()
                    .padding(.horizontal, 4)
                    .padding(.vertical, 1)
                    .background(surfacePill.fill)
                    .foregroundStyle(surfacePill.foreground(isSelected: isSelected))
                    .overlay(
                        RoundedRectangle(cornerRadius: 3)
                            .stroke(surfacePill.stroke(isSelected: isSelected), lineWidth: surfacePill.strokeWidth)
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 3))
                    .accessibilityLabel(surfacePill.accessibilityLabel(agentLabel: label))
            }
            Spacer(minLength: 4)
        }
        .opacity(liveOpacity)
        .id("source-cell-\(session.id)-\(Self.livePresenceSignature(state: liveState, lastSeenAt: presence?.lastSeenAt))")
    }

    /// Compact signature of the row's own visible live-state, used to key the
    /// Agent cell's `.id(...)`. Deliberately narrower than the global
    /// `activeCodexSessions.activeMembershipVersion` counter: that counter
    /// bumps on every live-presence poll tick regardless of whether *this*
    /// row's dot/label actually changed, which was forcing every Agent cell
    /// (and its gesture recognizers) to be torn down and recreated on every
    /// tick — eating in-flight double-clicks. Keying on the row's own derived
    /// (state, lastSeenAt) pair still forces re-identification exactly when
    /// this row's visible presence changes, and leaves untouched rows alone.
    private static func livePresenceSignature(state: CodexLiveState?, lastSeenAt: Date?) -> String {
        let stateToken = state?.rawValue ?? "none"
        let lastSeenToken = lastSeenAt.map { String($0.timeIntervalSince1970) } ?? "none"
        return "\(stateToken)-\(lastSeenToken)"
    }

    /// Surface-pill classification (`staticSurfacePills`, `surfacePills`,
    /// `applyingLiveClaudeArchiveState`, and their private helpers) lives in
    /// `SessionRowsBuilder` (Services) -- it's pure business logic over
    /// `Session` data with no SwiftUI dependency, whereas `CodexSurfacePill`
    /// itself stays here since it carries presentation (`Color`/`Font`)
    /// methods. These are thin forwarders so call sites in this file can keep
    /// using `Self.<name>(...)` (T2).
    static func staticSurfacePills(for session: Session) -> [CodexSurfacePill] {
        SessionRowsBuilder.staticSurfacePills(for: session)
    }

    static func applyingLiveClaudeArchiveState(
        to staticPills: [CodexSurfacePill],
        session: Session,
        isClaudeArchived: Bool
    ) -> [CodexSurfacePill] {
        SessionRowsBuilder.applyingLiveClaudeArchiveState(to: staticPills, session: session, isClaudeArchived: isClaudeArchived)
    }

    static func surfacePills(for session: Session, isClaudeArchived: Bool = false) -> [CodexSurfacePill] {
        SessionRowsBuilder.surfacePills(for: session, isClaudeArchived: isClaudeArchived)
    }

    struct CodexSurfacePill {
        let label: String
        let accessibilityLabel: String
        let usesFullAccessibilityLabel: Bool
        let isArchived: Bool

        var identity: String { "\(label)-\(isArchived ? "archived" : "standard")" }

        static func desktop(isArchived: Bool = false) -> CodexSurfacePill {
            CodexSurfacePill(
                label: "desk",
                accessibilityLabel: isArchived ? "Codex Desktop archived session" : "Desktop app",
                usesFullAccessibilityLabel: isArchived,
                isArchived: isArchived
            )
        }

        /// Codex Desktop's sandboxed per-task workspaces. Labelled "work" after
        /// Codex's own `codex_work_desktop` originator rather than reusing
        /// Claude's "cowork": Cowork is Anthropic branding, and applying it to an
        /// OpenAI surface would invent a product name OpenAI does not use.
        static func work(isArchived: Bool = false) -> CodexSurfacePill {
            CodexSurfacePill(
                label: "work",
                accessibilityLabel: isArchived ? "Codex work archived session" : "Codex work session",
                usesFullAccessibilityLabel: isArchived,
                isArchived: isArchived
            )
        }

        static func cowork(isArchived: Bool = false) -> CodexSurfacePill {
            CodexSurfacePill(
                label: "cowork",
                accessibilityLabel: isArchived ? "Claude Cowork archived session" : "Cowork session",
                usesFullAccessibilityLabel: isArchived,
                isArchived: isArchived
            )
        }

        static func standard(label: String, accessibilityLabel: String) -> CodexSurfacePill {
            CodexSurfacePill(label: label, accessibilityLabel: accessibilityLabel)
        }

        init(label: String, accessibilityLabel: String, usesFullAccessibilityLabel: Bool = false, isArchived: Bool = false) {
            self.label = label
            self.accessibilityLabel = accessibilityLabel
            self.usesFullAccessibilityLabel = usesFullAccessibilityLabel
            self.isArchived = isArchived
        }

        func accessibilityLabel(agentLabel: String) -> String {
            usesFullAccessibilityLabel ? accessibilityLabel : "\(agentLabel) \(accessibilityLabel)"
        }

        func foreground(isSelected: Bool) -> Color {
            if isArchived {
                return isSelected ? Color.white.opacity(0.95) : UnifiedSessionsStyle.selectionAccent
            }
            return isSelected ? Color.white.opacity(0.85) : Color.secondary
        }

        var fill: Color {
            isArchived ? UnifiedSessionsStyle.selectionAccent.opacity(0.14) : Color.secondary.opacity(0.12)
        }

        func stroke(isSelected: Bool) -> Color {
            guard isArchived else { return .clear }
            return isSelected ? Color.white.opacity(0.50) : UnifiedSessionsStyle.selectionAccent.opacity(0.55)
        }

        var strokeWidth: CGFloat {
            isArchived ? 1 : 0
        }

        var font: Font {
            let base = SessionListTypography.badgeEmphasizedFont
            return isArchived ? base.italic() : base
        }
    }

    private struct TerminalFocusAvailability {
        let canFocus: Bool
        let helpText: String
    }

    private func terminalFocusAvailability(for session: Session) -> TerminalFocusAvailability {
        guard activeCodexSessions.supportsLiveSessions(for: session.source) else {
            return TerminalFocusAvailability(
                canFocus: false,
                helpText: "This agent does not support live terminal focus."
            )
        }

        let presence = livePresence(for: session)
        let canFocus = CodexActiveSessionsModel.canAttemptITerm2Focus(
            itermSessionId: presence?.terminal?.itermSessionId,
            tty: presence?.tty,
            termProgram: presence?.terminal?.termProgram
        ) || presence?.revealURL != nil
        let helpText: String = {
            if canFocus { return "Focus the existing iTerm2 tab/window for this session." }
            if isSessionLive(session) { return "Focus is unavailable for this terminal session." }
            return "This session is not currently live."
        }()
        return TerminalFocusAvailability(canFocus: canFocus, helpText: helpText)
    }

    private func focusActiveTerminal(for session: Session) {
        let availability = terminalFocusAvailability(for: session)
        guard availability.canFocus else {
            showActionAlert(message: availability.helpText)
            return
        }

        let presence = livePresence(for: session)
        if CodexActiveSessionsModel.tryFocusITerm2(
            itermSessionId: presence?.terminal?.itermSessionId,
            tty: presence?.tty
        ) {
            return
        }
        if let focusURL = presence?.revealURL, NSWorkspace.shared.open(focusURL) {
            return
        }

        showActionAlert(message: "Unable to focus the terminal for this session.")
    }

    private var canResumeSelectedSession: Bool {
        guard let selectedSession else { return false }
        let antigravityCLISessionID = selectedSession.source == .antigravity
            ? AntigravitySessionIDHelper.deriveSessionID(from: selectedSession)
            : nil
        return canResumeSession(selectedSession, antigravityCLISessionID: antigravityCLISessionID)
    }

    private func effectiveWorkingDirectoryURL(for session: Session) -> URL? {
        switch session.source {
        case .claude:
            return ClaudeSessionIDHelper.projectRoot(for: session)
        case .codex:
            if let wd = CodexResumeSettings.shared.effectiveWorkingDirectory(for: session), !wd.isEmpty {
                return URL(fileURLWithPath: wd)
            }
            return nil
        case .opencode:
            return OpenCodeSettings.shared.effectiveWorkingDirectory(for: session)
        case .hermes:
            return HermesSettings.shared.effectiveWorkingDirectory(for: session)
        case .copilot:
            return CopilotSettings.shared.effectiveWorkingDirectory(for: session)
        case .cursor:
            return CursorSettings.shared.effectiveWorkingDirectory(for: session)
        case .pi:
            return PiSettings.shared.effectiveWorkingDirectory(for: session)
        case .antigravity:
            return AntigravityCLISettings.shared.effectiveWorkingDirectory(for: session)
        default:
            guard let path = session.cwd, !path.isEmpty else { return nil }
            return URL(fileURLWithPath: path)
        }
    }

    private func openDir(_ s: Session) {
        guard let url = effectiveWorkingDirectoryURL(for: s) else { return }
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue else { return }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    private func revealSessionFile(_ s: Session) {
        // Reveal the file that exists: a compressed Codex rollout is `.jsonl.zst`.
        guard let url = CodexRolloutStorage.storageURL(for: URL(fileURLWithPath: s.filePath)) else { return }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    private func revealParentOfMissing(_ s: Session) {
        let url = URL(fileURLWithPath: s.filePath)
        let dir = url.deletingLastPathComponent()
        NSWorkspace.shared.open(dir)
    }

    /// The agent name shown in Resume affordances. `?? "CLI"` is the old switch's
    /// `default:` and is load-bearing, not cosmetic: droid and openclaw carry no label
    /// (they never resume), and any future label-less source lands here too.
    private func resumeAgentLabel(_ source: SessionSource) -> String {
        source.descriptor.resumeAgentLabel ?? "CLI"
    }

    /// Whether this *session* can be resumed.
    ///
    /// `descriptor.supportsResume` is a source-level PRE-gate and is strictly WEAKER than
    /// the per-session predicates below (Task 2 review I1): codex excludes side chats and
    /// VS Code sessions, claude excludes workflow subagents, antigravity requires a
    /// derivable conversation ID. The descriptor guard is prepended, never substituted —
    /// substituting it would sprout broken Resume affordances on exactly those subtypes.
    private func canResumeSession(_ s: Session, antigravityCLISessionID: String? = nil) -> Bool {
        guard s.source.descriptor.supportsResume else { return false }
        switch s.source {
        case .codex:
            return canResumeCodexInCLI(s)
        case .claude:
            return !s.isClaudeWorkflowSubagent
        case .opencode, .hermes, .copilot, .cursor, .pi, .kimi, .grok, .fx:
            return s.source != .cursor || s.surface != .acp
        case .qwen:
            return QwenResumeEligibility.canResume(s)
        case .devin:
            // session.id is the `sessions.id` slug, which `--resume` accepts directly.
            return true
        case .antigravity:
            return AntigravitySessionIDHelper.isCLI(s)
                && (antigravityCLISessionID ?? AntigravitySessionIDHelper.deriveSessionID(from: s)) != nil
        case .droid, .openclaw, .cline, .deepseekHarness:
            // Old `default: return false`. Unreachable — the descriptor guard above already
            // refused both — but written out so a new source must declare its own
            // per-session rule instead of silently inheriting "never resumable".
            return false
        }
    }

    private func canResumeCodexInCLI(_ session: Session) -> Bool {
        !session.isSideChat && session.codexSurface != .vscode
    }

    private func openAntigravityDesktop() {
        openDesktopApp(bundleIdentifier: AgentDesktopBundleID.antigravity,
                       notInstalled: String(localized: "Antigravity desktop is not installed."),
                       couldNotOpen: String(localized: "Could not open Antigravity desktop."))
    }

    private func openClaudeDesktop() {
        openDesktopApp(bundleIdentifier: AgentDesktopBundleID.claude,
                       notInstalled: String(localized: "Claude Desktop is not installed.",
                                            comment: "Alert when a Claude Desktop chat is opened but the app is missing."),
                       couldNotOpen: String(localized: "Could not open Claude Desktop.",
                                            comment: "Alert when macOS fails to open the Claude Desktop app."))
    }

    private func openCursorDesktop(for session: Session) {
        let presentingWindow = NSApp.keyWindow ?? NSApp.mainWindow
        guard let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: AgentDesktopBundleID.cursor) else {
            showActionAlert(message: String(localized: "Cursor is not installed.",
                                            comment: "Alert when a Cursor session is opened in Cursor app but Cursor is missing."),
                            in: presentingWindow)
            return
        }
        let folder = effectiveWorkingDirectoryURL(for: session)
        Task { @MainActor in
            do {
                if let folder {
                    _ = try await NSWorkspace.shared.open([folder],
                                                          withApplicationAt: appURL,
                                                          configuration: NSWorkspace.OpenConfiguration())
                } else {
                    _ = try await NSWorkspace.shared.openApplication(at: appURL, configuration: NSWorkspace.OpenConfiguration())
                }
            } catch {
                showActionAlert(message: String(localized: "Could not open Cursor.",
                                                comment: "Alert when macOS fails to open the Cursor app."),
                                in: presentingWindow)
            }
        }
    }

    private func openOpenCodeDesktop() {
        openDesktopApp(bundleIdentifier: AgentDesktopBundleID.openCode,
                       notInstalled: String(localized: "OpenCode desktop app is not installed.",
                                            comment: "Alert when an OpenCode session is opened in OpenCode Desktop but the app is missing."),
                       couldNotOpen: String(localized: "Could not open OpenCode desktop app.",
                                            comment: "Alert when macOS fails to open the OpenCode desktop app."))
    }

    private func openT3CodeDesktop() {
        openDesktopApp(bundleIdentifier: AgentDesktopBundleID.t3Code,
                       notInstalled: String(localized: "T3 Code is not installed.",
                                            comment: "Alert when a session is opened in T3 Code but the app is missing."),
                       couldNotOpen: String(localized: "Could not open T3 Code.",
                                            comment: "Alert when macOS fails to open the T3 Code app."))
    }

    private func openDesktopApp(bundleIdentifier: String, notInstalled: String, couldNotOpen: String) {
        let presentingWindow = NSApp.keyWindow ?? NSApp.mainWindow
        guard let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier) else {
            showActionAlert(message: notInstalled, in: presentingWindow)
            return
        }
        Task { @MainActor in
            do {
                _ = try await NSWorkspace.shared.openApplication(at: appURL, configuration: NSWorkspace.OpenConfiguration())
            } catch {
                showActionAlert(message: couldNotOpen, in: presentingWindow)
            }
        }
    }

    private var currentSessionOpenConfig: SessionOpenConfig {
        SessionOpenConfig(
            behavior: SessionOpenBehavior(rawValue: sessionOpenBehaviorRaw) ?? .openOrResume,
            codexTarget: CodexOpenTarget(rawValue: sessionOpenCodexTargetRaw) ?? .automatic,
            claudeTarget: ClaudeOpenTarget(rawValue: sessionOpenClaudeTargetRaw) ?? .automatic,
            cursorTarget: CursorOpenTarget(rawValue: sessionOpenCursorTargetRaw) ?? .automatic,
            openCodeTarget: OpenCodeOpenTarget(rawValue: sessionOpenOpenCodeTargetRaw) ?? .terminal
        )
    }

    /// What double-click, Return and Command-O do: go back to the chat wherever it lives,
    /// respecting the user's Return & Double-Click preferences in Settings → General.
    /// Avoids reading files when called from row actions or menu state updates.
    private func rowOpenAction(for session: Session) -> RowOpenAction? {
        let isAntigravityDesktop = AntigravitySessionIDHelper.isDesktop(session)
        let isAntigravityCLI = AntigravitySessionIDHelper.isCLI(session)
        let resumable: Bool
        switch session.source {
        // Their full checks read files; openChat runs them before resuming.
        case .antigravity: resumable = isAntigravityCLI
        case .qwen: resumable = session.source.descriptor.supportsResume
        default: resumable = canResumeSession(session)
        }
        let copyable: Bool
        switch session.source {
        case .antigravity: copyable = isAntigravityCLI
        case .qwen: copyable = session.source.descriptor.supportsResume
        default: copyable = canCopyResumeCommand(session)
        }
        let live = isSessionLive(session)
        let canFocus = live ? terminalFocusAvailability(for: session).canFocus : false

        return SessionOpenPolicy.resolve(
            input: .init(
                source: session.source,
                isSideChat: session.isSideChat,
                isClaudeDesktop: session.isClaudeDesktopSession,
                isClaudeWorkflowSubagent: session.isClaudeWorkflowSubagent,
                isAntigravityDesktop: isAntigravityDesktop,
                isAntigravityCLI: isAntigravityCLI,
                isCursorACP: session.source == .cursor && session.surface == .acp,
                isT3CodeSession: T3CodeSessionLookup.shared.isT3CodeSession(session),
                canResume: resumable,
                canCopyResumeCommand: copyable,
                isLive: live,
                canFocusTerminal: canFocus
            ),
            config: currentSessionOpenConfig,
            environment: InstalledAgentAppsCache.shared.environment
        )
    }

    private func openChatFromList(_ ids: Set<String>) {
        guard ids.count == 1, let id = ids.first, let session = cachedRowByID[id] else { return }
        openChat(session)
    }

    private func openChat(_ session: Session) {
        guard let action = rowOpenAction(for: session), OpenThrottle.allows(session.id) else { return }
        switch action {
        case .codexDesktop: openInCodexApp(session)
        // Shows why when the terminal cannot be brought forward.
        case .focusTerminal, .runningElsewhere: focusActiveTerminal(for: session)
        case .resume: if canResumeSession(session) { resume(session) }
        case .antigravityApp: openAntigravityDesktop()
        case .claudeApp: openClaudeDesktop()
        case .vsCode: openInVSCode(session)
        case .cursorApp: openCursorDesktop(for: session)
        case .openCodeApp: openOpenCodeDesktop()
        case .t3CodeApp: openT3CodeDesktop()
        case .copyResumeCommand: copyResumeCommand(session)
        }
    }

    private func openInCodexApp(_ session: Session) {
        let presentingWindow = NSApp.keyWindow ?? NSApp.mainWindow
        Task { @MainActor in
            switch await CodexResumeCoordinator.shared.openInApp(session: session) {
            case .launched:
                break
            case .needsConfiguration(let message), .failure(let message):
                showActionAlert(message: message, in: presentingWindow)
            }
        }
    }

    private func openInVSCode(_ session: Session) {
        guard session.source == .claude, !session.isClaudeWorkflowSubagent else { return }
        // Captured at click time for the same reason as in `resume(_:)`: VS Code
        // takes focus, so a late failure must attach to the window it came from.
        let presentingWindow = NSApp.keyWindow ?? NSApp.mainWindow
        let sessionID = ClaudeSessionIDHelper.deriveSessionID(from: session)
        let folder = ClaudeSessionIDHelper.projectRoot(for: session, includeDefaultFallback: false)
        Task { @MainActor in
            if case .failure(let message) = await ClaudeVSCodeLauncher.open(sessionID: sessionID, workingDirectory: folder) {
                showActionAlert(message: message, in: presentingWindow)
            }
        }
    }

    private func resume(_ s: Session) {
        guard !s.isClaudeWorkflowSubagent else { return }
        guard s.source.descriptor.supportsResume else { return }
        guard s.surface != .acp else { return }
        // Captured at click time, not at report time. A Warp cold start
        // activates Warp and deactivates us, so by the time a failure comes back
        // (3s later, more if Gatekeeper is verifying) `NSApp.keyWindow` is nil
        // and the alert would go app-modal on top of Warp — or attach itself to
        // whatever unrelated window of ours happened to become key.
        let presentingWindow = NSApp.keyWindow ?? NSApp.mainWindow
        switch s.source {
        case .codex:
            Task { @MainActor in
                switch await CodexResumeCoordinator.shared.quickLaunchInTerminal(session: s) {
                case .launched:
                    break
                case .needsConfiguration(let message), .failure(let message):
                    reportResumeFailure(launched: false, error: message, source: s.source, in: presentingWindow)
                }
            }
        case .opencode:
            let settings = OpenCodeSettings.shared
            let sid = s.id
            let wd = settings.effectiveWorkingDirectory(for: s)
            let bin = settings.binaryPath.isEmpty ? nil : settings.binaryPath
            let input = OpenCodeResumeInput(sessionID: sid, workingDirectory: wd, binaryOverride: bin)
            Task { @MainActor in
                let launcher: OpenCodeTerminalLaunching = {
                    switch ResumePreferenceHelpers.resolveTerminalKind() {
                    case .iterm2:                  return OpenCodeITermLauncher()
                    case .warp:                    return OpenCodeWarpLauncher()
                    case .warpPreview:             return OpenCodeWarpPreviewLauncher()
                    case .ghostty:                 return OpenCodeGhosttyLauncher()
                    case .macterm:                 return OpenCodeMactermLauncher()
                    case .terminalApp, .unknown:   return OpenCodeTerminalLauncher()
                    }
                }()
                let coord = OpenCodeResumeCoordinator(env: OpenCodeCLIEnvironment(), builder: OpenCodeResumeCommandBuilder(), launcher: launcher)
                let result = await coord.resumeInTerminal(input: input, policy: settings.fallbackPolicy, dryRun: false)
                reportResumeFailure(launched: result.launched, error: result.error, source: s.source, in: presentingWindow)
            }
        case .hermes:
            let settings = HermesSettings.shared
            let sid = s.id
            let wd = effectiveWorkingDirectoryURL(for: s)
            let bin = settings.binaryPath.isEmpty ? nil : settings.binaryPath
            let input = HermesResumeInput(sessionID: sid, workingDirectory: wd, binaryOverride: bin)
            Task { @MainActor in
                let launcher: HermesTerminalLaunching = {
                    switch ResumePreferenceHelpers.resolveTerminalKind() {
                    case .iterm2:                  return HermesITermLauncher()
                    case .warp:                    return HermesWarpLauncher()
                    case .warpPreview:             return HermesWarpPreviewLauncher()
                    case .ghostty:                 return HermesGhosttyLauncher()
                    case .macterm:                 return HermesMactermLauncher()
                    case .terminalApp, .unknown:   return HermesTerminalLauncher()
                    }
                }()
                let coord = HermesResumeCoordinator(env: HermesCLIEnvironment(), builder: HermesResumeCommandBuilder(), launcher: launcher)
                let result = await coord.resumeInTerminal(input: input, policy: settings.fallbackPolicy, dryRun: false)
                reportResumeFailure(launched: result.launched, error: result.error, source: s.source, in: presentingWindow)
            }
        case .copilot:
            let settings = CopilotSettings.shared
            let sid = s.id
            let wd = settings.effectiveWorkingDirectory(for: s)
            let bin = settings.binaryPath.isEmpty ? nil : settings.binaryPath
            let input = CopilotResumeInput(sessionID: sid, workingDirectory: wd, binaryOverride: bin)
            Task { @MainActor in
                let launcher: CopilotTerminalLaunching = {
                    switch ResumePreferenceHelpers.resolveTerminalKind() {
                    case .iterm2:                  return CopilotITermLauncher()
                    case .warp:                    return CopilotWarpLauncher()
                    case .warpPreview:             return CopilotWarpPreviewLauncher()
                    case .ghostty:                 return CopilotGhosttyLauncher()
                    case .macterm:                 return CopilotMactermLauncher()
                    case .terminalApp, .unknown:   return CopilotTerminalLauncher()
                    }
                }()
                let coord = CopilotResumeCoordinator(env: CopilotCLIEnvironment(), builder: CopilotResumeCommandBuilder(), launcher: launcher)
                let result = await coord.resumeInTerminal(input: input, policy: settings.fallbackPolicy, dryRun: false)
                reportResumeFailure(launched: result.launched, error: result.error, source: s.source, in: presentingWindow)
            }
        case .cursor:
            let settings = CursorSettings.shared
            let sid = s.id
            let wd = settings.effectiveWorkingDirectory(for: s)
            let bin = settings.binaryPath.isEmpty ? nil : settings.binaryPath
            let input = CursorResumeInput(sessionID: sid, workingDirectory: wd, binaryOverride: bin)
            Task { @MainActor in
                let launcher: CursorTerminalLaunching = {
                    switch ResumePreferenceHelpers.resolveTerminalKind() {
                    case .iterm2:                  return CursorITermLauncher()
                    case .warp:                    return CursorWarpLauncher()
                    case .warpPreview:             return CursorWarpPreviewLauncher()
                    case .ghostty:                 return CursorGhosttyLauncher()
                    case .macterm:                 return CursorMactermLauncher()
                    case .terminalApp, .unknown:   return CursorTerminalLauncher()
                    }
                }()
                let coord = CursorResumeCoordinator(env: CursorCLIEnvironment(), builder: CursorResumeCommandBuilder(), launcher: launcher)
                let result = await coord.resumeInTerminal(input: input, policy: settings.fallbackPolicy, dryRun: false)
                reportResumeFailure(launched: result.launched, error: result.error, source: s.source, in: presentingWindow)
            }
        case .pi:
            let settings = PiSettings.shared
            let sid = s.id
            let wd = settings.effectiveWorkingDirectory(for: s)
            let bin = settings.binaryPath.isEmpty ? nil : settings.binaryPath
            let sessionDirectory = settings.copyCommandPlan(sessionID: sid)?.sessionDirectory
            let input = PiResumeInput(sessionID: sid, workingDirectory: wd, binaryOverride: bin, sessionDirectory: sessionDirectory)
            Task { @MainActor in
                let launcher: PiTerminalLaunching = {
                    switch ResumePreferenceHelpers.resolveTerminalKind() {
                    case .iterm2:                  return PiITermLauncher()
                    case .warp:                    return PiWarpLauncher()
                    case .warpPreview:             return PiWarpPreviewLauncher()
                    case .ghostty:                 return PiGhosttyLauncher()
                    case .macterm:                 return PiMactermLauncher()
                    case .terminalApp, .unknown:   return PiTerminalLauncher()
                    }
                }()
                let coord = PiResumeCoordinator(env: PiCLIEnvironment(), builder: PiResumeCommandBuilder(), launcher: launcher)
                let result = await coord.resumeInTerminal(input: input, policy: settings.fallbackPolicy, dryRun: false)
                reportResumeFailure(launched: result.launched, error: result.error, source: s.source, in: presentingWindow)
            }
        case .kimi:
            let settings = KimiSettings.shared
            let sid = s.id
            let wd = effectiveWorkingDirectoryURL(for: s)
            let bin = settings.binaryPath.isEmpty ? nil : settings.binaryPath
            let input = KimiResumeInput(sessionID: sid, workingDirectory: wd, binaryOverride: bin)
            Task { @MainActor in
                let launcher: KimiTerminalLaunching = {
                    switch ResumePreferenceHelpers.resolveTerminalKind() {
                    case .iterm2:                  return KimiITermLauncher()
                    case .warp:                    return KimiWarpLauncher()
                    case .warpPreview:             return KimiWarpPreviewLauncher()
                    case .ghostty:                 return KimiGhosttyLauncher()
                    case .macterm:                 return KimiMactermLauncher()
                    case .terminalApp, .unknown:   return KimiTerminalLauncher()
                    }
                }()
                let coord = KimiResumeCoordinator(env: KimiCLIEnvironment(), builder: KimiResumeCommandBuilder(), launcher: launcher)
                let result = await coord.resumeInTerminal(input: input, dryRun: false)
                reportResumeFailure(launched: result.launched, error: result.error, source: s.source, in: presentingWindow)
            }
        case .grok:
            let settings = GrokSettings.shared
            let sid = s.id
            let wd = effectiveWorkingDirectoryURL(for: s)
            let bin = settings.binaryPath.isEmpty ? nil : settings.binaryPath
            let input = GrokResumeInput(sessionID: sid, workingDirectory: wd, binaryOverride: bin)
            Task { @MainActor in
                let launcher: GrokTerminalLaunching = {
                    switch ResumePreferenceHelpers.resolveTerminalKind() {
                    case .iterm2:                  return GrokITermLauncher()
                    case .warp:                    return GrokWarpLauncher()
                    case .warpPreview:             return GrokWarpPreviewLauncher()
                    case .ghostty:                 return GrokGhosttyLauncher()
                    case .macterm:                 return GrokMactermLauncher()
                    case .terminalApp, .unknown:   return GrokTerminalLauncher()
                    }
                }()
                let coord = GrokResumeCoordinator(env: GrokCLIEnvironment(), builder: GrokResumeCommandBuilder(), launcher: launcher)
                let result = await coord.resumeInTerminal(input: input, dryRun: false)
                reportResumeFailure(launched: result.launched, error: result.error, source: s.source, in: presentingWindow)
            }
        case .qwen:
            let storageContext = QwenResumeEligibility.configuredStorageContext()
            guard QwenResumeEligibility.canResume(s, storageContext: storageContext) else { return }
            let settings = QwenSettings.shared
            let input = QwenResumeInput(
                sessionID: s.id,
                workingDirectory: effectiveWorkingDirectoryURL(for: s),
                binaryOverride: settings.binaryPath.isEmpty ? nil : settings.binaryPath,
                storageEnvironmentOverride: storageContext.environmentOverride
            )
            Task { @MainActor in
                let launcher: QwenTerminalLaunching = {
                    switch ResumePreferenceHelpers.resolveTerminalKind() {
                    case .iterm2:                return QwenITermLauncher()
                    case .warp:                  return QwenWarpLauncher()
                    case .warpPreview:           return QwenWarpPreviewLauncher()
                    case .ghostty:               return QwenGhosttyLauncher()
                    case .macterm:               return QwenMactermLauncher()
                    case .terminalApp, .unknown: return QwenTerminalLauncher()
                    }
                }()
                let coordinator = QwenResumeCoordinator(
                    environment: QwenCLIEnvironment(),
                    builder: QwenResumeCommandBuilder(),
                    launcher: launcher
                )
                let result = await coordinator.resumeInTerminal(input: input)
                reportResumeFailure(launched: result.launched, error: result.error,
                                    source: s.source, in: presentingWindow)
            }
        case .devin:
            let settings = DevinSettings.shared
            let sid = s.id
            let wd = effectiveWorkingDirectoryURL(for: s)
            let bin = settings.binaryPath.isEmpty ? nil : settings.binaryPath
            let input = DevinResumeInput(sessionID: sid, workingDirectory: wd, binaryOverride: bin)
            Task { @MainActor in
                let launcher: DevinTerminalLaunching = {
                    switch ResumePreferenceHelpers.resolveTerminalKind() {
                    case .iterm2:                  return DevinITermLauncher()
                    case .warp:                    return DevinWarpLauncher()
                    case .warpPreview:             return DevinWarpPreviewLauncher()
                    case .ghostty:                 return DevinGhosttyLauncher()
                    case .macterm:                 return DevinMactermLauncher()
                    case .terminalApp, .unknown:   return DevinTerminalLauncher()
                    }
                }()
                let coord = DevinResumeCoordinator(env: DevinCLIEnvironment(), builder: DevinResumeCommandBuilder(), launcher: launcher)
                let result = await coord.resumeInTerminal(input: input, dryRun: false)
                reportResumeFailure(launched: result.launched, error: result.error, source: s.source, in: presentingWindow)
            }
        case .fx:
            let settings = FxSettings.shared
            let input = FxResumeInput(
                sessionID: s.id,
                workingDirectory: effectiveWorkingDirectoryURL(for: s),
                binaryOverride: settings.binaryPath.isEmpty ? nil : settings.binaryPath
            )
            Task { @MainActor in
                let launcher: FxTerminalLaunching = {
                    switch ResumePreferenceHelpers.resolveTerminalKind() {
                    case .iterm2:                return FxITermLauncher()
                    case .warp:                  return FxWarpLauncher()
                    case .warpPreview:           return FxWarpPreviewLauncher()
                    case .ghostty:               return FxGhosttyLauncher()
                    case .macterm:               return FxMactermLauncher()
                    case .terminalApp, .unknown: return FxTerminalLauncher()
                    }
                }()
                let coord = FxResumeCoordinator(env: FxCLIEnvironment(), builder: FxResumeCommandBuilder(), launcher: launcher)
                let result = await coord.resumeInTerminal(input: input, dryRun: false)
                reportResumeFailure(launched: result.launched, error: result.error, source: s.source, in: presentingWindow)
            }
        case .antigravity:
            guard AntigravitySessionIDHelper.isCLI(s),
                  let sid = AntigravitySessionIDHelper.deriveSessionID(from: s) else { return }
            let settings = AntigravityCLISettings.shared
            let wd = settings.effectiveWorkingDirectory(for: s)
            let bin = settings.binaryOverride.isEmpty ? nil : settings.binaryOverride
            let input = AntigravityResumeInput(sessionID: sid, workingDirectory: wd, binaryOverride: bin)
            Task { @MainActor in
                let launcher: AntigravityTerminalLaunching = {
                    switch ResumePreferenceHelpers.resolveTerminalKind() {
                    case .iterm2:                  return AntigravityITermLauncher()
                    case .warp:                    return AntigravityWarpLauncher()
                    case .warpPreview:             return AntigravityWarpPreviewLauncher()
                    case .ghostty:                 return AntigravityGhosttyLauncher()
                    case .macterm:                 return AntigravityMactermLauncher()
                    case .terminalApp, .unknown:   return AntigravityTerminalLauncher()
                    }
                }()
                let coord = AntigravityResumeCoordinator(env: AntigravityCLIEnvironment(), builder: AntigravityResumeCommandBuilder(), launcher: launcher)
                let result = await coord.resumeInTerminal(input: input, dryRun: false)
                reportResumeFailure(launched: result.launched, error: result.error, source: s.source, in: presentingWindow)
            }
        case .claude:
            let settings = ClaudeResumeSettings.shared
            let sid = ClaudeSessionIDHelper.deriveSessionID(from: s)
            let wd = ClaudeSessionIDHelper.projectRoot(for: s)
            let bin = settings.binaryPath.isEmpty ? nil : settings.binaryPath
            let input = ClaudeResumeInput(sessionID: sid, workingDirectory: wd, binaryOverride: bin)
            Task { @MainActor in
                let launcher: ClaudeTerminalLaunching = {
                    switch ResumePreferenceHelpers.resolveTerminalKind() {
                    case .iterm2:                  return ClaudeITermLauncher()
                    case .warp:                    return ClaudeWarpLauncher()
                    case .warpPreview:             return ClaudeWarpPreviewLauncher()
                    case .ghostty:                 return ClaudeGhosttyLauncher()
                    case .macterm:                 return ClaudeMactermLauncher()
                    case .terminalApp, .unknown:   return ClaudeTerminalLauncher()
                    }
                }()
                let coord = ClaudeResumeCoordinator(env: ClaudeCLIEnvironment(), builder: ClaudeResumeCommandBuilder(), launcher: launcher)
                let result = await coord.resumeInTerminal(input: input, policy: settings.fallbackPolicy, dryRun: false)
                reportResumeFailure(launched: result.launched, error: result.error, source: s.source, in: presentingWindow)
            }
        case .droid, .openclaw, .cline, .deepseekHarness:
            // Old `default: return` (SPEC §6.C). Neither has a resume path, and the
            // `supportsResume` guard above already returned — but the arm is written out so
            // a new source fails to compile here instead of quietly doing nothing
            // behind a Resume menu item that its own descriptor said it supports.
            return
        }
    }

    // Match Codex window message display policy
    private func unifiedMessageDisplay(for s: Session) -> String {
        let count = s.messageCount
        if s.events.isEmpty {
            if let bytes = s.fileSizeBytes {
                return formattedSize(bytes)
            }
            return fallbackEstimate(count)
        } else {
            return String(format: "%3d", count)
        }
    }

    private func formattedSize(_ bytes: Int) -> String {
        let mb = Double(bytes) / 1_048_576.0
        if mb >= 10 {
            return "\(Int(round(mb)))MB"
        } else if mb >= 1 {
            return String(format: "%.1fMB", mb)
        }
        let kb = max(1, Int(round(Double(bytes) / 1024.0)))
        return "\(kb)KB"
    }

    private func fallbackEstimate(_ count: Int) -> String {
        if count >= 1000 { return "1000+" }
        return "~\(count)"
    }
    
    /// Immutable snapshot of the titles actually displayed for rows, keyed by
    /// source-qualified session identity. Mirrors row rendering (`SessionTitleCell` receives
    /// `unified.claudeDesktopTitle(for:)` as its display override): only
    /// nonempty overrides are included, everything else falls back to
    /// `session.listTitle` inside the coordinator. Pure over its inputs so
    /// search tests can pin it without a live indexer.
    static func claudeDisplayTitleSnapshot(
        sessions: [Session],
        titleFor: (Session) -> String?
    ) -> [SearchCoordinator.SessionKey: String] {
        var out: [SearchCoordinator.SessionKey: String] = [:]
        out.reserveCapacity(sessions.count)
        for session in sessions {
            guard let title = titleFor(session)?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !title.isEmpty else { continue }
            out[SearchCoordinator.SessionKey(session)] = title
        }
        return out
    }

    /// Single helper for setting or clearing the exact project selection: the
    /// list recomputes and any nonempty search restarts whether the coordinator
    /// is running or already completed, so the search coordinator always
    /// receives the selected identity and never retains an old search universe.
    /// An empty query cancels instead of starting a search.
    private func applyProjectSelection(_ selection: ProjectSelection?) {
        unified.projectSelection = selection
        unified.recomputeNow()
        restartSearchForActiveQuery()
    }

    private func hideProject(_ project: ProjectSelection) {
        guard HiddenProjects.hide(project.identity) else { return }
        if unified.projectSelection?.identity == project.identity {
            unified.projectSelection = nil
        }
        hiddenProjectNotice = project
    }

    private func restartSearchForActiveQuery() {
        runSessionSearch(deepScan: searchCoordinator.deepScanEnabled)
    }

    /// Puts a new query in the search field, from the filter bar, and searches again.
    private func setSearchQuery(_ query: String) {
        unified.queryDraft = query
        if searchState.query != query { searchState.query = query }
        searchState.replaceFieldText(query)
        if query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            unified.query = ""
            unified.recomputeNow()
            searchCoordinator.clear()
        } else {
            runSessionSearch(deepScan: true)
        }
    }


    private func restartSearchForSideChatDatasetChangeIfNeeded() {
        let q = unified.queryDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return }
        guard FilterEngine.parseOperators(q).sideChatsOnly else { return }
        scheduleDatasetSearchRestart()
    }

    /// Dataset-membership refresh: a nonempty search, running or completed,
    /// restarts when the unified (source, id) membership changes. Passes
    /// preserveResultsUntilRefreshPublishes so old results stay visible until
    /// the new run's first publication replaces them.
    private func restartSearchForDatasetMembershipChangeIfNeeded() {
        let q = unified.queryDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return }
        scheduleDatasetSearchRestart()
    }

    private func scheduleDatasetSearchRestart() {
        guard NSApp.isActive else { return }
        datasetSearchRestartCoalescer.schedule {
            guard NSApp.isActive else { return }
            runSessionSearch(deepScan: searchCoordinator.deepScanEnabled, preserveResultsUntilRefreshPublishes: true)
        }
    }

    private func runSessionSearch(deepScan: Bool, preserveResultsUntilRefreshPublishes: Bool = false) {
        let q = unified.queryDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { searchCoordinator.clear(); return }
        if !preserveResultsUntilRefreshPublishes {
            unified.requestInteractiveCatchUpIfNeeded(reason: "search-query")
        }
        let filters = Filters(query: q,
                              dateFrom: unified.dateFrom,
                              dateTo: unified.dateTo,
                              model: unified.selectedModel,
                              kinds: unified.selectedKinds,
                              repoName: nil,
                              pathContains: nil,
                              archivedCodexDesktopOnly: unified.showArchivedCodexDesktopOnly,
                              archivedClaudeDesktopOnly: unified.showArchivedClaudeDesktopOnly,
                              archivedClaudeSessionIDs: unified.archivedClaudeSessionIDs,
                              sideChatsOnly: false,
                              selectedProjectIdentity: unified.projectSelection?.identity,
                              hiddenProjectRoots: unified.hiddenProjectRoots)
        var candidates = unified.searchCandidates()
        if showActiveSessionsOnly { candidates = candidates.filter { isSessionLive($0) } }
        searchCoordinator.start(query: q,
                                filters: filters,
                                allowed: unified.allowedSearchSources(),
                                enableDeepScan: deepScan,
                                all: candidates,
                                effectiveDisplayTitles: Self.claudeDisplayTitleSnapshot(
                                    sessions: candidates,
                                    titleFor: { unified.claudeDesktopTitle(for: $0) }),
                                preserveResultsUntilRefreshPublishes: preserveResultsUntilRefreshPublishes)
    }

    private func flashAgentEnablementNoticeIfNeeded() {
        // The twelve-term `&&` chain this replaces had to be extended by hand for every
        // new source; `allCases` cannot forget one.
        let anyDisabled = SessionSource.allCases.contains { !unified.isAgentEnabled($0) }
        guard anyDisabled else {
            withAnimation { showAgentEnablementNotice = false }
            return
        }

        withAnimation { showAgentEnablementNotice = true }
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) {
            withAnimation { showAgentEnablementNotice = false }
        }
    }

    /// Row accent. The ten "other agent" sources use the same color as their toolbar pill
    /// — that was already true arm-for-arm in the switch this replaces, including
    /// antigravity's and opencode's SwiftUI `.teal`/`.purple`. Codex and Claude have no
    /// pill (they render as fixed segmented pills), and their old arms were
    /// `Color.agentCodex`/`agentClaude`, which are defined as the brand accent — so the
    /// fallback reproduces them exactly. Pinned per source and per appearance by
    /// `SessionSourceRegistryTests`' pill and brand goldens.
    private func sourceAccent(_ s: Session) -> Color {
        let descriptor = s.source.descriptor
        return descriptor.otherAgentPill?.color
            ?? Color(nsColor: SessionSourceRegistry.resolvedBrandAccent(for: s.source))
    }

    private func isSessionLive(_ session: Session) -> Bool {
        guard activeCodexSessions.supportsLiveSessions(for: session.source) else { return false }
        return livePresence(for: session) != nil
    }

    private func livePresence(for session: Session) -> CodexActivePresence? {
        if let direct = activeCodexSessions.presence(for: session) {
            return direct
        }
        let fallbackKey = Self.fallbackPresenceKey(source: session.source, sessionID: session.id)
        return cachedFallbackPresenceBySessionKey[fallbackKey]
    }

    /// Sessions eligible for fallback-presence matching whose `activeCodexSessions.presence(for:)`
    /// lookup (main-actor: hits `CodexActiveSessionsModel`'s internal lookup caches,
    /// not just Sendable data) already resolved directly. Computed on main --
    /// this is the one part of the fallback-presence pipeline that genuinely
    /// cannot move off-main (see doc comment on `buildFallbackPresenceMap`) --
    /// but it's the same O(sessions) set of calls this function always made, just
    /// isolated from the heavy grouping/sorting that used to run alongside it.
    /// Delegates to `SessionRowsBuilder.directJoinFallbackKeys` (S2 shared
    /// helper) so this file and `AgentCockpitHUDView` don't each keep their
    /// own copy of the same source-filter loop.
    private func directJoinFallbackKeys(for sessions: [Session]) -> Set<String> {
#if DEBUG
        let _span = Perf.begin("directJoinFallbackKeys", thresholdMs: 4, "sessions=\(sessions.count)")
        defer { Perf.end(_span) }
#endif
        return SessionRowsBuilder.directJoinFallbackKeys(for: sessions) { session in
            activeCodexSessions.presence(for: session)
        }
    }

    /// Main-actor, standalone fallback-presence refresh for the membership-tick
    /// "cheap path" (dots-only update when Active-only filtering is off, see the
    /// call site's comment: SET+order don't change on a live-presence poll, only
    /// dot state does, so a full rows rebuild would be wasted work). This is
    /// distinct from the rows-rebuild pipeline's fallback-presence computation
    /// (SessionRowsBuilder.build, off-main, W7 Task 1 Step 6c) -- this path must
    /// stay synchronous and main-actor because it runs on every live-poll tick
    /// independent of any rows rebuild.
    private func rebuildCachedFallbackPresences() {
        let sessions = unified.allSessions
        cachedFallbackPresenceBySessionKey = SessionRowsBuilder.buildFallbackPresenceMap(
            sessions: sessions,
            presences: activeCodexSessions.presences,
            directJoinSessionKeys: directJoinFallbackKeys(for: sessions)
        )
    }

    /// Fallback-presence join logic (`buildFallbackPresenceMap` and its
    /// private helpers, plus `fallbackClaimedPresence`/`fallbackEligibleSessions`/
    /// `fallbackSessionSort`/`fallbackPresenceSort`) lives in `SessionRowsBuilder`
    /// (Services) -- pure business logic over `Session`/`CodexActivePresence`
    /// Sendable data, with no View dependency (T2). These are thin forwarders
    /// so call sites in this file can keep using `Self.<name>(...)`.
    static func buildFallbackPresenceMap(sessions: [Session],
                                         presences: [CodexActivePresence],
                                         directJoinSessionKeys: Set<String>) -> [String: CodexActivePresence] {
        SessionRowsBuilder.buildFallbackPresenceMap(
            sessions: sessions,
            presences: presences,
            directJoinSessionKeys: directJoinSessionKeys
        )
    }

    static func fallbackPresenceKey(source: SessionSource, sessionID: String) -> String {
        SessionRowsBuilder.fallbackPresenceKey(source: source, sessionID: sessionID)
    }

    static func fallbackClaimedPresence(for session: Session,
                                        among candidateSessions: [Session],
                                        using fallbackPresences: [CodexActivePresence]) -> CodexActivePresence? {
        SessionRowsBuilder.fallbackClaimedPresence(for: session, among: candidateSessions, using: fallbackPresences)
    }

    static func fallbackEligibleSessions(from candidateSessions: [Session],
                                         hasDirectJoin: (Session) -> Bool) -> [Session] {
        SessionRowsBuilder.fallbackEligibleSessions(from: candidateSessions, hasDirectJoin: hasDirectJoin)
    }

	    private func progressLineText(_ p: SearchCoordinator.Progress) -> String {
	        switch p.phase {
	        case .idle:
	            return "Searching…"
	        case .indexed:
	            return "Searching indexed text…"
	        case .legacySmall:
	            return "Scanning sessions… \(p.scannedSmall)/\(p.totalSmall)"
	        case .legacyLarge:
	            return "Scanning sessions (large)… \(p.scannedLarge)/\(p.totalLarge)"
	        case .unindexedSmall:
	            return "Searching sessions not indexed yet… \(p.scannedSmall)/\(p.totalSmall)"
	        case .unindexedLarge:
	            return "Searching sessions not indexed yet (large)… \(p.scannedLarge)/\(p.totalLarge)"
	        case .toolOutputsSmall:
	            return "Searching full tool outputs… \(p.scannedSmall)/\(p.totalSmall)"
	        case .toolOutputsLarge:
	            return "Searching large tool outputs… \(p.scannedLarge)/\(p.totalLarge)"
	        }
	    }

    private func starHelpText(isStarred: Bool) -> String {
        let pins = UserDefaults.standard.object(forKey: PreferencesKey.Archives.starPinsSessions) as? Bool ?? true
        let unstarRemoves = UserDefaults.standard.bool(forKey: PreferencesKey.Archives.unstarRemovesArchive)
        if isStarred {
            if pins && unstarRemoves { return "Remove from Saved (deletes local copy)" }
            if pins { return "Remove from Saved (keeps local copy)" }
            return "Remove from Saved"
        } else {
            return pins ? "Save (keeps locally)" : "Save"
        }
    }
}

/// Describes one non-Codex/Claude agent toggle so it can render either as a
/// toolbar pill or as a row in the overflow filter menu without duplicating the
/// title/color/binding/shortcut in two places.
struct AgentToolbarSpec: Identifiable {
    let id: String
    let title: String
    let color: Color
    let isOn: Binding<Bool>
    let shortcut: KeyEquivalent?
}

/// Compact dropdown pill that holds all enabled agent filters in one control
/// instead of spreading individual agent pills across the search row. Shows
/// "Agents" when all enabled agents are active, the single agent name when
/// narrowed to one, or "Agents N/M" when narrowed to a subset. Keyboard
/// shortcuts (⌘1–⌘9) remain registered once in `SessionListToolbarRow`.
private struct AgentOverflowMenu: View {
    let specs: [AgentToolbarSpec]
    var isMonochrome: Bool = false

    private var activeSpecs: [AgentToolbarSpec] {
        specs.filter { $0.isOn.wrappedValue }
    }

    private var isFiltered: Bool {
        activeSpecs.count < specs.count
    }

    private var singleActiveSpec: AgentToolbarSpec? {
        isFiltered && activeSpecs.count == 1 ? activeSpecs.first : nil
    }

    private var labelTint: Color {
        guard isFiltered else { return .primary }
        if isMonochrome { return .primary }
        return singleActiveSpec?.color ?? UnifiedSessionsStyle.selectionAccent
    }

    private var strokeColor: Color {
        guard isFiltered else { return UnifiedSessionsStyle.agentPillStroke }
        return labelTint.opacity(0.55)
    }

    var body: some View {
        Menu {
            if isFiltered {
                Button("All Agents") {
                    for spec in specs where !spec.isOn.wrappedValue {
                        spec.isOn.wrappedValue = true
                    }
                }
                Divider()
            }
            ForEach(specs) { spec in
                Toggle(isOn: spec.isOn) { Text(verbatim: spec.title) }
            }
        } label: {
            HStack(spacing: 4) {
                if let single = singleActiveSpec {
                    Text(verbatim: single.title)
                } else if isFiltered {
                    Text("Agents")
                    Text(verbatim: "\(activeSpecs.count)/\(specs.count)")
                        .monospacedDigit()
                } else {
                    Text("Agents")
                }
                Image(systemName: "chevron.down")
                    .font(.system(size: 9, weight: .semibold))
            }
            .foregroundStyle(labelTint)
            .agentPillSurface(strokeColor: strokeColor)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Show or hide agents in the list")
        .accessibilityLabel(Text("Agent filters"))
    }
}

/// The shared capsule surface used by every agent pill (individual toggles and
/// the "Agents" overflow), so they stay pixel-identical.
private struct AgentPillSurface: ViewModifier {
    var horizontalPadding: CGFloat = 8
    var verticalPadding: CGFloat = 4
    var strokeColor: Color = UnifiedSessionsStyle.agentPillStroke

    func body(content: Content) -> some View {
        content
            .font(UnifiedSessionsStyle.agentTabFont)
            .padding(.horizontal, horizontalPadding)
            .padding(.vertical, verticalPadding)
            .background(
                Capsule(style: .continuous)
                    .fill(UnifiedSessionsStyle.agentPillFill)
            )
            .overlay(
                Capsule(style: .continuous)
                    .stroke(strokeColor, lineWidth: 1)
            )
            .contentShape(Rectangle())
    }
}

private extension View {
    func agentPillSurface(horizontal: CGFloat = 8,
                          vertical: CGFloat = 4,
                          strokeColor: Color = UnifiedSessionsStyle.agentPillStroke) -> some View {
        modifier(AgentPillSurface(horizontalPadding: horizontal,
                                  verticalPadding: vertical,
                                  strokeColor: strokeColor))
    }
}

private struct AgentTabToggle: View {
    let title: String
    let color: Color
    let isMonochrome: Bool
    @Binding var isOn: Bool

    private var activeColor: Color { isMonochrome ? .primary : color }
    private var textColor: Color {
        if isOn { return activeColor }
        return isMonochrome ? .secondary : .primary
    }

    var body: some View {
        Button(action: { isOn.toggle() }) {
            Text(title)
                .foregroundStyle(textColor)
                .agentPillSurface()
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(title))
        .accessibilityValue(Text(isOn ? "On" : "Off"))
    }
}

private struct ActiveSessionsOnlyToggle: View {
    @Binding var isOn: Bool

    private let dotSize: CGFloat = 7.8

    private var dotColor: Color {
        isOn ? UnifiedSessionsStyle.selectionAccent : Color.secondary.opacity(0.5)
    }

    var body: some View {
        Button(action: { isOn.toggle() }) {
            HStack(spacing: 0) {
                Circle()
                    .fill(dotColor)
                    .frame(width: dotSize, height: dotSize)
            }
            .frame(minHeight: 15)
            .padding(.horizontal, 7)
            .padding(.vertical, 4)
            .background(
                Capsule(style: .continuous)
                    .fill(UnifiedSessionsStyle.agentPillFill)
            )
            .overlay(
                Capsule(style: .continuous)
                    .stroke(UnifiedSessionsStyle.agentPillStroke, lineWidth: 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("Live sessions only"))
        .accessibilityValue(Text(isOn ? "On" : "Off"))
    }
}

private struct ArchivedCodexDesktopIconToggle: View {
    @Binding var isOn: Bool
    @Binding var includeCodex: Bool

    var body: some View {
        Button(action: toggle) {
            Image(systemName: isOn ? "archivebox.fill" : "archivebox")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(isOn ? UnifiedSessionsStyle.selectionAccent : .secondary)
                .frame(minWidth: 14)
                .padding(.horizontal, 9)
                .padding(.vertical, 6)
                .background(
                    Capsule(style: .continuous)
                        .fill(UnifiedSessionsStyle.agentPillFill)
                )
                .overlay(
                    Capsule(style: .continuous)
                        .stroke(isOn ? UnifiedSessionsStyle.selectionAccent.opacity(0.55) : UnifiedSessionsStyle.agentPillStroke, lineWidth: 1)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("Narrow Codex to archived Desktop sessions"))
        .accessibilityValue(Text(isOn ? "On" : "Off"))
    }

    private func toggle() {
        let nextValue = !isOn
        if nextValue, !includeCodex {
            includeCodex = true
        }
        isOn = nextValue
    }
}

private struct ToolbarIcon: View {
    let systemName: String
    var isActive: Bool = false
    var activeColor: Color = UnifiedSessionsStyle.selectionAccent
    var opacity: Double? = nil
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Image(systemName: systemName)
            .font(UnifiedSessionsStyle.toolbarIconFont)
            .frame(width: UnifiedSessionsStyle.toolbarIconSize, height: UnifiedSessionsStyle.toolbarIconSize)
            .foregroundStyle(isActive ? activeColor : .primary)
            .opacity((opacity ?? 1) * (isEnabled ? 1 : 0.4))
    }
}

private struct ToolbarIconButton<Label: View>: View {
    let help: String
    let label: (Bool) -> Label
    let action: () -> Void
    @State private var isHovering: Bool = false

    var body: some View {
        Button(action: action) {
            label(isHovering)
                .frame(width: UnifiedSessionsStyle.toolbarButtonSize, height: UnifiedSessionsStyle.toolbarButtonSize)
                .background(
                    RoundedRectangle(cornerRadius: UnifiedSessionsStyle.toolbarButtonCornerRadius, style: .continuous)
                        .fill(Color.black.opacity(isHovering ? UnifiedSessionsStyle.toolbarHoverOpacity : 0))
                )
                .contentShape(RoundedRectangle(cornerRadius: UnifiedSessionsStyle.toolbarButtonCornerRadius, style: .continuous))
        }
        .buttonStyle(.plain)
        .help(help)
        .onHover { hovering in isHovering = hovering }
        .animation(.easeInOut(duration: 0.15), value: isHovering)
    }
}

private struct ToolbarIconToggle: View {
    @Binding var isOn: Bool
    let onSymbol: String
    let offSymbol: String
    let help: String
    var activeColor: Color = UnifiedSessionsStyle.selectionAccent
    var accessibilityLabel: String = "Toggle"

    var body: some View {
        ToolbarIconButton(help: help) { _ in
            ToolbarIcon(systemName: isOn ? onSymbol : offSymbol,
                        isActive: isOn,
                        activeColor: activeColor)
        } action: {
            isOn.toggle()
        }
        .accessibilityLabel(Text(accessibilityLabel))
        .accessibilityValue(Text(isOn ? "On" : "Off"))
    }
}

private struct ToolbarGroupDivider: View {
    var body: some View {
        Divider()
            .frame(height: 18)
    }
}

// Stable transcript host that preserves layout identity across provider switches
struct TranscriptHostView: View {
    let kind: SessionSource
    let selection: String?
    /// Twelve positional indexer properties collapse to one catalog. This is the enumerated
    /// concrete-type site (SPEC §6.A.6): each transcript view below is generic over its own
    /// indexer class, so the downcasts stay, but they are now resolved in one place from the
    /// same objects `coveredSources` is tested against.
    let catalog: SessionProviderCatalog
    var keepsInactiveProvidersMounted = true
    private var codexIndexer: SessionIndexer { catalog.indexer(.codex, as: SessionIndexer.self) }
    private var claudeIndexer: ClaudeSessionIndexer { catalog.indexer(.claude, as: ClaudeSessionIndexer.self) }
    private var antigravityIndexer: AntigravitySessionIndexer { catalog.indexer(.antigravity, as: AntigravitySessionIndexer.self) }
    private var opencodeIndexer: OpenCodeSessionIndexer { catalog.indexer(.opencode, as: OpenCodeSessionIndexer.self) }
    private var hermesIndexer: HermesSessionIndexer { catalog.indexer(.hermes, as: HermesSessionIndexer.self) }
    private var copilotIndexer: CopilotSessionIndexer { catalog.indexer(.copilot, as: CopilotSessionIndexer.self) }
    private var droidIndexer: DroidSessionIndexer { catalog.indexer(.droid, as: DroidSessionIndexer.self) }
    private var openclawIndexer: OpenClawSessionIndexer { catalog.indexer(.openclaw, as: OpenClawSessionIndexer.self) }
    private var cursorIndexer: CursorSessionIndexer { catalog.indexer(.cursor, as: CursorSessionIndexer.self) }
    private var piIndexer: PiSessionIndexer { catalog.indexer(.pi, as: PiSessionIndexer.self) }
    private var kimiIndexer: KimiSessionIndexer { catalog.indexer(.kimi, as: KimiSessionIndexer.self) }
    private var grokIndexer: GrokSessionIndexer { catalog.indexer(.grok, as: GrokSessionIndexer.self) }
    private var qwenIndexer: QwenSessionIndexer { catalog.indexer(.qwen, as: QwenSessionIndexer.self) }
    private var devinIndexer: DevinSessionIndexer { catalog.indexer(.devin, as: DevinSessionIndexer.self) }
    private var fxIndexer: FxSessionIndexer { catalog.indexer(.fx, as: FxSessionIndexer.self) }
    private var clineIndexer: ClineSessionIndexer { catalog.indexer(.cline, as: ClineSessionIndexer.self) }
    private var deepSeekHarnessIndexer: DeepSeekHarnessSessionIndexer {
        catalog.indexer(.deepseekHarness, as: DeepSeekHarnessSessionIndexer.self)
    }

    var body: some View {
        ZStack {
            if keepsInactiveProvidersMounted {
                // Preserve provider view identity across source changes in the Sessions split.
                ForEach(SessionSource.allCases, id: \.self) { source in
                    transcript(for: source)
                        .opacity(kind == source ? 1 : 0)
                }
            } else {
                transcript(for: kind)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
    }

    @ViewBuilder
    private func transcript(for source: SessionSource) -> some View {
        switch source {
        case .codex:
            TranscriptPlainView(sessionID: selection)
                .environmentObject(codexIndexer)
        case .claude:
            ClaudeTranscriptView(indexer: claudeIndexer, sessionID: selection)
        case .antigravity:
            AntigravityTranscriptView(indexer: antigravityIndexer, sessionID: selection)
        case .opencode:
            OpenCodeTranscriptView(indexer: opencodeIndexer, sessionID: selection)
        case .hermes:
            HermesTranscriptView(indexer: hermesIndexer, sessionID: selection)
        case .copilot:
            CopilotTranscriptView(indexer: copilotIndexer, sessionID: selection)
        case .droid:
            DroidTranscriptView(indexer: droidIndexer, sessionID: selection)
        case .openclaw:
            OpenClawTranscriptView(indexer: openclawIndexer, sessionID: selection)
        case .cursor:
            CursorTranscriptView(indexer: cursorIndexer, sessionID: selection)
        case .pi:
            UnifiedTranscriptView(
                indexer: piIndexer,
                sessionID: selection,
                sessionIDExtractor: { $0.id.isEmpty ? nil : $0.id },
                sessionIDLabel: "Pi",
                enableCaching: false
            )
        case .kimi:
            UnifiedTranscriptView(
                indexer: kimiIndexer,
                sessionID: selection,
                sessionIDExtractor: { $0.id.isEmpty ? nil : $0.id },
                sessionIDLabel: "Kimi Code",
                enableCaching: false
            )
        case .grok:
            UnifiedTranscriptView(
                indexer: grokIndexer,
                sessionID: selection,
                sessionIDExtractor: { $0.id.isEmpty ? nil : $0.id },
                sessionIDLabel: "Grok CLI",
                enableCaching: false
            )
        case .qwen:
            UnifiedTranscriptView(
                indexer: qwenIndexer,
                sessionID: selection,
                sessionIDExtractor: { $0.id.isEmpty ? nil : $0.id },
                sessionIDLabel: "Qwen Code",
                enableCaching: false
            )
        case .devin:
            UnifiedTranscriptView(
                indexer: devinIndexer,
                sessionID: selection,
                sessionIDExtractor: { $0.id.isEmpty ? nil : $0.id },
                sessionIDLabel: "Devin CLI",
                enableCaching: false
            )
        case .fx:
            UnifiedTranscriptView(
                indexer: fxIndexer,
                sessionID: selection,
                sessionIDExtractor: { $0.id.isEmpty ? nil : $0.id },
                sessionIDLabel: "fx",
                enableCaching: false
            )
        case .cline:
            UnifiedTranscriptView(
                indexer: clineIndexer,
                sessionID: selection,
                sessionIDExtractor: { $0.id.isEmpty ? nil : $0.id },
                sessionIDLabel: "Cline",
                enableCaching: false
            )
        case .deepseekHarness:
            UnifiedTranscriptView(
                indexer: deepSeekHarnessIndexer,
                sessionID: selection,
                sessionIDExtractor: { $0.id.isEmpty ? nil : $0.id },
                sessionIDLabel: "DeepSeek",
                enableCaching: false
            )
        }
    }

    // The exhaustive switch above requires a renderer for each provider.
    static let coveredSources = Set(SessionSource.allCases)
}

/// One double-click can reach the row twice (the title cell and the table). Only the
/// first request for a chat should open or resume it.
@MainActor
private enum OpenThrottle {
    private static var last: (id: String, at: Date)?

    static func allows(_ id: String, now: Date = Date()) -> Bool {
        if let last, last.id == id, now.timeIntervalSince(last.at) < 1 { return false }
        last = (id, now)
        return true
    }
}

// Session title cell with inline Antigravity refresh affordance (hover-only)
private struct SessionTitleCell: View, Equatable {
    let session: Session
    let displayTitleOverride: String?
    let searchHit: SearchHit?
    let excerptLines: Int
    let showAlso: Bool
    let antigravityIndexer: AntigravitySessionIndexer
    let rowMeta: SubagentRowMeta?
    let sideChatParentContext: String?
    let isExpanded: Bool
    let onToggleExpand: ((String) -> Void)?
    @State private var hover: Bool = false

    static func == (lhs: SessionTitleCell, rhs: SessionTitleCell) -> Bool {
        lhs.session.id == rhs.session.id
            && lhs.session.source == rhs.session.source
            && lhs.session.listTitle == rhs.session.listTitle
            && lhs.session.isSubagent == rhs.session.isSubagent
            && lhs.session.isSideChat == rhs.session.isSideChat
            && lhs.session.isDeleted == rhs.session.isDeleted
            && lhs.session.subagentType == rhs.session.subagentType
            && lhs.session.model == rhs.session.model
            && lhs.session.reasoningEffort == rhs.session.reasoningEffort
            && lhs.displayTitleOverride == rhs.displayTitleOverride
            && lhs.searchHit == rhs.searchHit
            && lhs.excerptLines == rhs.excerptLines
            && lhs.showAlso == rhs.showAlso
            && lhs.rowMeta == rhs.rowMeta
            && lhs.sideChatParentContext == rhs.sideChatParentContext
            && lhs.isExpanded == rhs.isExpanded
    }

    var body: some View {
        let isNestedSubagent = (rowMeta?.depth ?? 0) > 0
        let showFlatSubagentMarker = session.isSubagent && !isNestedSubagent
        HStack(spacing: 4) {
            // Indent nested rows by depth. A nested row can itself be a parent
            // (subagent that spawned subagents), so this can't live in the
            // chevron's `else` branch or those rows would read as top-level.
            if isNestedSubagent {
                Spacer().frame(width: CGFloat(20 * (rowMeta?.depth ?? 1)))
            }
            // Disclosure chevron for parents with children
            if let meta = rowMeta, meta.hasChildren {
                Button(action: { onToggleExpand?(session.id) }) {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .medium))
                        .rotationEffect(.degrees(isExpanded ? 90 : 0))
                        .animation(.easeInOut(duration: 0.15), value: isExpanded)
                }
                .buttonStyle(.plain)
                .frame(width: 16)
                .foregroundStyle(.secondary)
                if meta.hasWorkflowChildren {
                    Image(systemName: "arrow.triangle.branch")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.secondary)
                        .help("Spawned a workflow · \(meta.childCount) agents")
                        .accessibilityLabel("Spawned a workflow")
                }
                Text("(\(meta.childCount))")
                    .font(SessionListTypography.childCountFont)
                    .foregroundStyle(.secondary)
            }

            if showFlatSubagentMarker {
                Text("sub")
                    .font(SessionListTypography.badgeEmphasizedFont)
                    .padding(.horizontal, 4)
                    .padding(.vertical, 1)
                    .background(Color.secondary.opacity(0.12))
                    .foregroundStyle(.secondary)
                    .clipShape(RoundedRectangle(cornerRadius: 3))
                    .accessibilityLabel("Subagent")
                    .help(subagentPillHelp)
            }

            if session.isSideChat {
                Text("side")
                    .font(SessionListTypography.badgeEmphasizedFont)
                    .padding(.horizontal, 4)
                    .padding(.vertical, 1)
                    .background(Color.green.opacity(0.18))
                    .foregroundStyle(.green)
                    .clipShape(RoundedRectangle(cornerRadius: 3))
                    .accessibilityLabel("Side chat")
                    .help("Codex side chat")
            }

            // Subagent type badge (only when hierarchy nesting is active)
            if isNestedSubagent {
                if let agentType = session.subagentType, !agentType.isEmpty {
                    Text(WorkflowSubagentBadge.displayLabel(for: agentType))
                        .font(SessionListTypography.badgeFont)
                        .padding(.horizontal, 4)
                        .padding(.vertical, 1)
                        .background(Color.purple.opacity(0.15))
                        .foregroundStyle(.purple)
                        .clipShape(RoundedRectangle(cornerRadius: 3))
                        .help(subagentPillHelp)
                }
                // Model badge
                if let abbreviated = ModelNameAbbreviator.abbreviate(
                    SessionInfoMetadataSanitizer.model(session.model, source: session.source)) {
                    Text(abbreviated)
                        .font(SessionListTypography.badgeFont)
                        .padding(.horizontal, 4)
                        .padding(.vertical, 1)
                        .background(Color.blue.opacity(0.12))
                        .foregroundStyle(.blue)
                        .clipShape(RoundedRectangle(cornerRadius: 3))
                }
            }

            if session.isDeleted {
                Text("deleted")
                    .font(SessionListTypography.badgeFont)
                    .padding(.horizontal, 4)
                    .padding(.vertical, 1)
                    .background(Color.red.opacity(0.12))
                    .foregroundStyle(.red)
                    .clipShape(RoundedRectangle(cornerRadius: 3))
                    .accessibilityLabel("Deleted session")
            }

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(displayTitle)
                        .font(SessionListTypography.titleFont(hasExcerpt: searchHit != nil))
                        .lineLimit(1)
                        .truncationMode(.tail)
                    if session.isSideChat, let sideChatParentContext {
                        Text("of \(sideChatParentContext)")
                            .font(SessionListTypography.sideChatParentFont)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                }
                if let searchHit {
                    Text(Self.excerptText(searchHit))
                        .font(SessionListTypography.excerptFont)
                        .lineLimit(min(3, max(1, excerptLines)))
                        .truncationMode(.tail)
                    if showAlso, !searchHit.also.isEmpty {
                        Text(String(localized: "Also in \(searchHit.also.map(\.label).formatted(.list(type: .and)))",
                                    comment: "Search result: other parts of the chat that match too, e.g. Also in Tool calls and Tool output."))
                            .font(SessionListTypography.alsoMatchesFont)
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                    }
                }
            }
            .background(Color.clear)
            .frame(maxWidth: .infinity, alignment: .leading)

            if session.source == .antigravity {
                AntigravityPreviewRefreshButton(
                    indexer: antigravityIndexer,
                    sessionID: session.id,
                    isHovered: hover
                )
            }
        }
        .onHover { hover = $0 }
    }

    private var displayTitle: String {
        SessionInfoMetadataSanitizer.rowTitle(for: session, override: displayTitleOverride) ?? "Untitled session"
    }

    /// "My prompts  …the passage with the matched words in bold…", the field in its transcript color.
    private static func excerptText(_ hit: SearchHit) -> AttributedString {
        var label = hit.inSubagent
            ? String(localized: "Sub-agent \(hit.field.label)",
                     comment: "Search result: the passage is from a sub-agent of this chat, e.g. Sub-agent Replies.")
            : hit.field.label
        if let part = hit.part, let count = hit.partCount {
            label += " · " + String(localized: "part \(part) of \(count)",
                                    comment: "Search result: which stored file of a long chat matched, e.g. part 3 of 5.")
        }
        var out = AttributedString(label)
        out.foregroundColor = fieldColor(hit.field)
        out.inlinePresentationIntent = .stronglyEmphasized
        if hit.excerpt != nil { out += AttributedString("  ") }
        var isMatch = false
        let pieces = SearchHit.plain(hit.excerpt ?? "").split(omittingEmptySubsequences: false) {
            $0 == SearchHit.markStart || $0 == SearchHit.markEnd
        }
        for piece in pieces {
            var part = AttributedString(String(piece))
            part.foregroundColor = isMatch ? .primary : .secondary
            if isMatch { part.inlinePresentationIntent = .stronglyEmphasized }
            out += part
            isMatch.toggle()
        }
        return out
    }

    private var subagentPillHelp: String {
        guard let effort = session.reasoningEffort?.trimmingCharacters(in: .whitespacesAndNewlines),
              !effort.isEmpty else {
            return "Subagent"
        }
        return "Subagent\nReasoning effort: \(effort)"
    }

    /// The color of the transcript chip that shows this field, so the label says where a click lands.
    static func fieldColor(_ field: TranscriptField) -> Color {
        switch field {
        case .title: return .secondary
        case .user: return TranscriptColorSystem.semanticAccent(.user)
        case .assistant: return TranscriptColorSystem.semanticAccent(.assistant)
        case .toolCall, .toolOutput: return TranscriptColorSystem.semanticAccent(.toolCall)
        }
    }
}

private struct AntigravityPreviewRefreshButton: View {
    @ObservedObject var indexer: AntigravitySessionIndexer
    let sessionID: String
    let isHovered: Bool

    var body: some View {
        if indexer.isPreviewStale(id: sessionID) {
            Button(action: { indexer.refreshPreview(id: sessionID) }) {
                Text("Refresh")
                    .font(SessionListTypography.inlineActionFont)
            }
            .buttonStyle(.bordered)
            .tint(.teal)
            .opacity(isHovered ? 1 : 0)
            .help("Update this session's preview to reflect the latest file contents")
        }
    }
}

// Stable cell to prevent Table reuse glitches in Project column
private struct ProjectCellView: View {
    let id: String
    let display: String
    let worktree: String?
    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(display)
                .font(SessionListTypography.metadataFont)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.tail)
            if let worktree, !worktree.isEmpty, worktree != display {
                Text(worktree)
                    .font(SessionListTypography.worktreeFont)
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
        }
        .id("project-cell-\(id)")
    }
}

/// A scope toggle living inside the search field. Reads as part of the query,
/// which is what it is, instead of as another toolbar action.
private struct SearchScopeChip: View {
    @Binding var isOn: Bool
    let symbol: String
    let title: LocalizedStringResource
    let help: LocalizedStringResource
    var body: some View {
        Button { isOn.toggle() } label: {
            Image(systemName: isOn ? "\(symbol).fill" : symbol)
                .font(.system(size: 12, weight: .semibold))
                .frame(minWidth: 20, minHeight: 20)
            .foregroundStyle(isOn ? Color.accentColor : Color.secondary)
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(
                Capsule().fill(isOn ? Color.accentColor.opacity(0.14) : Color.clear)
            )
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .help(Text(help))
        .accessibilityLabel(Text(title))
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// Search options: a form for what the search field can say, so a filter such as
/// "older than 2 months" needs no typed syntax. Search writes the query into the field,
/// where it can be read, edited and typed again next time.
private struct SearchOptionsView: View {
    @State private var form: SearchQueryForm
    @State private var field: TranscriptField?
    /// Last active shows the amount, unit and day controls instead of the presets.
    @State private var customDate: Bool
    let projects: [String]
    let apply: (String, TranscriptField?) -> Void
    let cancel: () -> Void

    init(form: SearchQueryForm, field: TranscriptField?, projects: [String],
         apply: @escaping (String, TranscriptField?) -> Void, cancel: @escaping () -> Void) {
        _form = State(initialValue: form)
        _field = State(initialValue: field)
        _customDate = State(initialValue: form.when == .between || (form.when != .anyTime && form.datePreset == nil))
        self.projects = projects
        self.apply = apply
        self.cancel = cancel
    }

    var body: some View {
        let query = form.query()
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 8) {
                Image(systemName: "line.3.horizontal.decrease.circle.fill")
                    .font(.system(size: 18))
                    .foregroundStyle(Color.accentColor)
                Text("Search options", comment: "Accessibility label of the button that opens the Search options form, and the form's title.")
                    .font(.system(size: 15, weight: .semibold))
                Spacer()
                Text(verbatim: "⌥⌘O")
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }

            section(Text("Find", comment: "Search options: heading of the Words and Exact phrase fields.")) {
                VStack(spacing: 6) {
                    inputRow(symbol: "text.magnifyingglass", text: $form.words,
                             label: Text("Words", comment: "Search options: label of the field for words to search for."),
                             prompt: Text("Any of these words", comment: "Search options: placeholder of the Words field; chats with more of the words rank first."))
                    inputRow(symbol: "quote.opening", text: $form.phrase,
                             label: Text("Exact phrase", comment: "Search options: label of the field for words that must appear together in this order."),
                             prompt: Text("These words in this order", comment: "Search options: placeholder of the Exact phrase field."))
                }
            }

            VStack(alignment: .leading, spacing: 7) {
                HStack(alignment: .center) {
                    sectionTitle(Text("Last active", comment: "Search options: label of the date filter; compares the date the session list shows."))
                    Spacer()
                    OptionChip(isOn: customDate, symbol: "slider.horizontal.3") {
                        Text("Custom…", comment: "Search options date filter: choose your own number of days, weeks, months or years, or two days.")
                    } action: {
                        customDate = true
                        if form.when == .anyTime { form.when = .olderThan }
                    }
                }
                // Recent on one row, older on the next.
                ChipFlowLayout(spacing: 6) {
                    OptionChip(isOn: !customDate && form.when == .anyTime) {
                        Text("Any time", comment: "Search options date filter: no date limit.")
                    } action: { customDate = false; form.when = .anyTime }
                    ForEach(SearchQueryForm.datePresets.filter { $0.when == .inLast }) { preset in
                        presetChip(preset)
                    }
                }
                ChipFlowLayout(spacing: 6) {
                    ForEach(SearchQueryForm.datePresets.filter { $0.when == .olderThan }) { preset in
                        presetChip(preset)
                    }
                }
                if customDate { customDateControls }
            }

            section(Text("Search in", comment: "Title of the menu on the magnifier in the session search field, and its accessibility label.")) {
                ChipFlowLayout(spacing: 6) {
                    OptionChip(isOn: field == nil) {
                        Text("Everything", comment: "Option in the Search in menu: search titles, prompts, replies, tool calls and tool output together.")
                    } action: { field = nil }
                    ForEach(SearchPreferences.fields) { option in
                        OptionChip(isOn: field == option, dot: SessionTitleCell.fieldColor(option)) {
                            Text(option.label)
                        } action: { field = option }
                    }
                }
            }

            section(Text("Project and folder", comment: "Search options: heading of the Project and Folder fields and the side chats checkbox.")) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        inputRow(symbol: "square.stack.3d.up", text: $form.project,
                                 label: Text("Project"),
                                 prompt: Text("Name contains", comment: "Search options: placeholder of the Project field."))
                        if !projects.isEmpty {
                            Menu {
                                ForEach(projects, id: \.self) { name in
                                    Button(name) { form.project = name }
                                }
                            } label: {
                                Image(systemName: "chevron.down.circle")
                            }
                            .menuStyle(.borderlessButton)
                            .menuIndicator(.hidden)
                            .fixedSize()
                            .help(String(localized: "Recent projects", comment: "Search options: tooltip of the menu that fills the Project field with a recently active project."))
                        }
                    }
                    inputRow(symbol: "folder", text: $form.folder,
                             label: Text("Folder", comment: "Search options: label of the field matched against the session's working folder."),
                             prompt: Text("Path contains", comment: "Search options: placeholder of the Folder field, matched against the session's working folder."))
                    Toggle(isOn: $form.sideChatsOnly) {
                        Text("Side chats only", comment: "Search options: checkbox that limits the search to side chats.")
                    }
                    .toggleStyle(.checkbox)
                    .padding(.top, 2)
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Image(systemName: "keyboard")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                    if query.isEmpty {
                        Text("Choose words or filters above.", comment: "Search options: shown in place of the query preview while the form is empty.")
                            .font(.system(size: 12))
                            .foregroundStyle(.tertiary)
                    } else {
                        Text(verbatim: query)
                            .font(.system(size: 12, design: .monospaced))
                            .textSelection(.enabled)
                            .lineLimit(3)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.accentColor.opacity(0.08)))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.accentColor.opacity(0.25)))
                Text("This is what Search puts in the search field. These filters can also be typed there: older:2m, newer:1w, before:2026-10-01, after:2026-10-01, repo:NAME, path:VALUE, #side.",
                     comment: "Search options: note under the preview of the query. Keep the filter examples as written.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack {
                Button {
                    form = SearchQueryForm()
                    field = nil
                    customDate = false
                } label: { Text("Clear") }
                Spacer()
                Button(action: cancel) { Text("Cancel") }
                    .keyboardShortcut(.cancelAction)
                Button { apply(query, field) } label: { Text("Search") }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
            }
        }
        .padding(18)
        .frame(width: 580)
    }

    private func sectionTitle(_ title: Text) -> some View {
        title
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(.secondary)
            .accessibilityAddTraits(.isHeader)
    }

    private func section<Content: View>(_ title: Text, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            sectionTitle(title)
            content()
        }
    }

    private func presetChip(_ preset: SearchQueryForm.DatePreset) -> some View {
        OptionChip(isOn: !customDate && form.datePreset == preset) {
            presetLabel(preset)
        } action: { customDate = false; form.apply(preset) }
    }

    private func inputRow(symbol: String, text: Binding<String>, label: Text, prompt: Text) -> some View {
        HStack(spacing: 7) {
            Image(systemName: symbol)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .frame(width: 16)
                .accessibilityHidden(true)
            TextField(text: text, prompt: prompt) { label }
                .textFieldStyle(.plain)
                .accessibilityLabel(label)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 7).fill(Color(nsColor: .textBackgroundColor)))
        .overlay(RoundedRectangle(cornerRadius: 7).stroke(Color(nsColor: .separatorColor)))
    }

    private func presetLabel(_ preset: SearchQueryForm.DatePreset) -> Text {
        Text(verbatim: SearchFilterLabel.presetName(preset))
    }

    private func unitLabel(_ unit: SearchQuery.DurationUnit) -> Text {
        let one = form.amount == 1
        switch unit {
        case .days: return one ? Text("day", comment: "Search options date unit after the number 1: In the last 1 day.")
                               : Text("days", comment: "Search options date unit, after a number: In the last 3 days.")
        case .weeks: return one ? Text("week", comment: "Search options date unit after the number 1: In the last 1 week.")
                                : Text("weeks", comment: "Search options date unit, after a number: In the last 2 weeks.")
        case .months: return one ? Text("month", comment: "Search options date unit after the number 1: Older than 1 month.")
                                 : Text("months", comment: "Search options date unit, after a number: Older than 2 months.")
        case .years: return one ? Text("year", comment: "Search options date unit after the number 1: Older than 1 year.")
                                : Text("years", comment: "Search options date unit, after a number: Older than 1 year.")
        case .hours: return Text(verbatim: unit.rawValue)
        }
    }

    private var customDateControls: some View {
        HStack(spacing: LayoutTokens.xs) {
            Picker(selection: $form.when) {
                Text("In the last", comment: "Search options date filter: active within the last N days, weeks, months or years.").tag(SearchQueryForm.When.inLast)
                Text("Older than", comment: "Search options date filter: last active more than N days, weeks, months or years ago.").tag(SearchQueryForm.When.olderThan)
                Text("Between", comment: "Search options date filter: last active between two days, both included.").tag(SearchQueryForm.When.between)
            } label: {
                Text("Last active", comment: "Search options: label of the date filter; compares the date the session list shows.")
            }
            .labelsHidden()
            .fixedSize()

            switch form.when {
            case .anyTime:
                EmptyView()
            case .inLast, .olderThan:
                TextField(value: $form.amount, format: .number) {
                    Text("Amount", comment: "Search options: accessibility label of the number in In the last or Older than.")
                }
                .labelsHidden()
                .multilineTextAlignment(.trailing)
                .frame(width: 44)
                Stepper(value: $form.amount, in: 1...999) {
                    Text("Amount", comment: "Search options: accessibility label of the number in In the last or Older than.")
                }
                .labelsHidden()
                Picker(selection: $form.unit) {
                    ForEach(SearchQueryForm.units, id: \.self) { unit in
                        unitLabel(unit).tag(unit)
                    }
                } label: {
                    Text("Unit", comment: "Search options: accessibility label of the days, weeks, months or years menu.")
                }
                .labelsHidden()
                .fixedSize()
            case .between:
                DatePicker(selection: $form.from, displayedComponents: .date) {
                    Text("First day", comment: "Search options: accessibility label of the first day of the Between date filter.")
                }
                .labelsHidden()
                Text("to", comment: "Search options: between two dates, as in 2026-10-01 to 2026-10-31.")
                DatePicker(selection: $form.to, displayedComponents: .date) {
                    Text("Last day", comment: "Search options: accessibility label of the last day of the Between date filter.")
                }
                .labelsHidden()
            }
            Spacer(minLength: 0)
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.04)))
    }
}

/// A capsule that can be chosen, for the presets and scopes in Search options.
private struct OptionChip<Label: View>: View {
    let isOn: Bool
    var symbol: String? = nil
    var dot: Color? = nil
    @ViewBuilder let label: () -> Label
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let dot {
                    Circle().fill(dot).frame(width: 7, height: 7)
                }
                if let symbol {
                    Image(systemName: symbol).font(.system(size: 10, weight: .semibold))
                }
                label()
            }
            .font(.system(size: 12))
            .foregroundStyle(isOn ? Color.accentColor : Color.primary)
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(Capsule().fill(isOn ? Color.accentColor.opacity(0.16) : Color.primary.opacity(0.05)))
            .overlay(Capsule().stroke(isOn ? Color.accentColor.opacity(0.65) : Color.primary.opacity(0.12)))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// Lays chips out in rows, wrapping to the next row when one is full.
private struct ChipFlowLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, widest: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0, x + size.width > maxWidth {
                y += rowHeight + spacing; x = 0; rowHeight = 0
            }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
            widest = max(widest, x - spacing)
        }
        return CGSize(width: proposal.width ?? widest, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > bounds.minX, x + size.width > bounds.maxX {
                y += rowHeight + spacing; x = bounds.minX; rowHeight = 0
            }
            subview.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}

/// Labels for search filters, shared by the filter bar and Search options.
enum SearchFilterLabel {
    static func describe(_ value: SearchFilterToken.Value) -> (symbol: String, label: String) {
        switch value {
        case .olderThan(let amount, let unit):
            return ("calendar", String(localized: "Older than \(duration(amount, unit))",
                                       comment: "Filter chip under the search field for older:, e.g. Older than 2 months."))
        case .inLast(let amount, let unit):
            return ("calendar", String(localized: "Past \(duration(amount, unit))",
                                       comment: "Filter chip under the search field for newer:, e.g. Past 2 weeks."))
        case .before(let day):
            return ("calendar", String(localized: "Before \(day.formatted(date: .abbreviated, time: .omitted))",
                                       comment: "Filter chip under the search field for before:, e.g. Before Oct 1, 2026."))
        case .since(let day):
            return ("calendar", String(localized: "Since \(day.formatted(date: .abbreviated, time: .omitted))",
                                       comment: "Filter chip under the search field for after:, which includes that day, e.g. Since Oct 1, 2026."))
        case .project(let name):
            return ("square.stack.3d.up", String(localized: "Project: \(name)",
                                                 comment: "Filter chip under the search field for repo:, e.g. Project: RaiStones."))
        case .folder(let path):
            return ("folder", String(localized: "Folder: \(path)",
                                     comment: "Filter chip under the search field for path:, e.g. Folder: Kode."))
        case .sideChats:
            return ("bubble.left.and.bubble.right", String(localized: "Side chats",
                                                           comment: "Filter chip under the search field for #side."))
        }
    }

    /// "2 months", "1 week", in the system language.
    static func duration(_ amount: Int, _ unit: SearchQuery.DurationUnit) -> String {
        var components = DateComponents()
        let allowed: NSCalendar.Unit
        switch unit {
        case .hours: components.hour = amount; allowed = .hour
        case .days: components.day = amount; allowed = .day
        case .weeks: components.weekOfMonth = amount; allowed = .weekOfMonth
        case .months: components.month = amount; allowed = .month
        case .years: components.year = amount; allowed = .year
        }
        let formatter = DateComponentsFormatter()
        formatter.unitsStyle = .full
        formatter.allowedUnits = allowed
        return formatter.string(from: components) ?? "\(amount)\(unit.rawValue)"
    }

    static func presetName(_ preset: SearchQueryForm.DatePreset) -> String {
        switch preset.id {
        case "inLast-1d": return String(localized: "Past day", comment: "Search options date preset: last active in the past 24 hours.")
        case "inLast-1w": return String(localized: "Past week", comment: "Search options date preset: last active in the past 7 days.")
        case "inLast-1m": return String(localized: "Past month", comment: "Search options date preset: last active in the past month.")
        case "inLast-3m": return String(localized: "Past 3 months", comment: "Search options date preset: last active in the past 3 months.")
        case "inLast-1y": return String(localized: "Past year", comment: "Search options date preset: last active in the past year.")
        case "olderThan-1m": return String(localized: "Older than 1 month", comment: "Search options date preset: last active more than a month ago.")
        case "olderThan-3m": return String(localized: "Older than 3 months", comment: "Search options date preset: last active more than 3 months ago.")
        case "olderThan-6m": return String(localized: "Older than 6 months", comment: "Search options date preset: last active more than 6 months ago.")
        case "olderThan-1y": return String(localized: "Older than 1 year", comment: "Search options date preset: last active more than a year ago.")
        default: return preset.id
        }
    }

    static var anyTime: String { String(localized: "Any time", comment: "Search options date filter: no date limit.") }

    /// What the date menu shows: a preset's name, a day range, or the filters as typed.
    static func dates(_ tokens: [SearchFilterToken], query: String) -> String {
        let dates = tokens.filter { SearchQueryEdit.isDate($0.value) }
        if dates.isEmpty { return anyTime }
        if let preset = SearchQueryEdit.datePreset(of: query) { return presetName(preset) }
        var since: Date?, before: Date?
        for token in dates {
            if case .since(let day) = token.value { since = day }
            if case .before(let day) = token.value { before = day }
        }
        if dates.count == 2, let since, let before,
           let last = Calendar.current.date(byAdding: .day, value: -1, to: before), last >= since {
            return since.formatted(.dateTime.month(.abbreviated).day()) + " – "
                + last.formatted(date: .abbreviated, time: .omitted)
        }
        return dates.map { describe($0.value).label }.joined(separator: ", ")
    }

    static func match(_ match: SearchQueryEdit.Match) -> String {
        switch match {
        case .any: return String(localized: "Any word", comment: "Filter bar match mode: any of the words can match, chats with more of them rank higher.")
        case .all: return String(localized: "All words", comment: "Filter bar match mode: every word must appear somewhere in the chat.")
        case .exact: return String(localized: "Exact phrase", comment: "Search options: label of the field for words that must appear together in this order.")
        }
    }

    static func matchHint(_ match: SearchQueryEdit.Match) -> String {
        switch match {
        case .any: return String(localized: "More of your words rank higher", comment: "Filter bar: explanation under Any word in the match menu.")
        case .all: return String(localized: "Every word must appear", comment: "Filter bar: explanation under All words in the match menu.")
        case .exact: return String(localized: "These words in this order", comment: "Search options: placeholder of the Exact phrase field.")
        }
    }
}

/// One menu of the filter bar: a capsule showing the current choice, filled while it narrows
/// the search, with an x that resets it.
private struct FilterPill<Items: View>: View {
    let symbol: String
    var prefix: String? = nil
    let value: String
    let isOn: Bool
    let help: String
    var clear: (() -> Void)? = nil
    @ViewBuilder let items: () -> Items

    var body: some View {
        HStack(spacing: 4) {
            Menu { items() } label: {
                HStack(spacing: 4) {
                    Image(systemName: symbol)
                        .font(.system(size: 10, weight: .semibold))
                    if let prefix {
                        Text(verbatim: prefix).opacity(0.65)
                    }
                    Text(verbatim: value).lineLimit(1)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 7, weight: .bold))
                        .opacity(0.6)
                }
                .font(.system(size: 12))
                .foregroundStyle(isOn ? Color.accentColor : Color.primary)
                .contentShape(Rectangle())
                // One control for VoiceOver, read as "In Everything", instead of the icon,
                // words and arrow as four separate menu buttons.
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(verbatim: prefix.map { "\($0) \(value)" } ?? value))
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .fixedSize()
            // On the menu only: a help on the whole pill would also cover the x and
            // replace its "Remove this filter".
            .help(help)
            if isOn, let clear {
                Button(action: clear) {
                    Image(systemName: "xmark")
                        .font(.system(size: 7, weight: .bold))
                        .frame(width: 14, height: 14)
                        .background(Circle().fill(Color.accentColor.opacity(0.2)))
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(Color.accentColor)
                .help(String(localized: "Remove this filter", comment: "Tooltip of the x on a filter chip under the search field."))
                .accessibilityLabel(Text("Remove \(value)", comment: "Accessibility label of the x on a filter chip, e.g. Remove Older than 2 months."))
            }
        }
        .padding(.leading, 9)
        .padding(.trailing, isOn && clear != nil ? 4 : 9)
        .padding(.vertical, 3)
        .background(Capsule().fill(isOn ? Color.accentColor.opacity(0.12) : Color.primary.opacity(0.05)))
        .overlay(Capsule().stroke(isOn ? Color.accentColor.opacity(0.35) : Color.primary.opacity(0.1)))
    }
}

/// Compact, dismissible progress strip at the top of the session list pane while
/// an initial or bulk full-text search index build is running. Observes only
/// `SearchIndexingStatusModel` so progress ticks never invalidate the session table.
private struct SearchIndexingBannerContainer: View {
    @ObservedObject var status: SearchIndexingStatusModel
    @State private var dismissedForCurrentRun = false

    var body: some View {
        Group {
            if status.progress.isBulkOrInitial, !dismissedForCurrentRun {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 6) {
                        ProgressView()
                            .controlSize(.mini)
                        Text("Indexing for search…",
                             comment: "Banner title while building the full-text search index in the background.")
                            .font(.system(size: 12, weight: .medium))
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        if let countText = SearchIndexingDisplayPolicy.bannerCountText(for: status.progress) {
                            Text(verbatim: countText)
                                .font(.system(size: 11))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        Button {
                            dismissedForCurrentRun = true
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundStyle(.secondary)
                                .frame(width: 16, height: 16)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help(String(localized: "Hide banner (indexing continues in the footer)",
                                     comment: "Tooltip for dismissing the search indexing progress banner."))
                        .accessibilityLabel(Text("Hide indexing banner",
                                                 comment: "Accessibility label for dismissing the search indexing progress banner."))
                    }
                    if status.progress.workTotal > 0 {
                        ProgressView(
                            value: Double(min(status.progress.workProcessed, status.progress.workTotal)),
                            total: Double(max(status.progress.workTotal, 1))
                        )
                        .progressViewStyle(.linear)
                        .controlSize(.mini)
                    }
                    Text("You can browse now. Search results become complete as indexing finishes.",
                         comment: "Banner explanation while building the full-text search index in the background.")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, LayoutTokens.sm)
                .padding(.vertical, 8)
                .background(Color.accentColor.opacity(0.06))
                .overlay(alignment: .bottom) {
                    Color(nsColor: .separatorColor).frame(height: 1)
                }
            }
        }
        .onChange(of: status.progress.isBulkOrInitial) { _, isBulk in
            if !isBulk {
                dismissedForCurrentRun = false
            }
        }
    }
}

/// Thin wrapper around `CockpitFooterView` that observes `SearchIndexingStatusModel`
/// independently so background search-indexing ticks update only the footer strip.
private struct UnifiedCockpitFooterHost: View {
    @ObservedObject var searchIndexingStatus: SearchIndexingStatusModel
    let baseIsBusy: Bool
    let baseStatusText: String
    let quotas: [QuotaData]
    let visibleCount: Int
    let totalCount: Int
    let isFiltered: Bool
    let hasSearchQuery: Bool
    let unindexedSearchCount: Int
    let updatingSearchCount: Int
    let skippedSearchCount: Int
    let showFavoritesOnly: Bool
    let clearFilters: (() -> Void)?

    private var effectiveIsBusy: Bool {
        baseIsBusy || searchIndexingStatus.showInFooter
    }

    private var effectiveStatusText: String {
        if !baseStatusText.isEmpty { return baseStatusText }
        if searchIndexingStatus.showInFooter {
            return SearchIndexingDisplayPolicy.footerStatusText(for: searchIndexingStatus.progress)
        }
        return ""
    }

    /// "3,775 sessions" when nothing is filtered; "3,625 of 3,775 shown" when
    /// something is. The bare fraction said neither which number was which nor
    /// that a filter was responsible.
    private var sessionCountText: String {
        guard isFiltered else {
            return String(localized: "\(totalCount) sessions", comment: "Footer count of sessions when nothing is filtered.")
        }
        let countText = String(localized: "\(visibleCount) of \(totalCount) shown",
                               comment: "Footer count of visible sessions out of the total while a filter is active.")
        if hasSearchQuery {
            // Say what search could not read from the index, so a miss is never silent.
            var notes: [String] = []
            if unindexedSearchCount > 0 {
                if searchIndexingStatus.progress.isIndexing {
                    notes.append(String(localized: "\(unindexedSearchCount) still indexing",
                                        comment: "Footer: sessions currently being added to the search index."))
                } else {
                    notes.append(String(localized: "\(unindexedSearchCount) not fully indexed yet",
                                        comment: "Footer: sessions not yet in the search index."))
                }
            }
            if updatingSearchCount > 0 {
                notes.append(String(localized: "\(updatingSearchCount) updating",
                                    comment: "Footer: sessions changed since they were indexed; their newest text is read directly."))
            }
            if skippedSearchCount > 0 {
                notes.append(String(localized: "\(skippedSearchCount) with parts too large to index",
                                    comment: "Footer: sessions holding single events too large for search to read."))
            }
            if !notes.isEmpty { return ([countText] + notes).joined(separator: " | ") }
        }
        if showFavoritesOnly {
            return String(localized: "\(countText) | Saved only", comment: "Footer session count while the saved-only filter is enabled.")
        }
        return countText
    }

    var body: some View {
        CockpitFooterView(
            isBusy: effectiveIsBusy,
            statusText: effectiveStatusText,
            quotas: quotas,
            sessionCountText: sessionCountText,
            clearFilters: clearFilters
        )
    }
}

/// Under the search field while a search is typed: which part of the chats to search (with how
/// many chats match in each), when they were last active, how closely the words must match, and
/// the project. Each menu writes its filter into the search field, so the field always says what
/// is searched. Folder and side-chat filters show as chips after the menus.
private struct SearchFilterBar: View {
    @ObservedObject var search: SearchCoordinator
    @ObservedObject var searchIndexingStatus: SearchIndexingStatusModel
    let query: String
    let hasRows: Bool
    let recentProjects: () -> [String]
    let setQuery: (String) -> Void
    let openOptions: () -> Void
    let openSettings: () -> Void
    @State private var projects: [String] = []

    var body: some View {
        let tokens = SearchFilterToken.all(in: query)
        VStack(alignment: .leading, spacing: LayoutTokens.xs) {
            HStack(spacing: LayoutTokens.xs) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        if search.isRanked { inPill }
                        whenPill(tokens)
                        matchPill
                        projectPill(tokens)
                        morePill(tokens)
                        ForEach(tokens.filter { Self.isChip($0.value) }) { token in chip(token) }
                    }
                    .padding(.vertical, 1)
                }
                if search.unindexedCount > 0 {
                    if searchIndexingStatus.progress.isIndexing {
                        Button(action: openSettings) {
                            HStack(spacing: 4) {
                                ProgressView()
                                    .controlSize(.mini)
                                Text(String(localized: "Indexing (\(search.unindexedCount) left)",
                                            comment: "Search scope bar: sessions currently being indexed in the background. Opens Settings, Search."))
                                    .font(.system(size: 11))
                                    .monospacedDigit()
                            }
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                        .fixedSize()
                        .help(String(localized: "SessionRecall is indexing these sessions in the background. Search finds them only by their first part until finished. Open Settings to see index coverage.",
                                     comment: "Tooltip for the active indexing count in the search scope bar."))
                    } else {
                        Button(action: openSettings) {
                            Label(String(localized: "\(search.unindexedCount) not indexed yet",
                                         comment: "Search scope bar: sessions search cannot fully read yet. Opens Settings, Search."),
                                  systemImage: "info.circle")
                                .font(.system(size: 11))
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                        .fixedSize()
                        .help(String(localized: "Search finds these sessions only by their first part until they are indexed. Open Settings to see index coverage.",
                                     comment: "Tooltip for the not-indexed count in the search scope bar."))
                    }
                }
            }
            if let field = search.field, search.isRanked, !hasRows, !search.isRunning {
                HStack(spacing: LayoutTokens.sm) {
                    Text(String(localized: "No chat matches “\(query)” in \(field.label).",
                                comment: "Search scope bar: nothing matches in the chosen part of the chats, e.g. in Title."))
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                    if search.matchCount > 0 {
                        Button(String(localized: "Search Everything (\(search.matchCount))",
                                      comment: "Button: search every part of the chats instead; the number is how many chats match there.")) {
                            search.field = nil
                        }
                        .controlSize(.small)
                    }
                }
            }
        }
        .padding(.horizontal, LayoutTokens.sm)
        .padding(.vertical, LayoutTokens.xs)
        .onAppear { projects = recentProjects() }
    }

    private static func isChip(_ value: SearchFilterToken.Value) -> Bool {
        switch value {
        case .folder, .sideChats: return true
        default: return false
        }
    }

    /// A menu item with a check mark when chosen.
    private func choice(_ label: String, isOn: Bool, _ action: @escaping () -> Void) -> some View {
        Toggle(isOn: Binding(get: { isOn }, set: { _ in action() })) { Text(verbatim: label) }
    }

    private var everything: String {
        String(localized: "Everything", comment: "Option in the Search in menu: search titles, prompts, replies, tool calls and tool output together.")
    }

    private var inPill: some View {
        let field = search.field
        return FilterPill(symbol: "text.magnifyingglass",
                          prefix: String(localized: "In", comment: "Filter bar: shown before the part of the chats searched, as in In My prompts."),
                          value: field?.label ?? everything,
                          isOn: field != nil,
                          help: field.map { String(localized: "Search only in \($0.label)", comment: "Tooltip for a search scope button, e.g. Search only in Tool output.") }
                              ?? String(localized: "Search every part of the chats", comment: "Tooltip for the Everything search scope button."),
                          clear: { search.field = nil }) {
            choice(everything + "  " + search.matchCount.formatted(), isOn: field == nil) { search.field = nil }
            Divider()
            ForEach(SearchPreferences.fields) { option in
                choice(option.label + "  " + (search.fieldCounts[option] ?? 0).formatted(), isOn: field == option) {
                    search.field = option
                }
            }
        }
    }

    private func whenPill(_ tokens: [SearchFilterToken]) -> some View {
        let hasDate = tokens.contains { SearchQueryEdit.isDate($0.value) }
        let preset = SearchQueryEdit.datePreset(of: query)
        return FilterPill(symbol: "calendar",
                          value: SearchFilterLabel.dates(tokens, query: query),
                          isOn: hasDate,
                          help: String(localized: "When the chat was last active", comment: "Filter bar: tooltip of the date menu."),
                          clear: { setQuery(SearchQueryEdit.settingDate(nil, in: query)) }) {
            choice(SearchFilterLabel.anyTime, isOn: !hasDate) { setQuery(SearchQueryEdit.settingDate(nil, in: query)) }
            Divider()
            ForEach(SearchQueryForm.datePresets.filter { $0.when == .inLast }) { option in
                choice(SearchFilterLabel.presetName(option), isOn: preset == option) { setQuery(SearchQueryEdit.settingDate(option, in: query)) }
            }
            Divider()
            ForEach(SearchQueryForm.datePresets.filter { $0.when == .olderThan }) { option in
                choice(SearchFilterLabel.presetName(option), isOn: preset == option) { setQuery(SearchQueryEdit.settingDate(option, in: query)) }
            }
            Divider()
            Button(action: openOptions) {
                Text("Between two dates…", comment: "Filter bar date menu: opens Search options to choose a first and last day.")
            }
        }
    }

    private var matchPill: some View {
        let match = SearchQueryEdit.match(of: query)
        let hasWords = !SearchQueryEdit.words(in: query).isEmpty
        return FilterPill(symbol: "textformat.abc",
                          value: SearchFilterLabel.match(match),
                          isOn: match != .any,
                          help: String(localized: "How closely your words must match", comment: "Filter bar: tooltip of the match menu (any word, all words, exact phrase)."),
                          clear: { setQuery(SearchQueryEdit.setting(.any, in: query)) }) {
            ForEach(SearchQueryEdit.Match.allCases) { option in
                Toggle(isOn: Binding(get: { match == option }, set: { _ in setQuery(SearchQueryEdit.setting(option, in: query)) })) {
                    Text(verbatim: SearchFilterLabel.match(option))
                    Text(verbatim: SearchFilterLabel.matchHint(option))
                }
            }
        }
        .disabled(!hasWords)
    }

    private func projectPill(_ tokens: [SearchFilterToken]) -> some View {
        let current = tokens.compactMap { token -> String? in
            if case .project(let name) = token.value { return name }
            return nil
        }.last
        let listed = projects.contains { $0.caseInsensitiveCompare(current ?? "") == .orderedSame }
        return FilterPill(symbol: "square.stack.3d.up",
                          value: current ?? String(localized: "All projects", comment: "Filter bar: the project menu when no project is chosen."),
                          isOn: current != nil,
                          help: String(localized: "Show chats from one project", comment: "Filter bar: tooltip of the project menu."),
                          clear: { setQuery(SearchQueryEdit.settingProject(nil, in: query)) }) {
            choice(String(localized: "All projects", comment: "Filter bar: the project menu when no project is chosen."), isOn: current == nil) {
                setQuery(SearchQueryEdit.settingProject(nil, in: query))
            }
            if let current, !listed {
                choice(current, isOn: true) {}
            }
            if !projects.isEmpty { Divider() }
            ForEach(projects, id: \.self) { name in
                choice(name, isOn: current?.caseInsensitiveCompare(name) == .orderedSame) {
                    setQuery(SearchQueryEdit.settingProject(name, in: query))
                }
            }
        }
    }

    private func morePill(_ tokens: [SearchFilterToken]) -> some View {
        let side = tokens.contains { $0.value == .sideChats }
        return FilterPill(symbol: "ellipsis.circle",
                          value: String(localized: "More filters", comment: "Filter bar: menu with the folder filter, side chats and Search options."),
                          isOn: false,
                          help: String(localized: "Folder, side chats and every search option", comment: "Filter bar: tooltip of the More filters menu.")) {
            Button(action: openOptions) {
                Text("Folder…", comment: "Filter bar More filters menu: opens Search options to type part of the chat's working folder.")
            }
            Toggle(isOn: Binding(get: { side }, set: { setQuery(SearchQueryEdit.settingSideChats($0, in: query)) })) {
                Text("Side chats only", comment: "Search options: checkbox that limits the search to side chats.")
            }
            Divider()
            Button(action: openOptions) {
                Text("Search Options…", comment: "Search menu command: open the Search options form (words, dates, project, folder) under the session search field.")
            }
        }
    }

    private func chip(_ token: SearchFilterToken) -> some View {
        let (symbol, label) = SearchFilterLabel.describe(token.value)
        return HStack(spacing: 5) {
            Button(action: openOptions) {
                HStack(spacing: 4) {
                    Image(systemName: symbol).font(.system(size: 10, weight: .semibold))
                    Text(verbatim: label).lineLimit(1)
                }
            }
            .buttonStyle(.plain)
            Button { setQuery(SearchFilterToken.removing(token, from: query)) } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 7, weight: .bold))
                    .frame(width: 14, height: 14)
                    .background(Circle().fill(Color.accentColor.opacity(0.2)))
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .help(String(localized: "Remove this filter", comment: "Tooltip of the x on a filter chip under the search field."))
            .accessibilityLabel(Text("Remove \(label)", comment: "Accessibility label of the x on a filter chip, e.g. Remove Older than 2 months."))
        }
        .font(.system(size: 12))
        .foregroundStyle(Color.accentColor)
        .padding(.leading, 9)
        .padding(.trailing, 4)
        .padding(.vertical, 3)
        .background(Capsule().fill(Color.accentColor.opacity(0.12)))
        .overlay(Capsule().stroke(Color.accentColor.opacity(0.35)))
    }
}

/// One archive control instead of an archive segment on every source pill.
///
/// Deliberately NOT a single archived-only Boolean: each item keeps its own
/// source-scoped meaning — narrow that source to archived Desktop sessions,
/// leaving every other agent visible — exactly as the pill segments did. Turning
/// one on also turns its source on, because narrowing a hidden source to its
/// archive would otherwise show nothing and look broken.
struct ArchivedScopeActions: View {
    @ObservedObject var unified: UnifiedSessionIndexer

    var body: some View {
                if unified.isAgentEnabled(.codex) {
                    Toggle("Codex archived only", isOn: Binding(
                        get: { unified.showArchivedCodexDesktopOnly },
                        set: { on in
                            if on, !unified.includeCodex { unified.includeCodex = true }
                            unified.showArchivedCodexDesktopOnly = on
                        }))
                }
                if unified.isAgentEnabled(.claude) {
                    Toggle("Claude archived only", isOn: Binding(
                        get: { unified.showArchivedClaudeDesktopOnly },
                        set: { on in
                            if on, !unified.includeClaude { unified.includeClaude = true }
                            unified.showArchivedClaudeDesktopOnly = on
                        }))
                }
    }
}

private struct ArchivedScopeChip: View {
    @ObservedObject var unified: UnifiedSessionIndexer
    let codexEnabled: Bool
    let claudeEnabled: Bool
    private var activeCount: Int {
        (codexEnabled && unified.showArchivedCodexDesktopOnly ? 1 : 0)
            + (claudeEnabled && unified.showArchivedClaudeDesktopOnly ? 1 : 0)
    }

    private var archiveScopeDescription: String {
        var labels: [String] = []
        if codexEnabled && unified.showArchivedCodexDesktopOnly {
            labels.append(String(localized: "Codex archived only"))
        }
        if claudeEnabled && unified.showArchivedClaudeDesktopOnly {
            labels.append(String(localized: "Claude archived only"))
        }
        return labels.isEmpty ? String(localized: "Off") : labels.joined(separator: " · ")
    }

    var body: some View {
        if codexEnabled || claudeEnabled {
            Menu {
                ArchivedScopeActions(unified: unified)
            } label: {
                Image(systemName: activeCount > 0 ? "archivebox.fill" : "archivebox")
                    .font(.system(size: 12, weight: .semibold))
                    .frame(minWidth: 20, minHeight: 20)
                .foregroundStyle(activeCount > 0 ? Color.accentColor : Color.secondary)
                .padding(.horizontal, 7)
                .padding(.vertical, 2)
                .background(Capsule().fill(activeCount > 0 ? Color.accentColor.opacity(0.14) : Color.clear))
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Narrow a source to its archived Desktop sessions; other agents stay visible")
            .accessibilityLabel(Text("Archived"))
            .accessibilityValue(Text(archiveScopeDescription))
        }
    }
}

struct SessionScope {
    struct Recovery: Identifiable {
        let label: String
        let actionTitle: String
        var id: String { actionTitle }
        let apply: () -> Void
    }

    var hiddenRoots: Set<String> = []
    private(set) var recoveries: [Recovery] = []
    var isEmpty: Bool { hiddenRoots.isEmpty && recoveries.isEmpty }

    mutating func add(_ label: String, _ action: String, apply: @escaping () -> Void) {
        recoveries.append(.init(label: label, actionTitle: action, apply: apply))
    }

    var summary: String {
        var labels = recoveries.map(\.label)
        if !hiddenRoots.isEmpty { labels.append(String(localized: "Hidden projects: \(hiddenRoots.count)")) }
        return labels.joined(separator: " · ")
    }
}

private struct SessionScopeMenu: View {
    let scope: SessionScope

    var body: some View {
        if !scope.isEmpty {
            Menu {
                ForEach(scope.recoveries) { recovery in
                    Button(recovery.actionTitle, action: recovery.apply)
                }
                if !scope.hiddenRoots.isEmpty {
                    Section("Hidden projects") { UnhideProjectItems(roots: scope.hiddenRoots) }
                }
            } label: {
                HStack(spacing: LayoutTokens.xs) {
                    Image(systemName: "line.3.horizontal.decrease.circle.fill")
                    Text(scope.summary)
                        .lineLimit(1)
                    Image(systemName: "chevron.down")
                        .font(.caption2.weight(.semibold))
                }
                .font(.caption)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .help(Text(scope.summary))
            .accessibilityLabel(Text(scope.summary))
        }
    }
}

private struct SessionSearchFeedback: View {
    @ObservedObject var search: SearchCoordinator
    let hasQuery: Bool
    let scope: SessionScope
    let checkRemaining: () -> Void

    @ViewBuilder
    var body: some View {
        if hasQuery {
            if let error = search.queryError {
                HStack(spacing: 4) {
                    Text("Search error:")
                        .fontWeight(.semibold)
                    Text(error)
                }
                .font(.caption2)
                .foregroundStyle(.red)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)
                .help(error)
                SessionScopeMenu(scope: scope)
            } else {
                let found = search.results.count
                let remaining = max(0, search.eligibleCount - search.completeCount - search.incompleteCount)
                HStack(spacing: LayoutTokens.sm) {
                    searchStatus(found: found, remaining: remaining)
                        .lineLimit(1)
                        .layoutPriority(1)
                    Spacer(minLength: 0)
                    if !search.isRunning && remaining > 0 {
                        Button(action: checkRemaining) {
                            if search.wasCanceled && search.completeCount + search.incompleteCount > 0 {
                                Text("Check sessions again")
                            } else {
                                Text("Check remaining sessions")
                            }
                        }
                            .help("Check remaining sessions (Return)")
                            .controlSize(.small)
                    }
                    searchCoverageMenu
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                SessionScopeMenu(scope: scope)
            }
        } else {
            SessionScopeMenu(scope: scope)
        }
    }

    @ViewBuilder
    private func searchStatus(found: Int, remaining: Int) -> some View {
        if search.isRunning && found == 0 {
            Text("Searching…")
        } else if search.wasCanceled {
            Text("\(found) found so far · Search cancelled")
        } else if remaining > 0 || search.isRunning || search.unresolvedCount > 0 {
            Text("\(found) found so far")
        } else {
            Text("\(found) matching sessions")
        }
    }

    private var searchCoverageMenu: some View {
        Menu {
            Text("Eligible: \(search.eligibleCount)")
            Text("Verified matches: \(search.verifiedKeys.count)")
            Text("Provisional matches: \(max(0, search.results.count - search.verifiedKeys.count))")
            Text("Unresolved: \(search.unresolvedCount)")
            Text("Fully checked: \(search.completeCount)")
            Text("Partially checked: \(search.incompleteCount)")
        } label: {
            Image(systemName: "info.circle")
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Search coverage")
        .accessibilityLabel(Text("Search coverage"))
    }

}

private struct UnifiedSearchFiltersView: View {
    @ObservedObject var unified: UnifiedSessionIndexer
    @ObservedObject var search: SearchCoordinator
    @ObservedObject var focus: WindowFocusCoordinator
    @ObservedObject var searchState: UnifiedSearchState
    let runSearch: (Bool) -> Void
    var onMoveSelection: (Int) -> Void = { _ in }
    var hasOpenableSelection: () -> Bool = { false }
    var onOpenSelected: () -> Bool = { false }
    @Binding var searchDebouncer: DispatchWorkItem?
    // The pi/kimi/grok enablement flags this view used to AND into its two `search.start`
    // calls are gone: the allow-list now comes from `unified.allowedSearchSources()`, which
    // applies enablement to every registered source (SPEC §8.5). `unified` is observed, and its
    // per-source enablement is `@Published`, so those changes still redraw this view.
    @AppStorage(PreferencesKey.Agents.codexEnabled) private var codexAgentEnabled: Bool = true
    @AppStorage(PreferencesKey.Agents.claudeEnabled) private var claudeAgentEnabled: Bool = true
    @FocusState private var searchFocus: SearchFocusTarget?
    @State private var focusRequestToken: Int = 0
    /// Bumped when the field's text is replaced from outside it; see ToolbarSearchTextField.
    @State private var fieldReplaceToken: Int = 0
    /// Search options is open. Kept here, so opening it does not redraw the whole window.
    @State private var showSearchOptions = false
    /// Recent project names for the Project menu, worked out when Search options opens.
    @State private var optionProjects: [String] = []
    /// What the field shows. Letters stay here until typing pauses, so a keystroke redraws
    /// this view only; the list, the transcript and the search see the text when it is handed on.
    @State private var fieldText: String = ""
    private enum SearchFocusTarget: Hashable { case field, clear }

    /// How long typing must pause before the list, the transcript and the search update.
    static let typingPause: TimeInterval = 0.5

    private var shortcutHint: some View {
        Text("⌥⌘F")
            .font(.system(size: 11, weight: .semibold, design: .monospaced))
            .foregroundStyle(.secondary)
            .accessibilityHidden(true)
    }

    @ViewBuilder
    private var scopeChips: some View {
        searchOptionsButton

        SearchScopeChip(isOn: $unified.showFavoritesOnly,
                        symbol: "star",
                        title: "Saved",
                        help: "Show only saved sessions")

        ArchivedScopeChip(unified: unified,
                          codexEnabled: codexAgentEnabled,
                          claudeEnabled: claudeAgentEnabled)
    }

    private var searchOptionsButton: some View {
        // Named and tinted so it reads as the way into filters next to the grey Saved and
        // Archived glyphs; solid while the field holds a filter (a date, repo:, path: or #side).
        // Falls back to the tinted icon when the search row is too narrow for the word.
        let isOn = !SearchFilterToken.all(in: fieldText).isEmpty
        return Button { toggleSearchOptions() } label: {
            ViewThatFits(in: .horizontal) {
                searchOptionsLabel(isOn: isOn, showsTitle: true)
                searchOptionsLabel(isOn: isOn, showsTitle: false)
            }
        }
        .buttonStyle(.plain)
        .help(String(localized: "Search options: words, dates, project and folder (⌥⌘O)",
                     comment: "Tooltip for the button in the session search field that opens the Search options form."))
        .accessibilityLabel(Text("Filters"))
        .popover(isPresented: $showSearchOptions, arrowEdge: .bottom) {
            SearchOptionsView(form: SearchQueryForm(query: fieldText),
                              field: search.field,
                              projects: optionProjects,
                              apply: { query, field in applySearchOptions(query: query, field: field) },
                              cancel: { showSearchOptions = false })
        }
        .onReceive(NotificationCenter.default.publisher(for: .openSearchOptionsFromMenu)) { _ in
            if !showSearchOptions { toggleSearchOptions() }
        }
    }

    private func searchOptionsLabel(isOn: Bool, showsTitle: Bool) -> some View {
        HStack(spacing: 4) {
            Image(systemName: isOn ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
            if showsTitle {
                Text("Filters").lineLimit(1)
            }
        }
        .font(.system(size: 12, weight: .semibold))
        .foregroundStyle(isOn ? Color.white : Color.accentColor)
        .padding(.horizontal, showsTitle ? 9 : 6)
        .frame(minWidth: 22, minHeight: 22)
        .background(Capsule().fill(isOn ? Color.accentColor : Color.accentColor.opacity(0.16)))
        .overlay(Capsule().stroke(Color.accentColor.opacity(isOn ? 0 : 0.5), lineWidth: 1))
        .contentShape(Capsule())
        .fixedSize()
    }

    /// Opens or closes Search options. The open state lives in this view, so opening the form
    /// redraws the search row only, and the project list is worked out once per opening.
    private func toggleSearchOptions() {
        if !showSearchOptions { optionProjects = RecentProjects.names(unified.allSessions) }
        showSearchOptions.toggle()
    }

    /// Puts the form's query in the field and searches at once, as Return does.
    private func applySearchOptions(query: String, field: TranscriptField?) {
        showSearchOptions = false
        fieldText = query
        fieldReplaceToken &+= 1
        if query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            search.field = field
            clearSearchFromField()
        } else if search.field != field {
            search.field = field // Its onChange hands the text on and starts the search.
        } else {
            startSearchImmediate()
        }
    }

    private var searchHelpText: String {
        String(localized: "Search sessions (⌥⌘F). Type what you remember: any of your words can match, and sessions with more of them, rarer ones or the exact phrase come first. Quotes require a phrase, a trailing * matches the start of a word, and AND, OR and NOT in capitals combine terms. Filters: older:2m, newer:1w, before:2026-10-01, after:2026-10-01, repo:NAME, path:VALUE, #side; the Filters button builds them for you. Return also reads the sessions the index has not reached yet. Escape cancels a running search and keeps its results; press Escape again to clear.",
               comment: "Help for global session search. Describes ranking by any word, the supported query grammar, what Return adds and two-step Escape behavior.")
    }

    var body: some View {
        HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                    .help(searchHelpText)
                    // The scope bar under the toolbar picks the field; search again when it changes.
                    .onChange(of: search.field) { _, _ in startSearchImmediate() }

                // Use an AppKit-backed text field to ensure focus works inside a toolbar
                ToolbarSearchTextField(text: $fieldText,
                                   placeholder: String(localized: "Search sessions",
                                                       comment: "Placeholder in the global session-list search field, distinct from Find in the open transcript."),
                                   isFirstResponder: Binding(get: { searchFocus == .field },
                                                             set: { want in
                                                                 if want { searchFocus = .field }
                                                                 else if searchFocus == .field { searchFocus = nil }
                                                             }),
                                   focusRequestToken: focusRequestToken,
                                   replaceToken: fieldReplaceToken,
                                   onCommit: { forceDeepSearch in
                                       handleReturnFromSearchField(forceDeepSearch: forceDeepSearch)
                                   },
                                   onMoveSelection: { delta in
                                       handleMoveSelectionFromSearchField(delta)
                                   },
                                   onEscape: { handleEscapeFromSearchField() })
                    .frame(minWidth: 64)
                    .help(searchHelpText)

                if fieldText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    ViewThatFits(in: .horizontal) {
                        shortcutHint
                        Color.clear.frame(width: 0, height: 0)
                    }
                    .layoutPriority(1)
                } else {
                    Button(action: {
                        clearSearchFromField()
                        searchFocus = nil
                    }) {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.secondary)
                    }
                    .focused($searchFocus, equals: .clear)
                    .buttonStyle(.plain)
                    .help("Clear search")
                }

                // Saved is a scope on the result set, so it belongs inside the
                // field with the other scoping, not as a separate toolbar glyph.
                Divider().frame(height: 14)

                HStack(spacing: LayoutTokens.xs) { scopeChips }
                    .layoutPriority(2)
        }
        .padding(.horizontal, LayoutTokens.sm)
        .padding(.vertical, LayoutTokens.xs)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(Color(nsColor: .textBackgroundColor))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(searchFocus == .field ? UnifiedSessionsStyle.toolbarFocusRingColor : Color(nsColor: .separatorColor).opacity(0.6),
                        lineWidth: searchFocus == .field ? 2 : 1)
        )
        // No help on the whole box: it replaced the tooltips of the clear, Search options,
        // Saved and Archived buttons inside it. The field and the magnifying glass carry it.
        .frame(maxWidth: .infinity, alignment: .leading)
        .onAppear {
            fieldText = unified.queryDraft
            if searchState.query != unified.queryDraft {
                searchState.query = unified.queryDraft
            }
            if AppWindowRouter.consumePendingSearchFocus() {
                focus.perform(.closeAllSearch)
                focus.perform(.openSessionSearch)
                requestSearchFocus()
            }
        }
        .onChange(of: fieldText) { _, newValue in
            TypingActivity.shared.bump()
            if newValue == unified.queryDraft {
                // Typed back to what is already shown, or set from the query below.
                searchDebouncer?.cancel()
                searchDebouncer = nil
            } else {
                scheduleSearch()
            }
        }
        .onChange(of: unified.queryDraft) { _, newValue in
            // Handed on from the field, or cleared elsewhere (the transcript, a filter).
            if fieldText != newValue { fieldText = newValue }
            if searchState.query != newValue {
                searchState.query = newValue
            }
            if newValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                search.clear()
            }
        }
        .onChange(of: searchState.query) { _, newValue in
            if unified.queryDraft != newValue {
                unified.queryDraft = newValue
            }
        }
        .onChange(of: searchState.fieldReplacementToken) { _, _ in
            // A filter chip changed the query: show it in the field even while editing.
            fieldText = searchState.fieldReplacement
            fieldReplaceToken &+= 1
        }
        .onChange(of: focus.activeFocus) { _, newFocus in
            if newFocus == .sessionSearch {
                requestSearchFocus()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .openSessionsSearchFromMenu)) { _ in
            _ = AppWindowRouter.consumePendingSearchFocus()
            requestSearchFocus()
        }
        .background {
            // Preserve the keyboard shortcut bindings without reserving trailing horizontal space.
            Button(action: {
                focus.perform(.closeAllSearch)
                focus.perform(.openSessionSearch)
                requestSearchFocus()
            }) { EmptyView() }
                .buttonStyle(.plain)
                .keyboardShortcut("f", modifiers: [.command, .option])
                .opacity(0.001)
                .frame(width: 0, height: 0)
                .accessibilityHidden(true)

            Button(action: {
                focus.perform(.closeAllSearch)
                focus.perform(.openSessionSearch)
                requestSearchFocus()
            }) { EmptyView() }
                .buttonStyle(.plain)
                .keyboardShortcut("f", modifiers: [.command, .shift])
                .opacity(0.001)
                .frame(width: 0, height: 0)
                .accessibilityHidden(true)
        }
    }

    private func requestSearchFocus() {
        focusRequestToken &+= 1
        unified.requestInteractiveCatchUpIfNeeded(reason: "search-focus")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            searchFocus = .field
        }
    }

    private func startSearchImmediate() {
        handOnFieldText()
        runSearch(true)
    }

    private func handleMoveSelectionFromSearchField(_ delta: Int) {
        let trimmedField = fieldText.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedApplied = unified.queryDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedField != trimmedApplied {
            handOnFieldText()
            if !trimmedField.isEmpty {
                runSearch(false)
                return
            }
        }
        onMoveSelection(delta)
    }

    private func handleReturnFromSearchField(forceDeepSearch: Bool) {
        let action = SearchFieldKeyboardPolicy.returnAction(
            fieldText: fieldText,
            appliedQuery: unified.queryDraft,
            hasOpenableRow: hasOpenableSelection(),
            forceDeepSearch: forceDeepSearch
        )
        switch action {
        case .openSelected:
            if !onOpenSelected() {
                startSearchImmediate()
            }
        case .runSearch:
            startSearchImmediate()
        }
    }

    /// Waits for typing to pause, then updates the list and transcript and starts the search.
    private func scheduleSearch() {
        searchDebouncer?.cancel()
        let work = DispatchWorkItem {
            handOnFieldText()
            if !unified.queryDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                runSearch(false)
            }
        }
        searchDebouncer = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.typingPause, execute: work)
    }

    private func handOnFieldText() {
        searchDebouncer?.cancel()
        searchDebouncer = nil
        if unified.queryDraft != fieldText { unified.queryDraft = fieldText }
        if searchState.query != fieldText { searchState.query = fieldText }
    }

    private func clearSearchFromField() {
        searchDebouncer?.cancel()
        searchDebouncer = nil
        fieldText = ""
        unified.queryDraft = ""
        unified.query = ""
        unified.recomputeNow()
        search.clear()
    }

    private func handleEscapeFromSearchField() -> Bool {
        searchDebouncer?.cancel()
        searchDebouncer = nil
        if search.isRunning {
            search.cancel()
            return false
        }
        clearSearchFromField()
        return true
    }
}

enum SessionListToolbarLayout {
    static var sideBySideListMinWidth: CGFloat {
        if #available(macOS 26.0, *) { return tahoeListMinWidth }
        return 320
    }

    static let tahoeListMinWidth: CGFloat = 470
}

/// State and actions for the session-list filter controls. A plain value
/// so the row can be built (and measured) without the whole window view.
struct SessionListFilterModel {
    var liveOnly: Binding<Bool>
    var liveFeatureEnabled: Bool
    var hierarchy: Binding<Bool>
    var isHierarchyBrowsing: Bool
    var folding: Binding<SessionGroupFolding>
    var hasGroups: Bool
    /// Codex and Claude, which stay as their own pills in the regular tier.
    var pinnedAgents: [AgentToolbarSpec]
    var otherAgents: [AgentToolbarSpec]
    var isMonochrome: Bool
    var hiddenProjectRoots: Set<String>

    var allAgents: [AgentToolbarSpec] { pinnedAgents + otherAgents }
}

/// How much of the filter cluster stays visible. The row picks the first tier
/// that fits before the divider.
enum SessionFilterTier: CaseIterable {
    /// Live, hierarchy (+ collapse/expand), and a single compact Agents pill
    /// (or the sole agent pill when only one agent is enabled).
    case compact
    /// One Filters menu holding all of the above. Sized so the row still fits
    /// above the narrowest macOS 26 list pane with a project filter active.
    case minimal
}

/// The control row stays one line at every width. Feedback belongs to the
/// header below it, so status and scope never affect the controls' alignment.
struct SessionListHeader: View {
    @ObservedObject var unified: UnifiedSessionIndexer
    let search: SearchCoordinator
    let focus: WindowFocusCoordinator
    let searchState: UnifiedSearchState
    let filters: SessionListFilterModel
    let scope: SessionScope
    let runSearch: (Bool) -> Void
    var onMoveSelection: (Int) -> Void = { _ in }
    var hasOpenableSelection: () -> Bool = { false }
    var onOpenSelected: () -> Bool = { false }

    @State private var searchDebouncer: DispatchWorkItem?

    var body: some View {
        let hasQuery = !unified.queryDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        VStack(alignment: .leading, spacing: LayoutTokens.xs) {
            SessionListToolbarRow(unified: unified, search: search, focus: focus,
                                  searchState: searchState, filters: filters, runSearch: runSearch,
                                  onMoveSelection: onMoveSelection,
                                  hasOpenableSelection: hasOpenableSelection,
                                  onOpenSelected: onOpenSelected,
                                  searchDebouncer: $searchDebouncer)
            if hasQuery || !scope.isEmpty {
                SessionSearchFeedback(search: search, hasQuery: hasQuery, scope: scope) {
                    // Hand on text still waiting for typing to pause, so this searches what is typed.
                    if let pending = searchDebouncer, !pending.isCancelled { pending.perform() }
                    searchDebouncer?.cancel()
                    searchDebouncer = nil
                    runSearch(true)
                }
            }
        }
        .padding(.horizontal, LayoutTokens.sm)
        .padding(.vertical, LayoutTokens.xs)
        .frame(maxWidth: .infinity, alignment: .leading)
        .onDisappear { searchDebouncer?.cancel() }
    }
}

struct SessionListToolbarRow: View {
    @ObservedObject var unified: UnifiedSessionIndexer
    let search: SearchCoordinator
    let focus: WindowFocusCoordinator
    let searchState: UnifiedSearchState
    let filters: SessionListFilterModel
    let runSearch: (Bool) -> Void
    var onMoveSelection: (Int) -> Void = { _ in }
    var hasOpenableSelection: () -> Bool = { false }
    var onOpenSelected: () -> Bool = { false }
    @Binding var searchDebouncer: DispatchWorkItem?

    var body: some View {
        HStack(spacing: LayoutTokens.sm) {
            ViewThatFits(in: .horizontal) {
                SessionFilterCluster(model: filters, tier: .compact)
                SessionFilterCluster(model: filters, tier: .minimal)
            }
            .controlSize(.small)
            .tint(UnifiedSessionsStyle.selectionAccent)
            .layoutPriority(1)

            UnifiedSearchFiltersView(unified: unified, search: search, focus: focus,
                                     searchState: searchState, runSearch: runSearch,
                                     onMoveSelection: onMoveSelection,
                                     hasOpenableSelection: hasOpenableSelection,
                                     onOpenSelected: onOpenSelected,
                                     searchDebouncer: $searchDebouncer)

        }
        // ViewThatFits may keep every tier alive, so no shortcut lives inside a
        // tier; they are registered exactly once here.
        .background { shortcuts }
    }

    @ViewBuilder
    private var shortcuts: some View {
        HiddenShortcutButton(key: "h", modifiers: [.command, .shift]) { filters.hierarchy.wrappedValue.toggle() }
        ForEach(filters.allAgents) { spec in
            if let key = spec.shortcut {
                HiddenShortcutButton(key: key, modifiers: .command) { spec.isOn.wrappedValue.toggle() }
            }
        }
    }
}

private struct HiddenShortcutButton: View {
    let key: KeyEquivalent
    let modifiers: EventModifiers
    let action: () -> Void

    var body: some View {
        Button("", action: action)
            .keyboardShortcut(key, modifiers: modifiers)
            .opacity(0)
            .frame(width: 0, height: 0)
            .accessibilityHidden(true)
    }
}

/// One tier of the macOS 26 filter cluster. Holds no keyboard shortcuts.
private struct SessionGroupFoldingPicker: View {
    @Binding var selection: SessionGroupFolding

    var body: some View {
        Picker("Group folding", selection: $selection) {
            Text("Standard").tag(SessionGroupFolding.standard)
            Text("Collapse All").tag(SessionGroupFolding.collapsed)
            Text("Expand All").tag(SessionGroupFolding.expanded)
        }
    }
}

private struct SessionGroupFoldingMenu: View {
    @Binding var selection: SessionGroupFolding

    var body: some View {
        Menu {
            SessionGroupFoldingPicker(selection: $selection).labelsHidden()
        } label: {
            Image(systemName: symbol)
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .help("Group folding")
        .accessibilityLabel(Text("Group folding"))
        .accessibilityValue(Text(mode))
    }

    private var symbol: String {
        switch selection {
        case .standard: "list.bullet.indent"
        case .collapsed: "arrow.down.right.and.arrow.up.left"
        case .expanded: "arrow.up.left.and.arrow.down.right"
        }
    }

    private var mode: LocalizedStringKey {
        switch selection {
        case .standard: "Standard"
        case .collapsed: "Collapse All"
        case .expanded: "Expand All"
        }
    }
}

private struct SessionFilterCluster: View {
    let model: SessionListFilterModel
    let tier: SessionFilterTier

    var body: some View {
        HStack(spacing: LayoutTokens.sm) {
            if tier == .minimal {
                SessionFiltersMenu(model: model)
            } else {
                HStack(spacing: 6) {
                    ActiveSessionsOnlyToggle(isOn: model.liveOnly)
                        .disabled(!model.liveFeatureEnabled)
                        .help(
                            model.liveFeatureEnabled
                                ? "Show only live sessions in the list (Codex, Claude)"
                                : "Enable live session detection (Beta) in Settings → Quota Meter."
                        )

                    Button(action: { model.hierarchy.wrappedValue.toggle() }) {
                        Image(systemName: model.hierarchy.wrappedValue ? "list.bullet.indent" : "list.bullet")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(model.hierarchy.wrappedValue ? Color.accentColor : .secondary)
                    }
                    .buttonStyle(.plain)
                    .help(model.hierarchy.wrappedValue ? "Flat session list (⇧⌘H)" : "Show subagent hierarchy (⇧⌘H)")

                    if model.isHierarchyBrowsing {
                        SessionGroupFoldingMenu(selection: model.folding)
                            .disabled(!model.hasGroups)
                    }
                }

                if model.allAgents.count > 1 {
                    AgentOverflowMenu(specs: model.allAgents, isMonochrome: model.isMonochrome)
                } else if let only = model.allAgents.first {
                    AgentTabToggle(title: only.title, color: only.color,
                                   isMonochrome: model.isMonochrome, isOn: only.isOn)
                        .help("Show or hide \(only.title) sessions in the list")
                }
                UnhideProjectsMenu(roots: model.hiddenProjectRoots)
            }
        }
        .fixedSize()
    }
}

private struct UnhideProjectsMenu: View {
    let roots: Set<String>

    var body: some View {
        if !roots.isEmpty {
            Menu {
                UnhideProjectItems(roots: roots)
            } label: {
                Text("Unhide")
                    .foregroundStyle(.primary)
                    .agentPillSurface()
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .fixedSize()
        }
    }
}

struct UnhideProjectItems: View {
    let roots: Set<String>

    var body: some View {
        let projects = Dictionary(grouping: roots) { URL(fileURLWithPath: $0).lastPathComponent }
        ForEach(projects.keys.sorted { $0.localizedStandardCompare($1) == .orderedAscending }, id: \.self) { name in
            if let paths = projects[name] {
                ForEach(paths.sorted(), id: \.self) { path in
                    let label = paths.count == 1 && !name.isEmpty ? name : path
                    Button("Unhide \(label)") { HiddenProjects.unhide(path) }
                }
            }
        }
    }
}

/// The minimal tier: every session-list filter in one menu, styled like the
/// agent pills. The funnel fills while the live-only filter is on.
private struct SessionFiltersMenu: View {
    let model: SessionListFilterModel

    var body: some View {
        Menu {
            Toggle("Live sessions only", isOn: model.liveOnly)
                .disabled(!model.liveFeatureEnabled)
            Toggle("Show subagent hierarchy (⇧⌘H)", isOn: model.hierarchy)
            if model.isHierarchyBrowsing {
                SessionGroupFoldingPicker(selection: model.folding)
                    .disabled(!model.hasGroups)
            }
            Divider()
            ForEach(model.allAgents) { spec in
                Toggle(isOn: spec.isOn) { Text(spec.title) }
            }
            if !model.hiddenProjectRoots.isEmpty {
                Section("Hidden projects") {
                    UnhideProjectItems(roots: model.hiddenProjectRoots)
                }
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: model.liveOnly.wrappedValue
                      ? "line.3.horizontal.decrease.circle.fill"
                      : "line.3.horizontal.decrease.circle")
                Image(systemName: "chevron.down")
                    .font(.system(size: 9, weight: .semibold))
            }
            .foregroundStyle(.primary)
            .agentPillSurface()
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .help(Text("Filters"))
        .accessibilityLabel(Text("Filters"))
    }
}

private struct ToolbarSearchTextField: NSViewRepresentable {
    @Binding var text: String
    var placeholder: String
    @Binding var isFirstResponder: Bool
    var focusRequestToken: Int
    /// Bumped when the text is replaced from outside the field (Search options, a filter chip),
    /// so the field shows it even while it is being edited.
    var replaceToken: Int = 0
    var onCommit: (Bool) -> Void
    var onMoveSelection: (Int) -> Void = { _ in }
    var onEscape: () -> Bool

    class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: ToolbarSearchTextField
        var didRequestFocus: Bool = false
        var lastFocusRequestToken: Int = 0
        var lastReplaceToken: Int = 0
        init(parent: ToolbarSearchTextField) { self.parent = parent }

        func controlTextDidChange(_ obj: Notification) {
            guard let tf = obj.object as? NSTextField else { return }
            if parent.text != tf.stringValue { parent.text = tf.stringValue }
        }

        func controlTextDidBeginEditing(_ obj: Notification) {
            parent.isFirstResponder = true
        }

        func controlTextDidEndEditing(_ obj: Notification) {
            parent.isFirstResponder = false
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
            if commandSelector == #selector(NSResponder.moveDown(_:)) {
                parent.onMoveSelection(1)
                return true
            }
            if commandSelector == #selector(NSResponder.moveUp(_:)) {
                parent.onMoveSelection(-1)
                return true
            }
            if commandSelector == #selector(NSResponder.insertNewline(_:)) {
                let forceDeepSearch = NSApp.currentEvent?.modifierFlags.contains(.shift) == true
                parent.onCommit(forceDeepSearch)
                return true
            }
            if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
                // Preserve the query on the first Escape while a search is running. When
                // there is no active run, the callback clears the binding and the field
                // editor directly because updateNSView will not overwrite active editing.
                if parent.onEscape() {
                    textView.string = ""
                    if parent.text != "" { parent.text = "" }
                }
                return true
            }
            return false
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    func makeNSView(context: Context) -> NSTextField {
        let tf = NSTextField(string: text)
        tf.placeholderString = placeholder
        tf.isBezeled = false
        tf.isBordered = false
        tf.drawsBackground = false
        tf.focusRingType = .none
        tf.font = NSFont.systemFont(ofSize: 12, weight: .medium)
        tf.delegate = context.coordinator
        tf.lineBreakMode = .byTruncatingTail
        return tf
    }

    func updateNSView(_ tf: NSTextField, context: Context) {
        context.coordinator.parent = self
        // Only push the binding's value into the field when it is NOT being actively
        // edited. While the user types, the NSTextField is authoritative; a lagging
        // SwiftUI binding (`text`) arriving here mid-edit would overwrite the field and
        // erase the characters typed since (the dropped-character bug). Programmatic
        // clears either resign focus (✕ button) or clear the field editor directly
        // (Escape, handled in the coordinator), so they still take effect.
        if replaceToken != context.coordinator.lastReplaceToken {
            // A deliberate replacement, never a lagging keystroke: write it into the
            // field editor too and put the caret at the end.
            context.coordinator.lastReplaceToken = replaceToken
            if let editor = tf.currentEditor() as? NSTextView {
                if editor.string != text {
                    editor.string = text
                    editor.setSelectedRange(NSRange(location: (text as NSString).length, length: 0))
                }
            } else if tf.stringValue != text {
                tf.stringValue = text
            }
        } else if tf.currentEditor() == nil, tf.stringValue != text { tf.stringValue = text }
        if tf.placeholderString != placeholder { tf.placeholderString = placeholder }
        if focusRequestToken != context.coordinator.lastFocusRequestToken {
            context.coordinator.lastFocusRequestToken = focusRequestToken
            context.coordinator.didRequestFocus = false
            requestFocus(tf, coordinator: context.coordinator, selectAll: true)
        } else if isFirstResponder {
            // `NSTextField` becomes first responder via a field editor, so we can't reliably compare
            // against `window.firstResponder`. Instead, request focus once when asked.
            if !context.coordinator.didRequestFocus {
                requestFocus(tf, coordinator: context.coordinator, selectAll: false)
            }
        } else {
            context.coordinator.didRequestFocus = false
        }
    }

    private func requestFocus(_ tf: NSTextField, coordinator: Coordinator, selectAll: Bool) {
        coordinator.didRequestFocus = true
        let applyFocus: () -> Bool = { [weak tf] in
            guard let tf, let window = tf.window else { return false }
            let ok = window.makeFirstResponder(tf)
            if selectAll, let editor = tf.currentEditor() {
                editor.selectAll(nil)
            }
            return ok && tf.currentEditor() != nil
        }
        DispatchQueue.main.async {
            if !applyFocus() {
                // Retry once after app activation / Space switch finishes making the window key.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                    _ = applyFocus()
                }
            }
        }
    }
}

// MARK: - Session Table Scroll Bridge

/// Scrolls the session list's underlying `NSTableView` to keep the selected row visible
/// when selection moves via keyboard navigation while focus stays in the search field.
private struct SessionTableScrollBridge: NSViewRepresentable {
    let targetRowIndex: Int?
    let expectedRowCount: Int
    let scrollToken: Int

    final class Coordinator {
        var lastScrollToken: Int = 0
        weak var cachedTableView: NSTableView?
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        view.isHidden = true
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        guard scrollToken != context.coordinator.lastScrollToken else { return }
        context.coordinator.lastScrollToken = scrollToken
        guard let targetRowIndex, targetRowIndex >= 0 else { return }

        DispatchQueue.main.async { [weak nsView] in
            guard let nsView else { return }
            guard let tableView = resolveTableView(
                from: nsView,
                coordinator: context.coordinator,
                expectedRowCount: expectedRowCount
            ) else {
                return
            }
            guard targetRowIndex < tableView.numberOfRows else { return }
            tableView.scrollRowToVisible(targetRowIndex)
        }
    }

    private func resolveTableView(from anchor: NSView, coordinator: Coordinator, expectedRowCount: Int) -> NSTableView? {
        if let cached = coordinator.cachedTableView, cached.window != nil {
            return cached
        }
        var current: NSView? = anchor.superview
        for _ in 0..<8 {
            guard let container = current else { break }
            if let found = findSessionTableView(in: container, expectedRowCount: expectedRowCount) {
                coordinator.cachedTableView = found
                return found
            }
            if container is NSSplitView { break }
            current = container.superview
        }
        return nil
    }

    private func findSessionTableView(in root: NSView, expectedRowCount: Int) -> NSTableView? {
        var queue: [NSView] = [root]
        var fallback: NSTableView?
        while !queue.isEmpty {
            let node = queue.removeFirst()
            if let tv = node as? NSTableView, !(tv is BlockTableView) {
                if tv.numberOfRows == expectedRowCount {
                    return tv
                }
                if fallback == nil { fallback = tv }
            }
            queue.append(contentsOf: node.subviews)
        }
        return fallback
    }
}

/// Tells the session list when one of its column headers is being dragged, and asks for one
/// redraw after the drag if an update was held back.
final class SessionTableHeaderDragGate: ObservableObject {
    weak var tableView: NSTableView?
    @Published private(set) var releaseCount = 0
    private var isWaitingForDragEnd = false

    var isDragging: Bool {
        (tableView?.headerView?.draggedColumn ?? -1) >= 0
    }

    /// Returns true when the update must wait for the current header drag to end.
    func holdUpdateIfDragging() -> Bool {
        guard isDragging else { return false }
        waitForDragEnd()
        return true
    }

    private func waitForDragEnd() {
        guard !isWaitingForDragEnd else { return }
        isWaitingForDragEnd = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
            guard let self else { return }
            self.isWaitingForDragEnd = false
            if self.isDragging {
                self.waitForDragEnd()
            } else {
                self.releaseCount += 1
            }
        }
    }
}

/// Keeps the session `Table` from updating while a column header is dragged.
///
/// During the drag AppKit moves that column's cells out of their rows, and SwiftUI only learns
/// the new column order at the drop. An update before the drop makes SwiftUI restore the old
/// order, which leaves cells outside their rows. The next column layout then raises
/// `NSGenericException` ("no common ancestor") and ends the app.
struct SessionTableHeaderDragHold<Content: View>: View {
    private final class Snapshot {
        let content: Content
        init(_ content: Content) { self.content = content }
    }

    private final class LastShown {
        var snapshot: Snapshot?
    }

    /// Takes only a reference, so SwiftUI skips it, and the table inside, while it gets the same one.
    /// `.equatable()` did not do this reliably: SwiftUI never called `==` for the table's type.
    private struct SnapshotView: View {
        let snapshot: Snapshot
        var body: some View { snapshot.content }
    }

    private let gate: SessionTableHeaderDragGate
    private let latest: Snapshot
    @State private var lastShown = LastShown()

    // Build the content here so its state reads belong to the parent view. Reads made in a
    // child's body would update the table without going through this view.
    init(gate: SessionTableHeaderDragGate, @ViewBuilder content: () -> Content) {
        self.gate = gate
        self.latest = Snapshot(content())
    }

    var body: some View {
        SnapshotView(snapshot: snapshotToShow())
    }

    private func snapshotToShow() -> Snapshot {
        if let shown = lastShown.snapshot, gate.holdUpdateIfDragging() {
            return shown
        }
        lastShown.snapshot = latest
        return latest
    }
}

/// Bridges the SwiftUI `Table`'s backing `NSTableView` so the rightmost visible column
/// stays anchored to the trailing edge of the list pane while `Session` expands and
/// shrinks with window/pane resizes, and non-flex column widths persist across sorts,
/// resizes, visibility toggles, and relaunches.
struct SessionTableColumnBridge: NSViewRepresentable {
    let columnVisibility: ColumnVisibilityStore
    let modifiedDisplay: SessionIndexer.ModifiedDisplay
    let tableIdentity: String
    var headerDragGate: SessionTableHeaderDragGate? = nil

    final class AnchorView: NSView {
        var onAttach: (() -> Void)?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard window != nil else { return }
            DispatchQueue.main.async { [weak self] in
                self?.onAttach?()
            }
        }
    }

    final class Coordinator: NSObject {
        /// Column widths when a divider drag began.
        private struct ResizeDrag {
            let resizedColumn: ColumnVisibilityStore.Column
            let flexColumn: ColumnVisibilityStore.Column
            let startColumns: [SessionTableColumnLayout.LiveColumn]
            let startGap: CGFloat
        }

        weak var observedTable: NSTableView?
        private var notificationObservers: [NSObjectProtocol] = []
        private var kvoObservations: [NSKeyValueObservation] = []
        private var mouseUpMonitor: Any?
        private var isApplyingLayout = false
        private var resizeDrag: ResizeDrag?
        private var lastAppliedViewportWidth: CGFloat = 0
        private var lastModifiedDisplay: SessionIndexer.ModifiedDisplay?
        private var lastChangeToken: UUID?
        private var observedResetToken: UUID?
        private var currentModifiedDisplay: SessionIndexer.ModifiedDisplay = .relative
        weak var columnVisibility: ColumnVisibilityStore?

        deinit {
            teardownObservers()
        }

        private func teardownObservers() {
            for observer in notificationObservers {
                NotificationCenter.default.removeObserver(observer)
            }
            notificationObservers.removeAll()
            for token in kvoObservations {
                token.invalidate()
            }
            kvoObservations.removeAll()
            if let monitor = mouseUpMonitor {
                NSEvent.removeMonitor(monitor)
                mouseUpMonitor = nil
            }
            resizeDrag = nil
            lastAppliedViewportWidth = 0
        }

        func configure(
            tableView: NSTableView,
            columnVisibility: ColumnVisibilityStore,
            modifiedDisplay: SessionIndexer.ModifiedDisplay
        ) {
            self.columnVisibility = columnVisibility
            self.currentModifiedDisplay = modifiedDisplay

            if observedTable !== tableView {
                teardownObservers()
                observedTable = tableView
                observedResetToken = columnVisibility.layoutResetToken
                lastModifiedDisplay = modifiedDisplay
                lastChangeToken = columnVisibility.changeToken

                tableView.columnAutoresizingStyle = .noColumnAutoresizing
                installObservers(for: tableView)
                refitLayout(for: tableView, columnVisibility: columnVisibility, modifiedDisplay: modifiedDisplay)

                // Catch a late initial layout pass if SwiftUI restores tableCustomization
                // or finishes laying out the enclosing scroll view on the next runloop turn.
                DispatchQueue.main.async { [weak self, weak tableView] in
                    guard let self, let tableView, self.observedTable === tableView,
                          let store = self.columnVisibility else { return }
                    self.refitLayout(
                        for: tableView,
                        columnVisibility: store,
                        modifiedDisplay: self.currentModifiedDisplay
                    )
                }
            } else {
                if tableView.columnAutoresizingStyle != .noColumnAutoresizing {
                    tableView.columnAutoresizingStyle = .noColumnAutoresizing
                }
                let displayChanged = (lastModifiedDisplay != modifiedDisplay)
                let visibilityChanged = (lastChangeToken != columnVisibility.changeToken)
                if displayChanged || visibilityChanged {
                    lastModifiedDisplay = modifiedDisplay
                    lastChangeToken = columnVisibility.changeToken
                    refitLayout(for: tableView, columnVisibility: columnVisibility, modifiedDisplay: modifiedDisplay)
                }
            }
        }

        private func installObservers(for tableView: NSTableView) {
            let resizeHandler: (Notification) -> Void = { [weak self, weak tableView] note in
                guard let self, let tableView, self.observedTable === tableView else { return }
                self.handleColumnDidResize(note: note, tableView: tableView)
            }
            // SwiftUI's Table is backed by NSOutlineView (SwiftUIOutlineTableView), which
            // posts NSOutlineView.columnDidResizeNotification rather than NSTableView's.
            // Observe both so live header drags and plain NSTableView tests are covered.
            notificationObservers.append(
                NotificationCenter.default.addObserver(
                    forName: NSOutlineView.columnDidResizeNotification,
                    object: tableView,
                    queue: .main,
                    using: resizeHandler
                )
            )
            notificationObservers.append(
                NotificationCenter.default.addObserver(
                    forName: NSTableView.columnDidResizeNotification,
                    object: tableView,
                    queue: .main,
                    using: resizeHandler
                )
            )

            let moveHandler: (Notification) -> Void = { [weak self, weak tableView] _ in
                guard let self, let tableView, self.observedTable === tableView else { return }
                DispatchQueue.main.async { [weak self, weak tableView] in
                    guard let self, let tableView, self.observedTable === tableView,
                          let store = self.columnVisibility else { return }
                    self.refitLayout(
                        for: tableView,
                        columnVisibility: store,
                        modifiedDisplay: self.currentModifiedDisplay
                    )
                }
            }
            notificationObservers.append(
                NotificationCenter.default.addObserver(
                    forName: NSOutlineView.columnDidMoveNotification,
                    object: tableView,
                    queue: .main,
                    using: moveHandler
                )
            )
            notificationObservers.append(
                NotificationCenter.default.addObserver(
                    forName: NSTableView.columnDidMoveNotification,
                    object: tableView,
                    queue: .main,
                    using: moveHandler
                )
            )

            if let scrollView = tableView.enclosingScrollView {
                let clipView = scrollView.contentView
                clipView.postsFrameChangedNotifications = true
                scrollView.postsFrameChangedNotifications = true

                let viewportHandler: (Notification) -> Void = { [weak self, weak tableView] _ in
                    guard let self, let tableView, self.observedTable === tableView,
                          let store = self.columnVisibility else { return }
                    let nextViewportWidth = Self.availableViewportWidth(for: tableView)
                    guard nextViewportWidth > 0,
                          abs(nextViewportWidth - self.lastAppliedViewportWidth) > 0.25 else {
                        return
                    }
                    self.refitLayout(
                        for: tableView,
                        columnVisibility: store,
                        modifiedDisplay: self.currentModifiedDisplay
                    )
                }
                notificationObservers.append(
                    NotificationCenter.default.addObserver(
                        forName: NSView.frameDidChangeNotification,
                        object: clipView,
                        queue: .main,
                        using: viewportHandler
                    )
                )
                notificationObservers.append(
                    NotificationCenter.default.addObserver(
                        forName: NSView.frameDidChangeNotification,
                        object: scrollView,
                        queue: .main,
                        using: viewportHandler
                    )
                )

                if let vScroller = scrollView.verticalScroller {
                    kvoObservations.append(
                        vScroller.observe(\.isHidden, options: [.old, .new]) { [weak self, weak tableView] _, change in
                            guard change.oldValue != change.newValue else { return }
                            DispatchQueue.main.async { [weak self, weak tableView] in
                                guard let self, let tableView, self.observedTable === tableView,
                                      let store = self.columnVisibility else { return }
                                self.refitLayout(
                                    for: tableView,
                                    columnVisibility: store,
                                    modifiedDisplay: self.currentModifiedDisplay
                                )
                            }
                        }
                    )
                }
            }

            for tableColumn in tableView.tableColumns {
                // AppKit posts columnDidResize only when the divider is released.
                kvoObservations.append(
                    tableColumn.observe(\.width, options: [.old]) { [weak self, weak tableView] tableColumn, change in
                        guard let self, let tableView, self.observedTable === tableView,
                              let oldWidth = change.oldValue else { return }
                        self.handleLiveResize(of: tableColumn, oldWidth: oldWidth, in: tableView)
                    }
                )
                kvoObservations.append(
                    tableColumn.observe(\.isHidden, options: [.old, .new]) { [weak self, weak tableView] _, change in
                        guard change.oldValue != change.newValue else { return }
                        DispatchQueue.main.async { [weak self, weak tableView] in
                            guard let self, let tableView, self.observedTable === tableView,
                                  let store = self.columnVisibility else { return }
                            self.refitLayout(
                                for: tableView,
                                columnVisibility: store,
                                modifiedDisplay: self.currentModifiedDisplay
                            )
                        }
                    }
                )
            }
        }

        /// Keeps the rightmost column at the trailing edge on every step of a divider drag.
        private func handleLiveResize(of tableColumn: NSTableColumn, oldWidth: CGFloat, in tableView: NSTableView) {
            guard !isApplyingLayout,
                  let resizedIndex = tableView.headerView?.resizedColumn,
                  tableView.tableColumns.indices.contains(resizedIndex),
                  tableView.tableColumns[resizedIndex] === tableColumn,
                  tableView.columnAutoresizingStyle == .noColumnAutoresizing,
                  let resizedColumn = ColumnVisibilityStore.Column.fromHeaderTitle(tableColumn.title) else {
                return
            }
            let visiblePairs = Self.visibleColumnPairs(in: tableView)
            if resizeDrag?.resizedColumn != resizedColumn {
                resizeDrag = makeResizeDrag(
                    of: resizedColumn,
                    startWidth: oldWidth,
                    visiblePairs: visiblePairs,
                    in: tableView
                )
                scheduleRefitAfterMouseUp(for: tableView)
            }
            guard let drag = resizeDrag else { return }

            let widths = SessionTableColumnLayout.solveLiveResize(
                startColumns: drag.startColumns,
                resizedColumn: resizedColumn,
                proposedWidth: tableColumn.width,
                flexColumn: drag.flexColumn,
                startGap: drag.startGap
            )
            isApplyingLayout = true
            defer { isApplyingLayout = false }
            for pair in visiblePairs {
                guard let width = widths[pair.column], abs(pair.tableColumn.width - width) > 0.01 else { continue }
                if width > pair.tableColumn.maxWidth {
                    pair.tableColumn.maxWidth = width
                }
                pair.tableColumn.width = width
            }
        }

        private func makeResizeDrag(
            of resizedColumn: ColumnVisibilityStore.Column,
            startWidth: CGFloat,
            visiblePairs: [(index: Int, tableColumn: NSTableColumn, column: ColumnVisibilityStore.Column)],
            in tableView: NSTableView
        ) -> ResizeDrag? {
            let viewportWidth = Self.availableViewportWidth(for: tableView)
            guard viewportWidth > 0,
                  let first = visiblePairs.first, let last = visiblePairs.last,
                  let resized = visiblePairs.first(where: { $0.column == resizedColumn }),
                  let flexColumn = ColumnVisibilityStore.Column.flexibleColumn(in: visiblePairs.map(\.column)) else {
                return nil
            }
            // The resized column already has its first new width here, so add that step back.
            let currentGap = (viewportWidth - tableView.rect(ofColumn: first.index).minX)
                - tableView.rect(ofColumn: last.index).maxX
            return ResizeDrag(
                resizedColumn: resizedColumn,
                flexColumn: flexColumn,
                startColumns: visiblePairs.map { pair in
                    SessionTableColumnLayout.LiveColumn(
                        column: pair.column,
                        minWidth: pair.tableColumn.minWidth,
                        maxWidth: pair.column.widthSpec(modifiedDisplay: currentModifiedDisplay).max,
                        currentWidth: pair.column == resizedColumn ? startWidth : pair.tableColumn.width
                    )
                },
                startGap: currentGap + (resized.tableColumn.width - startWidth)
            )
        }

        /// Saves the widths on screen, so the refit after the drag keeps them. That includes columns
        /// a narrow pane had squeezed below their saved width. The flex column is never saved.
        private func finishResizeDrag(in tableView: NSTableView) {
            guard let drag = resizeDrag else { return }
            resizeDrag = nil
            guard let store = columnVisibility else { return }
            let visiblePairs = Self.visibleColumnPairs(in: tableView)
            let startWidths = Dictionary(uniqueKeysWithValues: drag.startColumns.map { ($0.column, $0.currentWidth) })
            guard visiblePairs.contains(where: { pair in
                abs(pair.tableColumn.width - (startWidths[pair.column] ?? pair.tableColumn.width)) > 0.5
            }) else { return }
            for pair in visiblePairs where pair.column != drag.flexColumn {
                let width = pair.tableColumn.width
                let saved = store.effectiveWidth(for: pair.column, modifiedDisplay: currentModifiedDisplay)
                if abs(width - saved) > 0.5 {
                    store.recordUserWidth(width, for: pair.column)
                }
            }
        }

        private func handleColumnDidResize(note: Notification, tableView: NSTableView) {
            guard !isApplyingLayout else { return }
            if resizeDrag != nil {
                // handleLiveResize already set the widths. The mouse-up monitor misses the release
                // when AppKit tracks the drag in its own event loop, so finish from here too.
                if (NSEvent.pressedMouseButtons & 1) == 0 {
                    DispatchQueue.main.async { [weak self, weak tableView] in
                        guard let self, let tableView, self.observedTable === tableView,
                              self.resizeDrag != nil, let store = self.columnVisibility else { return }
                        self.finishResizeDrag(in: tableView)
                        self.refitLayout(
                            for: tableView,
                            columnVisibility: store,
                            modifiedDisplay: self.currentModifiedDisplay
                        )
                    }
                }
                return
            }
            guard let store = columnVisibility, observedResetToken == store.layoutResetToken else {
                return
            }
            guard tableView.columnAutoresizingStyle == .noColumnAutoresizing else { return }
            guard let tableColumn = note.userInfo?["NSTableColumn"] as? NSTableColumn,
                  !tableColumn.isHidden,
                  let resizedColumn = ColumnVisibilityStore.Column.fromHeaderTitle(tableColumn.title) else {
                return
            }

            let oldWidth: CGFloat = {
                if let number = note.userInfo?["NSOldWidth"] as? NSNumber {
                    return CGFloat(number.doubleValue)
                }
                if let doubleValue = note.userInfo?["NSOldWidth"] as? Double {
                    return CGFloat(doubleValue)
                }
                return tableColumn.width
            }()
            guard abs(tableColumn.width - oldWidth) > 0.01 else { return }

            let visiblePairs = Self.visibleColumnPairs(in: tableView)
            guard let first = visiblePairs.first, let last = visiblePairs.last else { return }
            guard let flexColumn = ColumnVisibilityStore.Column.flexibleColumn(in: visiblePairs.map(\.column)) else {
                return
            }

            let viewportWidth = Self.availableViewportWidth(for: tableView)
            guard viewportWidth > 0 else {
                if resizedColumn != flexColumn {
                    store.recordUserWidth(tableColumn.width, for: resizedColumn)
                }
                return
            }

            let firstRect = tableView.rect(ofColumn: first.index)
            let lastRect = tableView.rect(ofColumn: last.index)
            guard lastRect.maxX > firstRect.minX else {
                if resizedColumn != flexColumn {
                    store.recordUserWidth(tableColumn.width, for: resizedColumn)
                }
                return
            }

            let trailingGap = (viewportWidth - firstRect.minX) - lastRect.maxX
            let liveColumns: [SessionTableColumnLayout.LiveColumn] = visiblePairs.map { pair in
                let spec = pair.column.widthSpec(modifiedDisplay: currentModifiedDisplay)
                let effectiveMax = (pair.column == flexColumn)
                    ? max(spec.max, pair.tableColumn.maxWidth)
                    : spec.max
                return SessionTableColumnLayout.LiveColumn(
                    column: pair.column,
                    minWidth: pair.tableColumn.minWidth,
                    maxWidth: effectiveMax,
                    currentWidth: pair.tableColumn.width
                )
            }

            let resolution = SessionTableColumnLayout.solveUserResize(
                columns: liveColumns,
                resizedColumn: resizedColumn,
                oldWidth: oldWidth,
                flexColumn: flexColumn,
                trailingGap: trailingGap
            )

            if !resolution.widthUpdates.isEmpty {
                isApplyingLayout = true
                var didChange = false
                for pair in visiblePairs {
                    if let updatedWidth = resolution.widthUpdates[pair.column],
                       abs(pair.tableColumn.width - updatedWidth) > 0.01 {
                        if pair.column == flexColumn, updatedWidth > pair.tableColumn.maxWidth {
                            pair.tableColumn.maxWidth = updatedWidth
                        }
                        pair.tableColumn.width = updatedWidth
                        didChange = true
                    }
                }
                if didChange {
                    tableView.tile()
                }
                isApplyingLayout = false
            }

            for (column, width) in resolution.widthsToPersist {
                store.recordUserWidth(width, for: column)
            }

            if resolution.needsDeferredRefit {
                if (NSEvent.pressedMouseButtons & 1) == 0 {
                    refitLayout(for: tableView, columnVisibility: store, modifiedDisplay: currentModifiedDisplay)
                } else {
                    scheduleRefitAfterMouseUp(for: tableView)
                }
            }
        }

        private func scheduleRefitAfterMouseUp(for tableView: NSTableView) {
            guard mouseUpMonitor == nil else { return }
            mouseUpMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseUp]) { [weak self, weak tableView] event in
                if let self {
                    if let monitor = self.mouseUpMonitor {
                        NSEvent.removeMonitor(monitor)
                        self.mouseUpMonitor = nil
                    }
                    DispatchQueue.main.async { [weak self, weak tableView] in
                        guard let self, let tableView, self.observedTable === tableView,
                              let store = self.columnVisibility else { return }
                        self.finishResizeDrag(in: tableView)
                        self.refitLayout(
                            for: tableView,
                            columnVisibility: store,
                            modifiedDisplay: self.currentModifiedDisplay
                        )
                    }
                }
                return event
            }
        }

        func refitLayout(
            for tableView: NSTableView,
            columnVisibility: ColumnVisibilityStore,
            modifiedDisplay: SessionIndexer.ModifiedDisplay
        ) {
            // A divider drag refits once it ends.
            guard !isApplyingLayout, resizeDrag == nil else { return }
            isApplyingLayout = true
            defer { isApplyingLayout = false }

            if tableView.columnAutoresizingStyle != .noColumnAutoresizing {
                tableView.columnAutoresizingStyle = .noColumnAutoresizing
            }

            // Run up to 2 passes so if shrinking the flex column hides a transient
            // horizontal scrollbar and updates legacy scroller geometry, the second pass
            // converges cleanly to the exact trailing edge.
            for _ in 0..<2 {
                let visiblePairs = Self.visibleColumnPairs(in: tableView)
                guard let first = visiblePairs.first, let last = visiblePairs.last else { return }
                guard let flexColumn = ColumnVisibilityStore.Column.flexibleColumn(in: visiblePairs.map(\.column)) else {
                    return
                }

                let viewportWidth = Self.availableViewportWidth(for: tableView)
                guard viewportWidth > 0 else {
                    applyFallbackNonFlexWidths(
                        visiblePairs: visiblePairs,
                        flexColumn: flexColumn,
                        columnVisibility: columnVisibility,
                        modifiedDisplay: modifiedDisplay
                    )
                    return
                }
                lastAppliedViewportWidth = viewportWidth

                var firstRect = tableView.rect(ofColumn: first.index)
                var lastRect = tableView.rect(ofColumn: last.index)
                if lastRect.maxX <= firstRect.minX {
                    tableView.tile()
                    firstRect = tableView.rect(ofColumn: first.index)
                    lastRect = tableView.rect(ofColumn: last.index)
                    guard lastRect.maxX > firstRect.minX else { return }
                }

                let currentWidthSum = visiblePairs.reduce(CGFloat(0)) { $0 + $1.tableColumn.width }
                let trailingGap = (viewportWidth - firstRect.minX) - lastRect.maxX
                let availableColumnWidth = currentWidthSum + trailingGap

                let specs: [SessionTableColumnLayout.ColumnSpec] = visiblePairs.map { pair in
                    let widthSpec = pair.column.widthSpec(modifiedDisplay: modifiedDisplay)
                    let target = columnVisibility.effectiveWidth(for: pair.column, modifiedDisplay: modifiedDisplay)
                    return SessionTableColumnLayout.ColumnSpec(
                        column: pair.column,
                        minWidth: pair.tableColumn.minWidth,
                        maxWidth: widthSpec.max,
                        targetWidth: target
                    )
                }

                let solved = SessionTableColumnLayout.solveWidths(
                    specs: specs,
                    flexColumn: flexColumn,
                    availableColumnWidth: availableColumnWidth
                )

                var didChange = false
                for pair in visiblePairs {
                    let baseSpec = pair.column.widthSpec(modifiedDisplay: modifiedDisplay)
                    let desiredMax = (pair.column == flexColumn)
                        ? max(baseSpec.max, availableColumnWidth)
                        : baseSpec.max
                    if abs(pair.tableColumn.maxWidth - desiredMax) > 0.5 {
                        pair.tableColumn.maxWidth = desiredMax
                    }
                    if let targetWidth = solved[pair.column],
                       abs(pair.tableColumn.width - targetWidth) > 0.25 {
                        pair.tableColumn.width = targetWidth
                        didChange = true
                    }
                }

                if didChange {
                    tableView.tile()
                    if let scrollView = tableView.enclosingScrollView,
                       scrollView.contentView.bounds.origin.x > 0,
                       tableView.rect(ofColumn: last.index).maxX <= viewportWidth - firstRect.minX + 0.5 {
                        tableView.scroll(NSPoint(x: 0, y: tableView.visibleRect.minY))
                    }
                } else {
                    break
                }
            }
        }

        private func applyFallbackNonFlexWidths(
            visiblePairs: [(index: Int, tableColumn: NSTableColumn, column: ColumnVisibilityStore.Column)],
            flexColumn: ColumnVisibilityStore.Column,
            columnVisibility: ColumnVisibilityStore,
            modifiedDisplay: SessionIndexer.ModifiedDisplay
        ) {
            for pair in visiblePairs where pair.column != flexColumn {
                let target = columnVisibility.effectiveWidth(for: pair.column, modifiedDisplay: modifiedDisplay)
                pair.tableColumn.width = min(max(target, pair.tableColumn.minWidth), pair.tableColumn.maxWidth)
            }
        }

        private static func visibleColumnPairs(
            in tableView: NSTableView
        ) -> [(index: Int, tableColumn: NSTableColumn, column: ColumnVisibilityStore.Column)] {
            tableView.tableColumns.enumerated().compactMap { index, tableColumn in
                guard !tableColumn.isHidden,
                      let column = ColumnVisibilityStore.Column.fromHeaderTitle(tableColumn.title) else {
                    return nil
                }
                return (index, tableColumn, column)
            }
        }

        private static func availableViewportWidth(for tableView: NSTableView) -> CGFloat {
            guard let scrollView = tableView.enclosingScrollView else {
                return tableView.bounds.width
            }
            let clipWidth = scrollView.contentView.bounds.width
            if scrollView.scrollerStyle == .legacy,
               let vScroller = scrollView.verticalScroller,
               !vScroller.isHidden {
                // When both legacy scrollbars briefly appear during an overflow transition,
                // AppKit can report contentView.bounds.width == scrollView.bounds.width even
                // though vScroller occupies the trailing track. Subtracting vScroller's width
                // lets the flex column converge cleanly without leaving a horizontal scrollbar.
                return min(clipWidth, scrollView.bounds.width - vScroller.frame.width)
            }
            return clipWidth
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> AnchorView {
        let view = AnchorView()
        view.isHidden = true
        return view
    }

    func updateNSView(_ nsView: AnchorView, context: Context) {
        let store = columnVisibility
        let display = modifiedDisplay
        let coordinator = context.coordinator
        let gate = headerDragGate

        let attach: () -> Void = { [weak nsView, weak gate] in
            guard let nsView else { return }
            if let tableView = Self.findSessionTableView(from: nsView) {
                gate?.tableView = tableView
                coordinator.configure(tableView: tableView, columnVisibility: store, modifiedDisplay: display)
            } else {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak nsView, weak gate] in
                    guard let nsView, let tableView = Self.findSessionTableView(from: nsView) else {
                        return
                    }
                    gate?.tableView = tableView
                    coordinator.configure(tableView: tableView, columnVisibility: store, modifiedDisplay: display)
                }
            }
        }

        nsView.onAttach = attach
        DispatchQueue.main.async(execute: attach)
    }

    static func findSessionTableView(from anchor: NSView) -> NSTableView? {
        var current: NSView? = anchor.superview
        for _ in 0..<8 {
            guard let container = current else { break }
            var queue: [NSView] = [container]
            while !queue.isEmpty {
                let node = queue.removeFirst()
                if let tv = node as? NSTableView,
                   !(tv is BlockTableView),
                   tv.tableColumns.contains(where: { ColumnVisibilityStore.Column.fromHeaderTitle($0.title) != nil }) {
                    return tv
                }
                queue.append(contentsOf: node.subviews)
            }
            if container is NSSplitView { break }
            current = container.superview
        }
        return nil
    }
}

// MARK: - Analytics Button
