import Foundation
import Combine
import SwiftUI

/// Tracks visibility, ordering, and widths for session table columns and persists preferences.
final class ColumnVisibilityStore: ObservableObject {
    enum Column: String, CaseIterable, Identifiable {
        case star
        case source
        case title
        case modified
        case project
        case messages
        case size

        struct WidthSpec: Equatable {
            let min: CGFloat
            let ideal: CGFloat
            let max: CGFloat
        }

        var id: String { rawValue }
        var customizationID: String { rawValue }

        /// Primary UserDefaults key persisted for backward compatibility.
        var defaultsKey: String {
            switch self {
            case .star: return PreferencesKey.Unified.showStarColumn
            case .source: return PreferencesKey.Unified.showSourceColumn
            case .title: return "ShowTitleColumn"
            case .modified: return "ShowModifiedColumn"
            case .project: return "ShowProjectColumn"
            case .messages: return "ShowMsgsColumn"
            case .size: return PreferencesKey.Unified.showSizeColumn
            }
        }

        /// Legacy keys consulted on migration if `defaultsKey` is unset, and mirrored on write.
        var legacyDefaultsKeys: [String] {
            switch self {
            case .size: return ["ShowSizeColumn"]
            default: return []
            }
        }

        /// Localized header text matching `TableColumn` titles in `UnifiedSessionsView`.
        var headerTitle: String {
            switch self {
            case .star: return "★"
            case .source: return String(localized: "Agent")
            case .title: return String(localized: "Session")
            case .modified: return String(localized: "Date")
            case .project: return String(localized: "Project")
            case .messages: return String(localized: "Msgs")
            case .size: return String(localized: "Size")
            }
        }

        func widthSpec(modifiedDisplay: SessionIndexer.ModifiedDisplay = .relative) -> WidthSpec {
            switch self {
            case .star:
                return WidthSpec(min: 24, ideal: 24, max: 64)
            case .source:
                return WidthSpec(min: 24, ideal: 96, max: 240)
            case .title:
                return WidthSpec(min: 60, ideal: 320, max: 10_000)
            case .modified:
                switch modifiedDisplay {
                case .relative:
                    return WidthSpec(min: 24, ideal: 76, max: 280)
                case .absolute:
                    return WidthSpec(min: 24, ideal: 136, max: 280)
                }
            case .project:
                return WidthSpec(min: 24, ideal: 112, max: 500)
            case .messages:
                return WidthSpec(min: 24, ideal: 44, max: 160)
            case .size:
                return WidthSpec(min: 24, ideal: 50, max: 180)
            }
        }

        static func fromHeaderTitle(_ title: String) -> Column? {
            allCases.first { $0.headerTitle == title }
        }

        /// Selects the flexible column that expands and shrinks with the table viewport
        /// so the rightmost visible column remains anchored to the trailing edge.
        /// Prefers `Session` (`.title`), falling back to `Project` and then the rightmost
        /// visible column if `Session` is hidden.
        static func flexibleColumn(in visibleColumns: [Column]) -> Column? {
            if visibleColumns.contains(.title) { return .title }
            if visibleColumns.contains(.project) { return .project }
            return visibleColumns.last
        }
    }

    private let defaults: UserDefaults
    private var isApplyingState = false
    private var lastPersistedCustomizationData: Data?
    private var savedWidths: [Column: CGFloat]

    /// Native SwiftUI column order/visibility customization. Stored non-`@Published` so
    /// live width drags never trigger full view-tree recomputation; external programmatic
    /// mutations bump `customizationRevision` instead.
    private(set) var tableCustomization: TableColumnCustomization<Session>

    @Published var showStarColumn: Bool {
        didSet { handlePublishedVisibilityDidSet(column: .star, oldValue: oldValue, newValue: showStarColumn) }
    }
    @Published var showSourceColumn: Bool {
        didSet { handlePublishedVisibilityDidSet(column: .source, oldValue: oldValue, newValue: showSourceColumn) }
    }
    @Published var showTitleColumn: Bool {
        didSet { handlePublishedVisibilityDidSet(column: .title, oldValue: oldValue, newValue: showTitleColumn) }
    }
    @Published var showModifiedColumn: Bool {
        didSet { handlePublishedVisibilityDidSet(column: .modified, oldValue: oldValue, newValue: showModifiedColumn) }
    }
    @Published var showProjectColumn: Bool {
        didSet { handlePublishedVisibilityDidSet(column: .project, oldValue: oldValue, newValue: showProjectColumn) }
    }
    @Published var showMsgsColumn: Bool {
        didSet { handlePublishedVisibilityDidSet(column: .messages, oldValue: oldValue, newValue: showMsgsColumn) }
    }
    @Published var showSizeColumn: Bool {
        didSet { handlePublishedVisibilityDidSet(column: .size, oldValue: oldValue, newValue: showSizeColumn) }
    }

    /// Bumped whenever any column's visibility changes.
    @Published private(set) var changeToken: UUID = UUID()
    /// Bumped when `tableCustomization` changes outside the `Table` binding (Settings,
    /// View menu, last-column revert, or reset) so `Table` applies the update in place.
    @Published private(set) var customizationRevision: Int = 0
    /// Bumped only on explicit reset so `UnifiedSessionsView` rebuilds the `Table`
    /// with default column order and default ideal widths.
    @Published private(set) var layoutResetToken: UUID = UUID()

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.savedWidths = Self.loadSavedWidths(from: defaults)

        var loadedCustomization: TableColumnCustomization<Session>
        var initialVisibility: [Column: Bool] = [:]

        if let data = defaults.data(forKey: PreferencesKey.Unified.tableColumnCustomization),
           let decoded = try? JSONDecoder().decode(TableColumnCustomization<Session>.self, from: data) {
            loadedCustomization = decoded
            lastPersistedCustomizationData = data
            for column in Column.allCases {
                initialVisibility[column] = (decoded[visibility: column.customizationID] != .hidden)
            }
        } else {
            loadedCustomization = TableColumnCustomization<Session>()
            for column in Column.allCases {
                let visible = Self.initialLegacyValue(for: column, defaults: defaults, fallback: true)
                initialVisibility[column] = visible
                if !visible {
                    loadedCustomization[visibility: column.customizationID] = .hidden
                }
            }
        }

        // Guarantee at least one column is visible even if all persisted keys were false.
        if !initialVisibility.values.contains(true) {
            initialVisibility[.title] = true
            loadedCustomization[visibility: Column.title.customizationID] = .visible
        }

        self.tableCustomization = loadedCustomization
        self.showStarColumn = initialVisibility[.star] ?? true
        self.showSourceColumn = initialVisibility[.source] ?? true
        self.showTitleColumn = initialVisibility[.title] ?? true
        self.showModifiedColumn = initialVisibility[.modified] ?? true
        self.showProjectColumn = initialVisibility[.project] ?? true
        self.showMsgsColumn = initialVisibility[.messages] ?? true
        self.showSizeColumn = initialVisibility[.size] ?? true
    }

    var visibleColumnCount: Int {
        Column.allCases.reduce(into: 0) { count, column in
            if isVisible(column) { count += 1 }
        }
    }

    func isVisible(_ column: Column) -> Bool {
        switch column {
        case .star: return showStarColumn
        case .source: return showSourceColumn
        case .title: return showTitleColumn
        case .modified: return showModifiedColumn
        case .project: return showProjectColumn
        case .messages: return showMsgsColumn
        case .size: return showSizeColumn
        }
    }

    /// Returns `false` only when `column` is the last remaining visible column.
    func canToggleOff(_ column: Column) -> Bool {
        !isVisible(column) || visibleColumnCount > 1
    }

    func binding(for column: Column) -> Binding<Bool> {
        Binding(
            get: { self.isVisible(column) },
            set: { self.setVisible($0, for: column) }
        )
    }

    func setVisible(_ visible: Bool, for column: Column) {
        switch column {
        case .star: showStarColumn = visible
        case .source: showSourceColumn = visible
        case .title: showTitleColumn = visible
        case .modified: showModifiedColumn = visible
        case .project: showProjectColumn = visible
        case .messages: showMsgsColumn = visible
        case .size: showSizeColumn = visible
        }
    }

    /// Called by the `Table`'s `columnCustomization` binding when the user drags headers,
    /// resizes columns, or toggles visibility from the column header context menu.
    func applyTableCustomization(_ next: TableColumnCustomization<Session>) {
        var adjusted = next
        let nextVisibleCount = Column.allCases.reduce(into: 0) { count, column in
            if adjusted[visibility: column.customizationID] != .hidden { count += 1 }
        }
        var revertedLastColumn = false
        if nextVisibleCount == 0 {
            let keep = Column.allCases.filter { isVisible($0) }
            for column in (keep.isEmpty ? [Column.title] : keep) {
                adjusted[visibility: column.customizationID] = .visible
            }
            revertedLastColumn = true
        }

        tableCustomization = adjusted
        persistTableCustomization()

        var visibilityChanged = false
        isApplyingState = true
        for column in Column.allCases {
            let visible = adjusted[visibility: column.customizationID] != .hidden
            if isVisible(column) != visible {
                setPublishedVisibility(visible, for: column)
                writeLegacyDefaults(visible, for: column)
                visibilityChanged = true
            }
        }
        isApplyingState = false

        if revertedLastColumn {
            customizationRevision &+= 1
        }
        if visibilityChanged {
            notifyChange()
        }
    }

    func savedWidth(for column: Column) -> CGFloat? {
        savedWidths[column]
    }

    func effectiveWidth(
        for column: Column,
        modifiedDisplay: SessionIndexer.ModifiedDisplay = .relative
    ) -> CGFloat {
        let spec = column.widthSpec(modifiedDisplay: modifiedDisplay)
        if let saved = savedWidths[column] {
            return min(max(saved, spec.min), spec.max)
        }
        return spec.ideal
    }

    func recordUserWidth(_ width: CGFloat, for column: Column) {
        guard width.isFinite else { return }
        let spec = column.widthSpec()
        let clamped = min(max(width, spec.min), spec.max)
        if let existing = savedWidths[column], abs(existing - clamped) < 0.5 {
            return
        }
        savedWidths[column] = clamped
        persistSavedWidths()
    }

    /// Reset visibility, order, and widths back to defaults without removing other preferences.
    func restoreDefaults() {
        savedWidths.removeAll()
        defaults.removeObject(forKey: PreferencesKey.Unified.tableColumnWidths)
        defaults.removeObject(forKey: PreferencesKey.Unified.tableColumnCustomization)
        lastPersistedCustomizationData = nil
        tableCustomization = TableColumnCustomization<Session>()

        isApplyingState = true
        for column in Column.allCases {
            setPublishedVisibility(true, for: column)
            writeLegacyDefaults(true, for: column)
        }
        isApplyingState = false

        customizationRevision &+= 1
        layoutResetToken = UUID()
        notifyChange()
    }

    // MARK: - Private helpers

    private func handlePublishedVisibilityDidSet(column: Column, oldValue: Bool, newValue: Bool) {
        guard !isApplyingState, newValue != oldValue else { return }
        if !newValue && visibleColumnCount == 0 {
            isApplyingState = true
            setPublishedVisibility(true, for: column)
            isApplyingState = false
            return
        }
        writeLegacyDefaults(newValue, for: column)
        tableCustomization[visibility: column.customizationID] = newValue ? .visible : .hidden
        persistTableCustomization()
        customizationRevision &+= 1
        notifyChange()
    }

    private func setPublishedVisibility(_ visible: Bool, for column: Column) {
        switch column {
        case .star: showStarColumn = visible
        case .source: showSourceColumn = visible
        case .title: showTitleColumn = visible
        case .modified: showModifiedColumn = visible
        case .project: showProjectColumn = visible
        case .messages: showMsgsColumn = visible
        case .size: showSizeColumn = visible
        }
    }

    private func writeLegacyDefaults(_ visible: Bool, for column: Column) {
        defaults.set(visible, forKey: column.defaultsKey)
        for legacyKey in column.legacyDefaultsKeys {
            defaults.set(visible, forKey: legacyKey)
        }
    }

    private func persistTableCustomization() {
        guard let data = try? JSONEncoder().encode(tableCustomization) else { return }
        if data == lastPersistedCustomizationData { return }
        lastPersistedCustomizationData = data
        defaults.set(data, forKey: PreferencesKey.Unified.tableColumnCustomization)
    }

    private func persistSavedWidths() {
        var encoded: [String: Double] = [:]
        for (column, width) in savedWidths {
            encoded[column.rawValue] = Double(width)
        }
        defaults.set(encoded, forKey: PreferencesKey.Unified.tableColumnWidths)
    }

    private static func initialLegacyValue(
        for column: Column,
        defaults: UserDefaults,
        fallback: Bool
    ) -> Bool {
        if let value = defaults.object(forKey: column.defaultsKey) as? Bool {
            return value
        }
        for legacyKey in column.legacyDefaultsKeys {
            if let value = defaults.object(forKey: legacyKey) as? Bool {
                return value
            }
        }
        return fallback
    }

    private static func loadSavedWidths(from defaults: UserDefaults) -> [Column: CGFloat] {
        guard let raw = defaults.dictionary(forKey: PreferencesKey.Unified.tableColumnWidths) else {
            return migrateWidthsFromCustomization(in: defaults)
        }
        var result: [Column: CGFloat] = [:]
        for (key, value) in raw {
            guard let column = Column(rawValue: key) else { continue }
            let numeric: CGFloat?
            if let doubleValue = value as? Double {
                numeric = CGFloat(doubleValue)
            } else if let number = value as? NSNumber {
                numeric = CGFloat(number.doubleValue)
            } else {
                numeric = nil
            }
            guard let width = numeric, width.isFinite else { continue }
            let spec = column.widthSpec()
            result[column] = min(max(width, spec.min), spec.max)
        }
        return result
    }

    /// Best-effort one-time migration for preferences written before `NSOutlineView`'s
    /// column-resize notification was observed: reads non-default widths for non-flex
    /// columns from SwiftUI's encoded `TableColumnCustomization` when `tableColumnWidths`
    /// has not been persisted yet.
    private static func migrateWidthsFromCustomization(in defaults: UserDefaults) -> [Column: CGFloat] {
        guard defaults.object(forKey: PreferencesKey.Unified.tableColumnWidths) == nil,
              let data = defaults.data(forKey: PreferencesKey.Unified.tableColumnCustomization),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let entries = root["perColumnState"] as? [Any] else {
            return [:]
        }
        var result: [Column: CGFloat] = [:]
        var index = 0
        while index + 1 < entries.count {
            defer { index += 2 }
            guard let keyObj = entries[index] as? [String: Any],
                  let base = keyObj["base"] as? [String: Any],
                  let explicit = base["explicit"] as? [String: Any],
                  let id = explicit["_0"] as? String,
                  let column = Column(rawValue: id),
                  column != .title,
                  let stateObj = entries[index + 1] as? [String: Any],
                  let widthNumber = stateObj["currentWidth"] as? NSNumber else {
                continue
            }
            let width = CGFloat(widthNumber.doubleValue)
            guard width.isFinite else { continue }
            let defaultSpec = column.widthSpec(modifiedDisplay: .relative)
            let matchesDefault: Bool
            if column == .modified {
                let absoluteSpec = column.widthSpec(modifiedDisplay: .absolute)
                matchesDefault = abs(width - defaultSpec.ideal) < 1.0 || abs(width - absoluteSpec.ideal) < 1.0
            } else {
                matchesDefault = abs(width - defaultSpec.ideal) < 1.0
            }
            guard !matchesDefault else { continue }
            result[column] = min(max(width, defaultSpec.min), defaultSpec.max)
        }
        return result
    }

    private func notifyChange() {
        changeToken = UUID()
    }
}

/// Pure layout math for keeping the session table's rightmost visible column anchored
/// to the trailing edge of the list pane while `Session` expands and shrinks with width.
enum SessionTableColumnLayout {
    struct ColumnSpec: Equatable {
        let column: ColumnVisibilityStore.Column
        let minWidth: CGFloat
        let maxWidth: CGFloat
        let targetWidth: CGFloat
    }

    struct LiveColumn: Equatable {
        let column: ColumnVisibilityStore.Column
        let minWidth: CGFloat
        let maxWidth: CGFloat
        let currentWidth: CGFloat
    }

    struct UserResizeResolution: Equatable {
        let widthUpdates: [ColumnVisibilityStore.Column: CGFloat]
        let widthsToPersist: [ColumnVisibilityStore.Column: CGFloat]
        let needsDeferredRefit: Bool
    }

    /// Computes widths for all visible columns so their sum matches `availableColumnWidth`
    /// (anchoring the rightmost visible column to the trailing edge).
    ///
    /// - When `availableColumnWidth >= sum(nonFlex.targetWidth) + flex.minWidth`:
    ///   every non-flex column keeps its exact target width and `flexColumn` (`Session`)
    ///   absorbs all remaining width.
    /// - When `availableColumnWidth < sum(nonFlex.targetWidth) + flex.minWidth`:
    ///   `flexColumn` stays at `minWidth` and non-flex columns temporarily compress
    ///   proportionally toward their minimums without mutating persisted widths.
    static func solveWidths(
        specs: [ColumnSpec],
        flexColumn: ColumnVisibilityStore.Column,
        availableColumnWidth: CGFloat
    ) -> [ColumnVisibilityStore.Column: CGFloat] {
        guard !specs.isEmpty else { return [:] }
        guard let flexSpec = specs.first(where: { $0.column == flexColumn }) else {
            var fallback: [ColumnVisibilityStore.Column: CGFloat] = [:]
            for spec in specs {
                fallback[spec.column] = min(max(spec.targetWidth, spec.minWidth), spec.maxWidth)
            }
            return fallback
        }

        let nonFlex = specs.filter { $0.column != flexColumn }
        let clampedTargets: [(ColumnSpec, CGFloat)] = nonFlex.map { spec in
            (spec, min(max(spec.targetWidth, spec.minWidth), spec.maxWidth))
        }
        let nonFlexTargetSum = clampedTargets.reduce(CGFloat(0)) { $0 + $1.1 }
        let flexEffectiveMax = max(flexSpec.maxWidth, availableColumnWidth)

        var result: [ColumnVisibilityStore.Column: CGFloat] = [:]

        if availableColumnWidth >= nonFlexTargetSum + flexSpec.minWidth {
            for (spec, target) in clampedTargets {
                result[spec.column] = target
            }
            let remaining = availableColumnWidth - nonFlexTargetSum
            result[flexColumn] = min(max(remaining, flexSpec.minWidth), flexEffectiveMax)
            return result
        }

        result[flexColumn] = flexSpec.minWidth
        let nonFlexBudget = availableColumnWidth - flexSpec.minWidth
        let nonFlexMinSum = clampedTargets.reduce(CGFloat(0)) { $0 + $1.0.minWidth }

        if nonFlexBudget <= nonFlexMinSum || nonFlexTargetSum <= nonFlexMinSum {
            for (spec, _) in clampedTargets {
                result[spec.column] = spec.minWidth
            }
            return result
        }

        let totalSlack = nonFlexTargetSum - nonFlexMinSum
        let remainingSlack = nonFlexBudget - nonFlexMinSum
        let ratio = remainingSlack / totalSlack
        for (spec, target) in clampedTargets {
            let slack = target - spec.minWidth
            result[spec.column] = spec.minWidth + slack * ratio
        }
        return result
    }

    /// Widths to show while a column divider is being dragged, so the list looks the same during
    /// the drag as after it, with the rightmost column ending at the trailing edge.
    ///
    /// Always solves from the widths at the start of the drag. Moving the pointer back therefore
    /// restores every column, whatever happened in between.
    static func solveLiveResize(
        startColumns: [LiveColumn],
        resizedColumn: ColumnVisibilityStore.Column,
        proposedWidth: CGFloat,
        flexColumn: ColumnVisibilityStore.Column,
        startGap: CGFloat
    ) -> [ColumnVisibilityStore.Column: CGFloat] {
        var widths = Dictionary(uniqueKeysWithValues: startColumns.map { ($0.column, $0.currentWidth) })
        guard let resizedIndex = startColumns.firstIndex(where: { $0.column == resizedColumn }),
              let flex = startColumns.first(where: { $0.column == flexColumn }) else {
            return widths
        }
        let start = startColumns[resizedIndex]
        let proposed = min(max(proposedWidth, start.minWidth), max(start.maxWidth, start.currentWidth))

        // The rightmost column's outer edge is the trailing edge, so it grows and shrinks at its
        // leading edge and the flex column takes the difference.
        if resizedIndex == startColumns.count - 1 {
            guard resizedColumn != flexColumn else { return widths }
            let room = max(0, flex.currentWidth + startGap - flex.minWidth)
            let delta = min(proposed - start.currentWidth, room)
            widths[resizedColumn] = start.currentWidth + delta
            widths[flexColumn] = max(flex.minWidth, flex.currentWidth + startGap - delta)
            return widths
        }

        widths[resizedColumn] = proposed
        var columns = startColumns
        columns[resizedIndex] = LiveColumn(
            column: start.column,
            minWidth: start.minWidth,
            maxWidth: start.maxWidth,
            currentWidth: proposed
        )
        let resolution = solveUserResize(
            columns: columns,
            resizedColumn: resizedColumn,
            oldWidth: start.currentWidth,
            flexColumn: flexColumn,
            trailingGap: startGap - (proposed - start.currentWidth)
        )
        widths.merge(resolution.widthUpdates) { _, updated in updated }
        return widths
    }

    /// Resolves a manual column divider drag so the rightmost column stays anchored to
    /// the trailing edge without moving any column to the left of the dragged divider.
    static func solveUserResize(
        columns: [LiveColumn],
        resizedColumn: ColumnVisibilityStore.Column,
        oldWidth: CGFloat,
        flexColumn: ColumnVisibilityStore.Column,
        trailingGap: CGFloat
    ) -> UserResizeResolution {
        guard let resizedIndex = columns.firstIndex(where: { $0.column == resizedColumn }),
              let flexIndex = columns.firstIndex(where: { $0.column == flexColumn }) else {
            return UserResizeResolution(widthUpdates: [:], widthsToPersist: [:], needsDeferredRefit: false)
        }

        let resized = columns[resizedIndex]
        let delta = resized.currentWidth - oldWidth

        // Rightmost column resized directly: defer refit until drag completes so we
        // don't shift its leading edge under the cursor while dragging.
        if resizedIndex == columns.count - 1 {
            if resizedColumn == flexColumn {
                return UserResizeResolution(widthUpdates: [:], widthsToPersist: [:], needsDeferredRefit: true)
            }
            return UserResizeResolution(
                widthUpdates: [:],
                widthsToPersist: [resizedColumn: resized.currentWidth],
                needsDeferredRefit: true
            )
        }

        // Resized a column to the left of the flex column: flex absorbs the delta.
        if resizedIndex < flexIndex {
            let flex = columns[flexIndex]
            let flexEffectiveMax = max(flex.maxWidth, flex.currentWidth + max(trailingGap, 0))
            let desiredFlex = flex.currentWidth + trailingGap
            let clampedFlex = min(max(desiredFlex, flex.minWidth), flexEffectiveMax)
            let flexDelta = clampedFlex - flex.currentWidth
            let remainingGap = trailingGap - flexDelta

            var updates: [ColumnVisibilityStore.Column: CGFloat] = [:]
            if abs(flexDelta) > 0.01 {
                updates[flexColumn] = clampedFlex
            }

            var finalResizedWidth = resized.currentWidth
            if remainingGap < -0.01 && delta > 0 {
                let rollback = min(delta, -remainingGap)
                finalResizedWidth = max(resized.minWidth, resized.currentWidth - rollback)
                if abs(finalResizedWidth - resized.currentWidth) > 0.01 {
                    updates[resizedColumn] = finalResizedWidth
                }
            }

            return UserResizeResolution(
                widthUpdates: updates,
                widthsToPersist: [resizedColumn: finalResizedWidth],
                needsDeferredRefit: false
            )
        }

        // Resized the flex column itself or a column to its right (with neighbors further
        // right): trailing neighbors absorb the delta sequentially so the rightmost edge
        // stays pinned and the dragged divider tracks the cursor 1:1.
        var remainingGap = trailingGap
        var updates: [ColumnVisibilityStore.Column: CGFloat] = [:]
        var persist: [ColumnVisibilityStore.Column: CGFloat] = [:]

        for index in (resizedIndex + 1)..<columns.count {
            let neighbor = columns[index]
            let desired = neighbor.currentWidth + remainingGap
            let clamped = min(max(desired, neighbor.minWidth), neighbor.maxWidth)
            let applied = clamped - neighbor.currentWidth
            if abs(applied) > 0.01 {
                updates[neighbor.column] = clamped
                if neighbor.column != flexColumn {
                    persist[neighbor.column] = clamped
                }
                remainingGap -= applied
            }
            if abs(remainingGap) <= 0.01 { break }
        }

        var finalResizedWidth = resized.currentWidth
        if remainingGap < -0.01 && delta > 0 {
            let rollback = min(delta, -remainingGap)
            finalResizedWidth = max(resized.minWidth, resized.currentWidth - rollback)
            if abs(finalResizedWidth - resized.currentWidth) > 0.01 {
                updates[resizedColumn] = finalResizedWidth
            }
        } else if remainingGap > 0.01 && delta < 0 {
            let rollback = min(-delta, remainingGap)
            let resizedMax = (resizedColumn == flexColumn)
                ? max(resized.maxWidth, resized.currentWidth + rollback)
                : resized.maxWidth
            finalResizedWidth = min(resizedMax, resized.currentWidth + rollback)
            if abs(finalResizedWidth - resized.currentWidth) > 0.01 {
                updates[resizedColumn] = finalResizedWidth
            }
        }

        if resizedColumn != flexColumn {
            persist[resizedColumn] = finalResizedWidth
        }

        return UserResizeResolution(
            widthUpdates: updates,
            widthsToPersist: persist,
            needsDeferredRefit: false
        )
    }
}
