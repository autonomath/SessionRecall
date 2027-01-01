import AppKit
import SwiftUI
import XCTest
@testable import AgentSessions

final class ColumnVisibilityStoreTests: XCTestCase {
    private func makeDefaults() -> (UserDefaults, String) {
        let suiteName = "ColumnVisibilityStoreTests-\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suiteName) else {
            fatalError("Unable to create UserDefaults suite \(suiteName)")
        }
        defaults.removePersistentDomain(forName: suiteName)
        return (defaults, suiteName)
    }

    func testDefaultsLoadAsEnabled() {
        let (defaults, suite) = makeDefaults()
        let store = ColumnVisibilityStore(defaults: defaults)
        defer { defaults.removePersistentDomain(forName: suite) }

        XCTAssertTrue(store.showStarColumn)
        XCTAssertTrue(store.showSourceColumn)
        XCTAssertTrue(store.showTitleColumn)
        XCTAssertTrue(store.showModifiedColumn)
        XCTAssertTrue(store.showProjectColumn)
        XCTAssertTrue(store.showMsgsColumn)
        XCTAssertTrue(store.showSizeColumn)
        XCTAssertEqual(store.visibleColumnCount, ColumnVisibilityStore.Column.allCases.count)
    }

    func testPersistsChanges() {
        let (defaults, suite) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        var store: ColumnVisibilityStore? = ColumnVisibilityStore(defaults: defaults)
        let initialToken = store?.changeToken
        store?.showTitleColumn = false
        let toggledToken = store?.changeToken
        store?.showProjectColumn = false
        store?.showSourceColumn = false
        store?.showStarColumn = false
        store?.showSizeColumn = false
        XCTAssertNotEqual(initialToken, toggledToken)
        store = nil // release to simulate app restart

        let rehydrated = ColumnVisibilityStore(defaults: defaults)
        XCTAssertFalse(rehydrated.showTitleColumn)
        XCTAssertFalse(rehydrated.showProjectColumn)
        XCTAssertFalse(rehydrated.showSourceColumn)
        XCTAssertFalse(rehydrated.showStarColumn)
        XCTAssertFalse(rehydrated.showSizeColumn)
        XCTAssertTrue(rehydrated.showMsgsColumn)
    }

    func testMigratesLegacyVisibilityKeysIncludingUnifiedAndFallbackSizeKeys() {
        let (defaults, suite) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        defaults.set(false, forKey: PreferencesKey.Unified.showSourceColumn)
        defaults.set(false, forKey: PreferencesKey.Unified.showStarColumn)
        defaults.set(false, forKey: "ShowSizeColumn")
        defaults.set(false, forKey: "ShowModifiedColumn")

        let store = ColumnVisibilityStore(defaults: defaults)
        XCTAssertFalse(store.showSourceColumn)
        XCTAssertFalse(store.showStarColumn)
        XCTAssertFalse(store.showSizeColumn)
        XCTAssertFalse(store.showModifiedColumn)
        XCTAssertEqual(store.tableCustomization[visibility: ColumnVisibilityStore.Column.source.customizationID], .hidden)
        XCTAssertEqual(store.tableCustomization[visibility: ColumnVisibilityStore.Column.star.customizationID], .hidden)
        XCTAssertEqual(store.tableCustomization[visibility: ColumnVisibilityStore.Column.size.customizationID], .hidden)
        XCTAssertEqual(store.tableCustomization[visibility: ColumnVisibilityStore.Column.modified.customizationID], .hidden)
        XCTAssertTrue(store.showTitleColumn)
    }

    func testCannotHideLastVisibleColumnViaPropertyOrTableCustomization() {
        let (defaults, suite) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        let store = ColumnVisibilityStore(defaults: defaults)
        for column in ColumnVisibilityStore.Column.allCases where column != .title {
            store.setVisible(false, for: column)
        }
        XCTAssertEqual(store.visibleColumnCount, 1)
        XCTAssertFalse(store.canToggleOff(.title))
        XCTAssertTrue(store.canToggleOff(.modified))

        // Direct property attempt must revert synchronously.
        store.showTitleColumn = false
        XCTAssertTrue(store.showTitleColumn)
        XCTAssertEqual(store.visibleColumnCount, 1)

        // Header-menu customization hiding the last column must also be reverted.
        var allHidden = store.tableCustomization
        allHidden[visibility: ColumnVisibilityStore.Column.title.customizationID] = .hidden
        let beforeRevision = store.customizationRevision
        store.applyTableCustomization(allHidden)
        XCTAssertTrue(store.showTitleColumn)
        XCTAssertEqual(store.tableCustomization[visibility: ColumnVisibilityStore.Column.title.customizationID], .visible)
        XCTAssertNotEqual(store.customizationRevision, beforeRevision)
    }

    func testTableCustomizationTwoWaySyncAndWidthPersistence() {
        let (defaults, suite) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        let store = ColumnVisibilityStore(defaults: defaults)

        var next = store.tableCustomization
        next[visibility: ColumnVisibilityStore.Column.modified.customizationID] = .hidden
        store.applyTableCustomization(next)
        XCTAssertFalse(store.showModifiedColumn)

        let dateTextWidth = ("2 days ago" as NSString).size(
            withAttributes: [.font: SessionListTypography.tabularMetadataNSFont]
        ).width
        let relativeSpec = ColumnVisibilityStore.Column.modified.widthSpec(modifiedDisplay: .relative)
        let absoluteSpec = ColumnVisibilityStore.Column.modified.widthSpec(modifiedDisplay: .absolute)
        XCTAssertLessThan(relativeSpec.min, dateTextWidth)
        XCTAssertGreaterThan(relativeSpec.ideal, dateTextWidth)
        XCTAssertLessThan(relativeSpec.ideal, 90)
        XCTAssertGreaterThan(absoluteSpec.ideal, relativeSpec.ideal)
        XCTAssertGreaterThanOrEqual(absoluteSpec.max, 240)

        // Default non-Session widths should be compact enough that Session keeps ample room.
        let nonTitleIdealSum = ColumnVisibilityStore.Column.allCases
            .filter { $0 != .title }
            .reduce(CGFloat(0)) { $0 + $1.widthSpec(modifiedDisplay: .relative).ideal }
        XCTAssertLessThanOrEqual(nonTitleIdealSum, 420)

        store.recordUserWidth(44, for: .modified)
        store.recordUserWidth(5, for: .project)
        store.recordUserWidth(9999, for: .size)

        let rehydrated = ColumnVisibilityStore(defaults: defaults)
        XCTAssertFalse(rehydrated.showModifiedColumn)
        XCTAssertEqual(rehydrated.savedWidth(for: .modified), 44)
        XCTAssertEqual(rehydrated.savedWidth(for: .project), ColumnVisibilityStore.Column.project.widthSpec().min)
        XCTAssertEqual(rehydrated.savedWidth(for: .size), ColumnVisibilityStore.Column.size.widthSpec().max)

        let beforeResetToken = rehydrated.layoutResetToken
        rehydrated.restoreDefaults()
        XCTAssertNotEqual(rehydrated.layoutResetToken, beforeResetToken)
        XCTAssertNil(rehydrated.savedWidth(for: .modified))
        XCTAssertTrue(rehydrated.showModifiedColumn)

        let afterReset = ColumnVisibilityStore(defaults: defaults)
        XCTAssertNil(afterReset.savedWidth(for: .modified))
        XCTAssertTrue(afterReset.showModifiedColumn)
        XCTAssertEqual(afterReset.visibleColumnCount, ColumnVisibilityStore.Column.allCases.count)
    }

    @MainActor
    func testSessionTableColumnBridgePreservesOrderWidthsAndInPlaceHiding() {
        let (defaults, suite) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        let store = ColumnVisibilityStore(defaults: defaults)
        let rows = [
            Session(
                id: "s1",
                source: .codex,
                startTime: Date(timeIntervalSinceNow: -7200),
                endTime: Date(timeIntervalSinceNow: -3600),
                model: nil,
                filePath: "/tmp/s1.jsonl",
                eventCount: 4,
                events: [],
                cwd: "/tmp/DemoRepo",
                repoName: "DemoRepo",
                lightweightTitle: "Column management check"
            )
        ]

        struct HarnessView: View {
            @ObservedObject var store: ColumnVisibilityStore
            let rows: [Session]
            let reorderGeneration: Int
            let modifiedDisplay: SessionIndexer.ModifiedDisplay

            private var customizationBinding: Binding<TableColumnCustomization<Session>> {
                Binding(
                    get: {
                        _ = store.customizationRevision
                        return store.tableCustomization
                    },
                    set: { store.applyTableCustomization($0) }
                )
            }

            var body: some View {
                let titleW = ColumnVisibilityStore.Column.title.widthSpec()
                let dateW = ColumnVisibilityStore.Column.modified.widthSpec(modifiedDisplay: modifiedDisplay)
                let projectW = ColumnVisibilityStore.Column.project.widthSpec()
                let tableIdentity = UnifiedTableIdentityPolicy.tableIdentity(
                    columnLayoutID: store.layoutResetToken,
                    reorderGeneration: reorderGeneration
                )
                Table(rows, columnCustomization: customizationBinding) {
                    TableColumn("Session") { (s: Session) in Text(s.listTitle).lineLimit(1) }
                        .width(min: titleW.min, ideal: titleW.ideal, max: titleW.max)
                        .customizationID(ColumnVisibilityStore.Column.title.customizationID)
                    TableColumn("Date") { (s: Session) in Text(s.modifiedRelative).lineLimit(1) }
                        .width(min: dateW.min, ideal: dateW.ideal, max: dateW.max)
                        .customizationID(ColumnVisibilityStore.Column.modified.customizationID)
                    TableColumn("Project") { (s: Session) in Text(s.rowRepoDisplay).lineLimit(1) }
                        .width(min: projectW.min, ideal: projectW.ideal, max: projectW.max)
                        .customizationID(ColumnVisibilityStore.Column.project.customizationID)
                }
                .id(tableIdentity)
                .background(
                    SessionTableColumnBridge(
                        columnVisibility: store,
                        modifiedDisplay: modifiedDisplay,
                        tableIdentity: tableIdentity
                    )
                )
                .tableStyle(.inset(alternatesRowBackgrounds: false))
            }
        }

        func pump(_ seconds: TimeInterval = 0.15) {
            RunLoop.main.run(until: Date(timeIntervalSinceNow: seconds))
        }

        func findTable(in root: NSView) -> NSTableView? {
            var queue: [NSView] = [root]
            while !queue.isEmpty {
                let node = queue.removeFirst()
                if let tv = node as? NSTableView { return tv }
                queue.append(contentsOf: node.subviews)
            }
            return nil
        }

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 800, height: 180),
            styleMask: [.titled, .resizable],
            backing: .buffered,
            defer: false
        )
        let host = NSHostingView(rootView: HarnessView(store: store, rows: rows, reorderGeneration: 0, modifiedDisplay: .relative))
        host.frame = window.contentView!.bounds
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        pump(0.25)

        guard let tableView = findTable(in: host) else {
            return XCTFail("Expected SwiftUI Table to create an NSTableView")
        }

        XCTAssertTrue(tableView.allowsColumnReordering)
        XCTAssertEqual(tableView.columnAutoresizingStyle, .noColumnAutoresizing)
        let dateIndex = tableView.tableColumns.firstIndex { ColumnVisibilityStore.Column.fromHeaderTitle($0.title) == .modified }!
        let dateCol = tableView.tableColumns[dateIndex]
        XCTAssertEqual(dateCol.width, ColumnVisibilityStore.Column.modified.widthSpec(modifiedDisplay: .relative).ideal, accuracy: 0.5)

        // Switching ModifiedDisplay to absolute auto-widens an unresized Date column in place.
        host.rootView = HarnessView(store: store, rows: rows, reorderGeneration: 0, modifiedDisplay: .absolute)
        host.layoutSubtreeIfNeeded()
        pump()
        XCTAssertEqual(dateCol.width, ColumnVisibilityStore.Column.modified.widthSpec(modifiedDisplay: .absolute).ideal, accuracy: 0.5)
        XCTAssertNil(store.savedWidth(for: .modified))
        host.rootView = HarnessView(store: store, rows: rows, reorderGeneration: 0, modifiedDisplay: .relative)
        host.layoutSubtreeIfNeeded()
        pump()
        XCTAssertEqual(dateCol.width, ColumnVisibilityStore.Column.modified.widthSpec(modifiedDisplay: .relative).ideal, accuracy: 0.5)

        // Shrink Date smaller than text (42 pt) and reorder Date before Session.
        let oldDateWidth = Double(dateCol.width)
        dateCol.width = 42
        NotificationCenter.default.post(
            name: NSTableView.columnDidResizeNotification,
            object: tableView,
            userInfo: ["NSTableColumn": dateCol, "NSOldWidth": oldDateWidth]
        )
        pump()
        tableView.moveColumn(dateIndex, toColumn: 0)
        pump()
        XCTAssertEqual(store.savedWidth(for: .modified), 42)

        // Once manually resized, switching ModifiedDisplay keeps the user's 42 pt width.
        host.rootView = HarnessView(store: store, rows: rows, reorderGeneration: 0, modifiedDisplay: .absolute)
        host.layoutSubtreeIfNeeded()
        pump()
        XCTAssertEqual(dateCol.width, 42, accuracy: 0.5)
        host.rootView = HarnessView(store: store, rows: rows, reorderGeneration: 0, modifiedDisplay: .relative)
        host.layoutSubtreeIfNeeded()
        pump()

        // Widening window & hiding Project in-place must NOT stretch Date back up.
        window.setContentSize(NSSize(width: 1050, height: 180))
        host.frame = window.contentView!.bounds
        host.layoutSubtreeIfNeeded()
        pump()
        let tablePtrBeforeHide = Unmanaged.passUnretained(tableView).toOpaque()
        store.showProjectColumn = false
        pump()
        let tableAfterHide = findTable(in: host)!
        XCTAssertEqual(Unmanaged.passUnretained(tableAfterHide).toOpaque(), tablePtrBeforeHide)
        XCTAssertEqual(tableAfterHide.tableColumns.first?.width ?? 0, 42, accuracy: 0.5)
        XCTAssertTrue(tableAfterHide.tableColumns.first { ColumnVisibilityStore.Column.fromHeaderTitle($0.title) == .project }?.isHidden == true)

        // Sort .id rebuild preserves exact order, visibility, AND 42 pt Date width.
        host.rootView = HarnessView(store: store, rows: rows, reorderGeneration: 1, modifiedDisplay: .relative)
        host.layoutSubtreeIfNeeded()
        pump(0.25)
        let rebuiltTable = findTable(in: host)!
        XCTAssertEqual(ColumnVisibilityStore.Column.fromHeaderTitle(rebuiltTable.tableColumns[0].title), .modified)
        XCTAssertEqual(rebuiltTable.tableColumns[0].width, 42, accuracy: 0.5)
        XCTAssertTrue(rebuiltTable.tableColumns.first { ColumnVisibilityStore.Column.fromHeaderTitle($0.title) == .project }?.isHidden == true)

        // App relaunch preserves everything.
        let relaunchedStore = ColumnVisibilityStore(defaults: defaults)
        let host2 = NSHostingView(rootView: HarnessView(store: relaunchedStore, rows: rows, reorderGeneration: 0, modifiedDisplay: .relative))
        host2.frame = window.contentView!.bounds
        window.contentView = host2
        host2.layoutSubtreeIfNeeded()
        pump(0.25)
        let relaunchedTable = findTable(in: host2)!
        XCTAssertEqual(ColumnVisibilityStore.Column.fromHeaderTitle(relaunchedTable.tableColumns[0].title), .modified)
        XCTAssertEqual(relaunchedTable.tableColumns[0].width, 42, accuracy: 0.5)
        XCTAssertTrue(relaunchedTable.tableColumns.first { ColumnVisibilityStore.Column.fromHeaderTitle($0.title) == .project }?.isHidden == true)

        // Reset Columns restores default order, visibility, and default widths without saving stale widths.
        relaunchedStore.restoreDefaults()
        pump(0.25)
        let resetTable = findTable(in: host2)!
        XCTAssertEqual(ColumnVisibilityStore.Column.fromHeaderTitle(resetTable.tableColumns[0].title), .title)
        XCTAssertEqual(ColumnVisibilityStore.Column.fromHeaderTitle(resetTable.tableColumns[1].title), .modified)
        XCTAssertEqual(resetTable.tableColumns[1].width, ColumnVisibilityStore.Column.modified.widthSpec(modifiedDisplay: .relative).ideal, accuracy: 0.5)
        XCTAssertFalse(resetTable.tableColumns.contains(where: \.isHidden))
        XCTAssertNil(relaunchedStore.savedWidth(for: .modified))
    }

    func testMigratesNonDefaultWidthsFromTableCustomizationWhenWidthsKeyMissing() throws {
        let (defaults, suite) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        let payload: [String: Any] = [
            "perColumnState": [
                ["base": ["explicit": ["_0": "star"]]], ["currentWidth": 24],
                ["base": ["explicit": ["_0": "source"]]], ["currentWidth": 96],
                ["base": ["explicit": ["_0": "messages"]]], ["currentWidth": 37],
                ["base": ["explicit": ["_0": "modified"]]], ["currentWidth": 67],
                ["base": ["explicit": ["_0": "title"]]], ["currentWidth": 431],
                ["base": ["explicit": ["_0": "project"]]], ["currentWidth": 97],
                ["base": ["explicit": ["_0": "size"]]], ["currentWidth": 52]
            ]
        ]
        let data = try JSONSerialization.data(withJSONObject: payload)
        defaults.set(data, forKey: PreferencesKey.Unified.tableColumnCustomization)

        let store = ColumnVisibilityStore(defaults: defaults)
        XCTAssertNil(store.savedWidth(for: .star))
        XCTAssertNil(store.savedWidth(for: .source))
        XCTAssertNil(store.savedWidth(for: .title))
        XCTAssertEqual(store.savedWidth(for: .messages), 37)
        XCTAssertEqual(store.savedWidth(for: .modified), 67)
        XCTAssertEqual(store.savedWidth(for: .project), 97)
        XCTAssertEqual(store.savedWidth(for: .size), 52)
    }

    func testLayoutSolverExpandsAndShrinksOnlySessionAndRecoversAfterNarrowSqueeze() {
        let specs: [SessionTableColumnLayout.ColumnSpec] = [
            .init(column: .star, minWidth: 24, maxWidth: 64, targetWidth: 36),
            .init(column: .source, minWidth: 24, maxWidth: 240, targetWidth: 100),
            .init(column: .messages, minWidth: 24, maxWidth: 160, targetWidth: 51),
            .init(column: .modified, minWidth: 24, maxWidth: 280, targetWidth: 67),
            .init(column: .title, minWidth: 60, maxWidth: 10_000, targetWidth: 320),
            .init(column: .project, minWidth: 24, maxWidth: 500, targetWidth: 106),
            .init(column: .size, minWidth: 24, maxWidth: 180, targetWidth: 52)
        ]

        // Wide viewport: only Session absorbs the extra width; non-flex columns stay exact.
        let wide = SessionTableColumnLayout.solveWidths(specs: specs, flexColumn: .title, availableColumnWidth: 900)
        XCTAssertEqual(wide[.star]!, 36, accuracy: 0.01)
        XCTAssertEqual(wide[.source]!, 100, accuracy: 0.01)
        XCTAssertEqual(wide[.messages]!, 51, accuracy: 0.01)
        XCTAssertEqual(wide[.modified]!, 67, accuracy: 0.01)
        XCTAssertEqual(wide[.project]!, 106, accuracy: 0.01)
        XCTAssertEqual(wide[.size]!, 52, accuracy: 0.01)
        XCTAssertEqual(wide[.title]!, 488, accuracy: 0.01)
        XCTAssertEqual(wide.values.reduce(0, +), 900, accuracy: 0.01)

        // Expanded further: Session grows by +300, everything else unchanged.
        let wider = SessionTableColumnLayout.solveWidths(specs: specs, flexColumn: .title, availableColumnWidth: 1200)
        XCTAssertEqual(wider[.title]!, 788, accuracy: 0.01)
        XCTAssertEqual(wider[.size]!, 52, accuracy: 0.01)
        XCTAssertEqual(wider[.project]!, 106, accuracy: 0.01)
        XCTAssertEqual(wider.values.reduce(0, +), 1200, accuracy: 0.01)

        // Compressed still above nonFlexSum + Session.min (412 + 60 = 472): only Session shrinks.
        let compact = SessionTableColumnLayout.solveWidths(specs: specs, flexColumn: .title, availableColumnWidth: 520)
        XCTAssertEqual(compact[.title]!, 108, accuracy: 0.01)
        XCTAssertEqual(compact[.project]!, 106, accuracy: 0.01)
        XCTAssertEqual(compact[.size]!, 52, accuracy: 0.01)
        XCTAssertEqual(compact.values.reduce(0, +), 520, accuracy: 0.01)

        // Very narrow squeeze (< 472): Session stays at min (60) and non-flex columns compress proportionally to fit.
        let squeezed = SessionTableColumnLayout.solveWidths(specs: specs, flexColumn: .title, availableColumnWidth: 340)
        XCTAssertEqual(squeezed[.title]!, 60, accuracy: 0.01)
        XCTAssertGreaterThanOrEqual(squeezed[.project]!, 24)
        XCTAssertLessThan(squeezed[.project]!, 106)
        XCTAssertEqual(squeezed.values.reduce(0, +), 340, accuracy: 0.01)

        // Expanding back restores exact non-flex targets without drift.
        let restored = SessionTableColumnLayout.solveWidths(specs: specs, flexColumn: .title, availableColumnWidth: 900)
        XCTAssertEqual(restored, wide)
    }

    func testUserResizeSolverKeepsRightmostEdgeAnchoredAcrossAllDividerPositions() {
        let baseColumns: [SessionTableColumnLayout.LiveColumn] = [
            .init(column: .modified, minWidth: 24, maxWidth: 280, currentWidth: 67),
            .init(column: .title, minWidth: 60, maxWidth: 10_000, currentWidth: 400),
            .init(column: .project, minWidth: 24, maxWidth: 500, currentWidth: 106),
            .init(column: .size, minWidth: 24, maxWidth: 180, currentWidth: 52)
        ]

        // 1. Resize column to the LEFT of Session (Date +20 -> trailingGap -20): Session shrinks by 20.
        var cols1 = baseColumns
        cols1[0] = .init(column: .modified, minWidth: 24, maxWidth: 280, currentWidth: 87)
        let res1 = SessionTableColumnLayout.solveUserResize(
            columns: cols1,
            resizedColumn: .modified,
            oldWidth: 67,
            flexColumn: .title,
            trailingGap: -20
        )
        XCTAssertEqual(res1.widthUpdates[.title] ?? 0, 380, accuracy: 0.01)
        XCTAssertEqual(res1.widthsToPersist[.modified] ?? 0, 87, accuracy: 0.01)
        XCTAssertNil(res1.widthsToPersist[.title])
        XCTAssertFalse(res1.needsDeferredRefit)

        // 2. Resize Session divider LEFT by -30 (trailingGap +30): Project absorbs +30, Size stays pinned.
        var cols2 = baseColumns
        cols2[1] = .init(column: .title, minWidth: 60, maxWidth: 10_000, currentWidth: 370)
        let res2 = SessionTableColumnLayout.solveUserResize(
            columns: cols2,
            resizedColumn: .title,
            oldWidth: 400,
            flexColumn: .title,
            trailingGap: 30
        )
        XCTAssertEqual(res2.widthUpdates[.project] ?? 0, 136, accuracy: 0.01)
        XCTAssertEqual(res2.widthsToPersist[.project] ?? 0, 136, accuracy: 0.01)
        XCTAssertNil(res2.widthsToPersist[.title])
        XCTAssertNil(res2.widthUpdates[.size])
        XCTAssertFalse(res2.needsDeferredRefit)

        // 3. Resize Project divider LEFT by -20 (trailingGap +20): Size absorbs +20, Session untouched.
        var cols3 = baseColumns
        cols3[2] = .init(column: .project, minWidth: 24, maxWidth: 500, currentWidth: 86)
        let res3 = SessionTableColumnLayout.solveUserResize(
            columns: cols3,
            resizedColumn: .project,
            oldWidth: 106,
            flexColumn: .title,
            trailingGap: 20
        )
        XCTAssertEqual(res3.widthUpdates[.size] ?? 0, 72, accuracy: 0.01)
        XCTAssertEqual(res3.widthsToPersist[.project] ?? 0, 86, accuracy: 0.01)
        XCTAssertEqual(res3.widthsToPersist[.size] ?? 0, 72, accuracy: 0.01)
        XCTAssertNil(res3.widthUpdates[.title])
        XCTAssertFalse(res3.needsDeferredRefit)

        // 4. Resize rightmost non-flex column (Size): persists Size and schedules deferred refit.
        var cols4 = baseColumns
        cols4[3] = .init(column: .size, minWidth: 24, maxWidth: 180, currentWidth: 72)
        let res4 = SessionTableColumnLayout.solveUserResize(
            columns: cols4,
            resizedColumn: .size,
            oldWidth: 52,
            flexColumn: .title,
            trailingGap: -20
        )
        XCTAssertEqual(res4.widthsToPersist[.size] ?? 0, 72, accuracy: 0.01)
        XCTAssertTrue(res4.needsDeferredRefit)
    }

    @MainActor
    func testRightmostColumnStaysAnchoredToTrailingEdgeWhileSessionExpandsAndShrinks() {
        let (defaults, suite) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        let store = ColumnVisibilityStore(defaults: defaults)
        store.recordUserWidth(51, for: .messages)
        store.recordUserWidth(67, for: .modified)
        store.recordUserWidth(106, for: .project)
        store.recordUserWidth(52, for: .size)

        let rows = (0..<30).map { index in
            Session(
                id: "s\(index)",
                source: .codex,
                startTime: Date(timeIntervalSinceNow: -Double(index + 2) * 3600),
                endTime: Date(timeIntervalSinceNow: -Double(index + 1) * 3600),
                model: nil,
                filePath: "/tmp/s\(index).jsonl",
                eventCount: 4,
                events: [],
                cwd: "/tmp/DemoRepo",
                repoName: "DemoRepo",
                lightweightTitle: "Session row \(index)"
            )
        }

        struct FullHarnessView: View {
            @ObservedObject var store: ColumnVisibilityStore
            let rows: [Session]

            private var customizationBinding: Binding<TableColumnCustomization<Session>> {
                Binding(
                    get: {
                        _ = store.customizationRevision
                        return store.tableCustomization
                    },
                    set: { store.applyTableCustomization($0) }
                )
            }

            var body: some View {
                let starW = ColumnVisibilityStore.Column.star.widthSpec()
                let sourceW = ColumnVisibilityStore.Column.source.widthSpec()
                let titleW = ColumnVisibilityStore.Column.title.widthSpec()
                let dateW = ColumnVisibilityStore.Column.modified.widthSpec()
                let projectW = ColumnVisibilityStore.Column.project.widthSpec()
                let msgsW = ColumnVisibilityStore.Column.messages.widthSpec()
                let sizeW = ColumnVisibilityStore.Column.size.widthSpec()
                let tableIdentity = UnifiedTableIdentityPolicy.tableIdentity(
                    columnLayoutID: store.layoutResetToken,
                    reorderGeneration: 0
                )
                Table(rows, columnCustomization: customizationBinding) {
                    TableColumn("★") { _ in Text("★") }
                        .width(min: starW.min, ideal: starW.ideal, max: starW.max)
                        .customizationID(ColumnVisibilityStore.Column.star.customizationID)
                    TableColumn("Agent") { _ in Text("Codex") }
                        .width(min: sourceW.min, ideal: sourceW.ideal, max: sourceW.max)
                        .customizationID(ColumnVisibilityStore.Column.source.customizationID)
                    TableColumn("Session") { (s: Session) in Text(s.listTitle).lineLimit(1) }
                        .width(min: titleW.min, ideal: titleW.ideal, max: titleW.max)
                        .customizationID(ColumnVisibilityStore.Column.title.customizationID)
                    TableColumn("Date") { (s: Session) in Text(s.modifiedRelative).lineLimit(1) }
                        .width(min: dateW.min, ideal: dateW.ideal, max: dateW.max)
                        .customizationID(ColumnVisibilityStore.Column.modified.customizationID)
                    TableColumn("Project") { (s: Session) in Text(s.rowRepoDisplay).lineLimit(1) }
                        .width(min: projectW.min, ideal: projectW.ideal, max: projectW.max)
                        .customizationID(ColumnVisibilityStore.Column.project.customizationID)
                    TableColumn("Msgs") { (s: Session) in Text("\(s.messageCount)").lineLimit(1) }
                        .width(min: msgsW.min, ideal: msgsW.ideal, max: msgsW.max)
                        .customizationID(ColumnVisibilityStore.Column.messages.customizationID)
                    TableColumn("Size") { _ in Text("12 KB").lineLimit(1) }
                        .width(min: sizeW.min, ideal: sizeW.ideal, max: sizeW.max)
                        .customizationID(ColumnVisibilityStore.Column.size.customizationID)
                }
                .id(tableIdentity)
                .background(
                    SessionTableColumnBridge(
                        columnVisibility: store,
                        modifiedDisplay: .relative,
                        tableIdentity: tableIdentity
                    )
                )
                .tableStyle(.inset(alternatesRowBackgrounds: false))
            }
        }

        func pump(_ seconds: TimeInterval = 0.15) {
            RunLoop.main.run(until: Date(timeIntervalSinceNow: seconds))
        }

        func findTable(in root: NSView) -> NSTableView? {
            var queue: [NSView] = [root]
            while !queue.isEmpty {
                let node = queue.removeFirst()
                if let tv = node as? NSTableView { return tv }
                queue.append(contentsOf: node.subviews)
            }
            return nil
        }

        func column(_ col: ColumnVisibilityStore.Column, in tv: NSTableView) -> NSTableColumn {
            tv.tableColumns.first { ColumnVisibilityStore.Column.fromHeaderTitle($0.title) == col }!
        }

        func assertRightmostAnchored(_ tv: NSTableView, file: StaticString = #filePath, line: UInt = #line) {
            let visible = tv.tableColumns.enumerated().filter { !$0.element.isHidden }
            guard let firstIdx = visible.first?.offset, let lastIdx = visible.last?.offset,
                  let scrollView = tv.enclosingScrollView else {
                return XCTFail("Missing table scroll view or visible columns", file: file, line: line)
            }
            let firstRect = tv.rect(ofColumn: firstIdx)
            let lastRect = tv.rect(ofColumn: lastIdx)
            let viewportWidth = scrollView.contentView.bounds.width
            XCTAssertEqual(
                lastRect.maxX,
                viewportWidth - firstRect.minX,
                accuracy: 1.5,
                "Rightmost column should stay anchored to trailing edge",
                file: file,
                line: line
            )
            XCTAssertTrue(
                scrollView.horizontalScroller?.isHidden ?? true,
                "Horizontal scrollbar should stay hidden while columns fit",
                file: file,
                line: line
            )
        }

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1000, height: 220),
            styleMask: [.titled, .resizable],
            backing: .buffered,
            defer: false
        )
        let host = NSHostingView(rootView: FullHarnessView(store: store, rows: rows))
        host.frame = window.contentView!.bounds
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        pump(0.25)

        guard let tv = findTable(in: host) else {
            return XCTFail("Expected SwiftUI Table to create an NSTableView")
        }

        // Initial 1000 pt window: rightmost column (Size) anchored right; non-flex widths exact.
        assertRightmostAnchored(tv)
        let initialSessionWidth = column(.title, in: tv).width
        let defaultStarIdeal = ColumnVisibilityStore.Column.star.widthSpec().ideal
        let defaultSourceIdeal = ColumnVisibilityStore.Column.source.widthSpec().ideal
        XCTAssertEqual(column(.star, in: tv).width, defaultStarIdeal, accuracy: 0.5)
        XCTAssertEqual(column(.source, in: tv).width, defaultSourceIdeal, accuracy: 0.5)
        XCTAssertEqual(column(.modified, in: tv).width, 67, accuracy: 0.5)
        XCTAssertEqual(column(.project, in: tv).width, 106, accuracy: 0.5)
        XCTAssertEqual(column(.messages, in: tv).width, 51, accuracy: 0.5)
        XCTAssertEqual(column(.size, in: tv).width, 52, accuracy: 0.5)

        // Expand window by +300 pt: ONLY Session grows by +300; Size stays stuck to right edge.
        window.setContentSize(NSSize(width: 1300, height: 220))
        host.frame = window.contentView!.bounds
        host.layoutSubtreeIfNeeded()
        pump()
        assertRightmostAnchored(tv)
        XCTAssertEqual(column(.title, in: tv).width, initialSessionWidth + 300, accuracy: 1.5)
        XCTAssertEqual(column(.project, in: tv).width, 106, accuracy: 0.5)
        XCTAssertEqual(column(.size, in: tv).width, 52, accuracy: 0.5)

        // Compress window to 700 pt (-600 from 1300): ONLY Session shrinks by 600; Size stays stuck right.
        window.setContentSize(NSSize(width: 700, height: 220))
        host.frame = window.contentView!.bounds
        host.layoutSubtreeIfNeeded()
        pump()
        assertRightmostAnchored(tv)
        XCTAssertEqual(column(.title, in: tv).width, initialSessionWidth - 300, accuracy: 1.5)
        XCTAssertEqual(column(.project, in: tv).width, 106, accuracy: 0.5)
        XCTAssertEqual(column(.size, in: tv).width, 52, accuracy: 0.5)

        // Compress very narrow (450 pt) then expand back to 1000 pt: Size stays anchored and saved widths recover.
        window.setContentSize(NSSize(width: 450, height: 220))
        host.frame = window.contentView!.bounds
        host.layoutSubtreeIfNeeded()
        pump()
        assertRightmostAnchored(tv)
        XCTAssertEqual(column(.title, in: tv).width, 60, accuracy: 0.5)

        window.setContentSize(NSSize(width: 1000, height: 220))
        host.frame = window.contentView!.bounds
        host.layoutSubtreeIfNeeded()
        pump()
        assertRightmostAnchored(tv)
        XCTAssertEqual(column(.title, in: tv).width, initialSessionWidth, accuracy: 1.5)
        XCTAssertEqual(column(.project, in: tv).width, 106, accuracy: 0.5)
        XCTAssertEqual(column(.size, in: tv).width, 52, accuracy: 0.5)

        // Hide Project in-place: Session immediately expands and Size stays stuck to right edge.
        let sessionBeforeHide = column(.title, in: tv).width
        store.showProjectColumn = false
        pump()
        assertRightmostAnchored(tv)
        XCTAssertGreaterThan(column(.title, in: tv).width, sessionBeforeHide + 100)
        XCTAssertEqual(column(.size, in: tv).width, 52, accuracy: 0.5)

        // Show Project again: Session shrinks back, Project restores 106, Size stays stuck right.
        store.showProjectColumn = true
        pump()
        assertRightmostAnchored(tv)
        XCTAssertEqual(column(.project, in: tv).width, 106, accuracy: 0.5)
        XCTAssertEqual(column(.title, in: tv).width, sessionBeforeHide, accuracy: 1.5)
        XCTAssertEqual(column(.size, in: tv).width, 52, accuracy: 0.5)

        // Real NSOutlineView resize of a column to the left of Session (Agent) persists and keeps Size anchored.
        let sourceDelta: CGFloat = 30
        let newSourceWidth = defaultSourceIdeal + sourceDelta
        column(.source, in: tv).width = newSourceWidth
        pump()
        assertRightmostAnchored(tv)
        XCTAssertEqual(store.savedWidth(for: .source), newSourceWidth)
        XCTAssertEqual(column(.title, in: tv).width, sessionBeforeHide - sourceDelta, accuracy: 1.5)
        XCTAssertEqual(column(.size, in: tv).width, 52, accuracy: 0.5)

        // Hiding Session falls back cleanly so the rightmost column stays anchored, then restores when shown.
        store.showTitleColumn = false
        pump()
        assertRightmostAnchored(tv)
        XCTAssertEqual(column(.size, in: tv).width, 52, accuracy: 0.5)

        store.showTitleColumn = true
        pump()
        assertRightmostAnchored(tv)
        XCTAssertEqual(column(.project, in: tv).width, 106, accuracy: 0.5)
        XCTAssertEqual(column(.size, in: tv).width, 52, accuracy: 0.5)
    }

    /// A list update while a column header is dragged made SwiftUI restore the old column order
    /// and left cells outside their rows. The next column layout then crashed the app with
    /// "no common ancestor" (1.5.8). The update must wait for the drop.
    func testListUpdateDuringColumnHeaderDragWaitsForDrop() throws {
        final class RowModel: ObservableObject {
            @Published var rows: [Session] = []
        }

        struct HarnessView: View {
            @ObservedObject var store: ColumnVisibilityStore
            @ObservedObject var model: RowModel
            @StateObject private var gate = SessionTableHeaderDragGate()

            var body: some View {
                let titleW = ColumnVisibilityStore.Column.title.widthSpec()
                let msgsW = ColumnVisibilityStore.Column.messages.widthSpec()
                let sizeW = ColumnVisibilityStore.Column.size.widthSpec()
                SessionTableHeaderDragHold(gate: gate) {
                Table(model.rows, columnCustomization: Binding(
                    get: {
                        _ = store.customizationRevision
                        return store.tableCustomization
                    },
                    set: { store.applyTableCustomization($0) }
                )) {
                    TableColumn("Session") { (s: Session) in Text(s.listTitle).lineLimit(1) }
                        .width(min: titleW.min, ideal: titleW.ideal, max: titleW.max)
                        .customizationID(ColumnVisibilityStore.Column.title.customizationID)
                    TableColumn("Msgs") { (s: Session) in Text("\(s.messageCount)").lineLimit(1).truncationMode(.tail) }
                        .width(min: msgsW.min, ideal: msgsW.ideal, max: msgsW.max)
                        .customizationID(ColumnVisibilityStore.Column.messages.customizationID)
                    TableColumn("Size") { _ in Text("12 KB").lineLimit(1).truncationMode(.tail) }
                        .width(min: sizeW.min, ideal: sizeW.ideal, max: sizeW.max)
                        .customizationID(ColumnVisibilityStore.Column.size.customizationID)
                }
                }
                .background(
                    SessionTableColumnBridge(
                        columnVisibility: store,
                        modifiedDisplay: .relative,
                        tableIdentity: "drag",
                        headerDragGate: gate
                    )
                )
                .tableStyle(.inset(alternatesRowBackgrounds: false))
            }
        }

        func detachedCellCount(in table: NSTableView) -> Int {
            var count = 0
            table.enumerateAvailableRowViews { rowView, row in
                for column in 0..<table.numberOfColumns {
                    if let cell = table.view(atColumn: column, row: row, makeIfNecessary: false),
                       !cell.isDescendant(of: rowView) {
                        count += 1
                    }
                }
            }
            return count
        }

        let (defaults, suite) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = ColumnVisibilityStore(defaults: defaults)
        let model = RowModel()
        model.rows = makeDragRows(40)

        let window = makeQuietPanel(width: 700)
        defer { window.close() }
        window.contentView = NSHostingView(rootView: HarnessView(store: store, model: model))
        window.orderBack(nil)
        pumpEvents(0.5)

        let table = try XCTUnwrap(window.contentView.flatMap { findDragTable(in: $0) })
        let header = try XCTUnwrap(table.headerView)
        let sizeIndex = try XCTUnwrap(table.tableColumns.firstIndex { $0.title == "Size" })
        let startX = header.headerRect(ofColumn: sizeIndex).midX
        let endX = header.headerRect(ofColumn: 0).minX + 20

        var draggedColumnDuringDrag = -1
        var steps: [() throws -> Void] = [{ try self.postMouse(.leftMouseDown, x: startX, in: header) }]
        for step in 1...20 {
            steps.append { try self.postMouse(.leftMouseDragged, x: startX + (endX - startX) * CGFloat(step) / 20, in: header) }
        }
        steps.append {
            draggedColumnDuringDrag = header.draggedColumn
            model.rows = self.makeDragRows(3)
        }
        for _ in 0..<5 { steps.append {} }
        steps.append {
            XCTAssertEqual(table.tableColumns.first?.title, "Size", "The update undid the drag")
            XCTAssertEqual(table.numberOfRows, 40, "The update reached the table during the drag")
        }
        steps.append { try self.postMouse(.leftMouseUp, x: endX, in: header) }
        run(steps)

        XCTAssertGreaterThanOrEqual(draggedColumnDuringDrag, 0, "The header drag did not start")
        XCTAssertEqual(header.draggedColumn, -1)
        XCTAssertEqual(table.tableColumns.first?.title, "Size")
        XCTAssertEqual(table.numberOfRows, 3)
        XCTAssertEqual(detachedCellCount(in: table), 0)

        // Any width change crashed here while cells were detached.
        let session = try XCTUnwrap(table.tableColumns.first { $0.title == "Session" })
        let widthBefore = session.width
        window.setContentSize(NSSize(width: 900, height: 400))
        pumpEvents(0.3)
        XCTAssertEqual(session.width, widthBefore + 200, accuracy: 1.5)
        XCTAssertEqual(detachedCellCount(in: table), 0)
    }

    func testLiveResizeKeepsTrailingEdgeAndReturnsToStart() {
        let start: [SessionTableColumnLayout.LiveColumn] = [
            .init(column: .source, minWidth: 24, maxWidth: 240, currentWidth: 40),
            .init(column: .title, minWidth: 60, maxWidth: 10_000, currentWidth: 400),
            .init(column: .modified, minWidth: 24, maxWidth: 280, currentWidth: 67),
            .init(column: .project, minWidth: 24, maxWidth: 500, currentWidth: 106),
            .init(column: .size, minWidth: 24, maxWidth: 180, currentWidth: 52)
        ]
        let startSum = start.reduce(CGFloat(0)) { $0 + $1.currentWidth }

        func solve(_ column: ColumnVisibilityStore.Column, _ width: CGFloat) -> [ColumnVisibilityStore.Column: CGFloat] {
            SessionTableColumnLayout.solveLiveResize(
                startColumns: start,
                resizedColumn: column,
                proposedWidth: width,
                flexColumn: .title,
                startGap: 0
            )
        }

        for column in start {
            for delta in [-500, -30, 0, 30, 500] as [CGFloat] {
                let widths = solve(column.column, column.currentWidth + delta)
                XCTAssertEqual(
                    widths.values.reduce(0, +), startSum, accuracy: 0.01,
                    "\(column.column) moved the trailing edge at \(delta)"
                )
                for other in start {
                    XCTAssertGreaterThanOrEqual(widths[other.column] ?? 0, other.minWidth)
                }
            }
            let unchanged = solve(column.column, column.currentWidth)
            for other in start {
                XCTAssertEqual(unchanged[other.column] ?? 0, other.currentWidth, accuracy: 0.01)
            }
        }

        // The rightmost column grows at its leading edge, and Session makes the room.
        let wideSize = solve(.size, 92)
        XCTAssertEqual(wideSize[.size] ?? 0, 92, accuracy: 0.01)
        XCTAssertEqual(wideSize[.title] ?? 0, 360, accuracy: 0.01)
        XCTAssertEqual(wideSize[.project] ?? 0, 106, accuracy: 0.01)
    }

    /// AppKit reports a divider drag only at the release, so columns to the right used to slide
    /// past the trailing edge during the drag and jump back afterwards.
    func testDividerDragShowsTheSameWidthsBeforeAndAfterRelease() throws {
        struct HarnessView: View {
            @ObservedObject var store: ColumnVisibilityStore
            let rows: [Session]

            var body: some View {
                let titleW = ColumnVisibilityStore.Column.title.widthSpec()
                let dateW = ColumnVisibilityStore.Column.modified.widthSpec()
                let sizeW = ColumnVisibilityStore.Column.size.widthSpec()
                Table(rows, columnCustomization: Binding(
                    get: {
                        _ = store.customizationRevision
                        return store.tableCustomization
                    },
                    set: { store.applyTableCustomization($0) }
                )) {
                    TableColumn("Session") { (s: Session) in Text(s.listTitle).lineLimit(1) }
                        .width(min: titleW.min, ideal: titleW.ideal, max: titleW.max)
                        .customizationID(ColumnVisibilityStore.Column.title.customizationID)
                    TableColumn("Date") { (s: Session) in Text(s.modifiedRelative).lineLimit(1) }
                        .width(min: dateW.min, ideal: dateW.ideal, max: dateW.max)
                        .customizationID(ColumnVisibilityStore.Column.modified.customizationID)
                    TableColumn("Size") { _ in Text("12 KB").lineLimit(1) }
                        .width(min: sizeW.min, ideal: sizeW.ideal, max: sizeW.max)
                        .customizationID(ColumnVisibilityStore.Column.size.customizationID)
                }
                .background(
                    SessionTableColumnBridge(columnVisibility: store, modifiedDisplay: .relative, tableIdentity: "resize")
                )
                .tableStyle(.inset(alternatesRowBackgrounds: false))
            }
        }

        let (defaults, suite) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = ColumnVisibilityStore(defaults: defaults)
        store.recordUserWidth(120, for: .modified)
        store.recordUserWidth(60, for: .size)

        let window = makeQuietPanel(width: 700)
        defer { window.close() }
        window.contentView = NSHostingView(rootView: HarnessView(store: store, rows: makeDragRows(40)))
        window.orderBack(nil)
        pumpEvents(0.5)

        let table = try XCTUnwrap(window.contentView.flatMap { findDragTable(in: $0) })
        let header = try XCTUnwrap(table.headerView)

        func rightEdges() -> [CGFloat] {
            (0..<table.numberOfColumns).map { table.rect(ofColumn: $0).maxX }
        }

        func drag(_ title: String, by distance: CGFloat) throws {
            let index = try XCTUnwrap(table.tableColumns.firstIndex { $0.title == title })
            let startEdges = rightEdges()
            let trailingEdge = try XCTUnwrap(startEdges.last)
            let startX = header.headerRect(ofColumn: index).maxX - 1
            var liveEdges: [CGFloat] = []
            var resizedDuringDrag = -1

            var steps: [() throws -> Void] = [{ try self.postMouse(.leftMouseDown, x: startX, in: header) }]
            for step in 1...15 {
                steps.append {
                    try self.postMouse(.leftMouseDragged, x: startX + distance * CGFloat(step) / 15, in: header)
                }
                steps.append {
                    XCTAssertEqual(
                        rightEdges().last ?? 0, trailingEdge, accuracy: 1,
                        "\(title) moved the trailing edge during the drag"
                    )
                }
            }
            steps.append {
                resizedDuringDrag = header.resizedColumn
                liveEdges = rightEdges()
            }
            steps.append { try self.postMouse(.leftMouseUp, x: startX + distance, in: header) }
            run(steps)

            XCTAssertEqual(resizedDuringDrag, index, "The \(title) divider drag did not start")
            XCTAssertNotEqual(liveEdges, startEdges, "The \(title) divider drag changed nothing")
            for (live, final) in zip(liveEdges, rightEdges()) {
                XCTAssertEqual(live, final, accuracy: 1, "\(title) columns jumped at the release")
            }
        }

        func width(_ title: String) throws -> CGFloat {
            try XCTUnwrap(table.tableColumns.first { $0.title == title }).width
        }

        try drag("Session", by: 40)
        try drag("Session", by: -60)
        try drag("Date", by: 20)
        try drag("Size", by: 30)
        try drag("Size", by: -20)
        XCTAssertEqual(store.savedWidth(for: .modified) ?? 0, try width("Date"), accuracy: 1)
        XCTAssertEqual(store.savedWidth(for: .size) ?? 0, try width("Size"), accuracy: 1)
        XCTAssertNil(store.savedWidth(for: .title))

        // Squeeze the columns below their saved widths. A drag must keep what is on screen.
        store.recordUserWidth(260, for: .modified)
        store.recordUserWidth(160, for: .size)
        window.setContentSize(NSSize(width: 330, height: 400))
        pumpEvents(0.3)
        XCTAssertLessThan(try width("Date"), 250)
        try drag("Date", by: 30)
    }

    // MARK: - Header drag helpers

    /// Header drags need a key window. This one reports being key without taking focus.
    private final class QuietPanel: NSPanel {
        override var canBecomeKey: Bool { false }
        override var canBecomeMain: Bool { false }
        override var isKeyWindow: Bool { true }
        override var isMainWindow: Bool { true }
    }

    private func makeQuietPanel(width: CGFloat) -> NSPanel {
        let window = QuietPanel(
            contentRect: NSRect(x: -4000, y: -4000, width: width, height: 400),
            styleMask: [.titled, .resizable, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        return window
    }

    private func makeDragRows(_ count: Int) -> [Session] {
        (0..<count).map { index in
            Session(
                id: "s\(index)",
                source: .codex,
                startTime: Date(timeIntervalSinceNow: -Double(index + 2) * 3600),
                endTime: Date(timeIntervalSinceNow: -Double(index + 1) * 3600),
                model: nil,
                filePath: "/tmp/s\(index).jsonl",
                eventCount: 4,
                events: [],
                cwd: "/tmp/DemoRepo",
                repoName: "DemoRepo",
                lightweightTitle: "Session row \(index)"
            )
        }
    }

    private func findDragTable(in root: NSView) -> NSTableView? {
        if let table = root as? NSTableView { return table }
        return root.subviews.lazy.compactMap { self.findDragTable(in: $0) }.first
    }

    private func pumpEvents(_ seconds: TimeInterval) {
        let deadline = Date(timeIntervalSinceNow: seconds)
        while Date() < deadline {
            if let event = NSApp.nextEvent(
                matching: .any,
                until: min(deadline, Date(timeIntervalSinceNow: 0.01)),
                inMode: .default,
                dequeue: true
            ) {
                NSApp.sendEvent(event)
            }
        }
    }

    private func postMouse(_ type: NSEvent.EventType, x: CGFloat, in header: NSTableHeaderView) throws {
        let event = try XCTUnwrap(NSEvent.mouseEvent(
            with: type,
            location: header.convert(NSPoint(x: x, y: header.bounds.midY), to: nil),
            modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: try XCTUnwrap(header.window).windowNumber,
            context: nil,
            eventNumber: 1,
            clickCount: 1,
            pressure: type == .leftMouseUp ? 0 : 1
        ))
        NSApp.postEvent(event, atStart: false)
    }

    /// AppKit can run its own event loop during a drag, so every step is scheduled up front.
    private func run(_ steps: [() throws -> Void]) {
        for (index, step) in steps.enumerated() {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.03 * Double(index + 1)) {
                do { try step() } catch { XCTFail("Drag step \(index) failed: \(error)") }
            }
        }
        pumpEvents(0.03 * Double(steps.count) + 0.5)
    }
}
