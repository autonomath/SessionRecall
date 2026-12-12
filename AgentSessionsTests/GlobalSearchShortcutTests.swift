import AppKit
import Carbon.HIToolbox
import XCTest
@testable import AgentSessions

@MainActor
final class GlobalSearchShortcutTests: XCTestCase {
    private final class MockHotKeyRegistrar: GlobalHotKeyRegistering {
        var registeredShortcuts: [GlobalSearchShortcut] = []
        var unregisterCount = 0
        var nextStatus: OSStatus = noErr
        private var currentTrigger: (@MainActor () -> Void)?

        func register(shortcut: GlobalSearchShortcut, onTrigger: @escaping @MainActor () -> Void) -> OSStatus {
            registeredShortcuts.append(shortcut)
            if nextStatus == noErr {
                currentTrigger = onTrigger
            } else {
                currentTrigger = nil
            }
            return nextStatus
        }

        func unregister() {
            unregisterCount += 1
            currentTrigger = nil
        }

        func simulateHotKeyPress() {
            currentTrigger?()
        }
    }

    private var suiteName: String!
    private var defaults: UserDefaults!

    override func setUp() {
        super.setUp()
        suiteName = "GlobalSearchShortcutTests-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
        defaults.removePersistentDomain(forName: suiteName)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        defaults = nil
        suiteName = nil
        super.tearDown()
    }

    func testDefaultShortcutUsesRWithModifiers() {
        let shortcut = GlobalSearchShortcut.defaultShortcut
        XCTAssertEqual(shortcut.keyCode, UInt32(kVK_ANSI_R))
        XCTAssertEqual(shortcut.carbonModifiers, UInt32(controlKey | optionKey | cmdKey))
        XCTAssertEqual(shortcut.displayString, "⌃⌥⌘R")
    }

    func testStoreReturnsDefaultWhenUnset() {
        XCTAssertEqual(GlobalSearchShortcutStore.load(defaults: defaults), .defaultShortcut)
    }

    func testStorePersistsExplicitlyClearedShortcutAcrossLoads() {
        GlobalSearchShortcutStore.save(nil, defaults: defaults)
        XCTAssertNil(GlobalSearchShortcutStore.load(defaults: defaults))
    }

    func testStoreRoundTripsCustomShortcut() {
        let custom = GlobalSearchShortcut(
            keyCode: UInt32(kVK_Space),
            carbonModifiers: UInt32(controlKey | optionKey)
        )
        GlobalSearchShortcutStore.save(custom, defaults: defaults)
        XCTAssertEqual(GlobalSearchShortcutStore.load(defaults: defaults), custom)
    }

    func testShortcutValidationRequiresPrimaryModifierForNonFunctionKeys() {
        XCTAssertFalse(GlobalSearchShortcut.isValid(keyCode: UInt32(kVK_ANSI_R), carbonModifiers: 0))
        XCTAssertFalse(GlobalSearchShortcut.isValid(keyCode: UInt32(kVK_ANSI_R), carbonModifiers: UInt32(shiftKey)))
        XCTAssertFalse(GlobalSearchShortcut.isValid(keyCode: UInt32(kVK_Command), carbonModifiers: UInt32(cmdKey)))

        XCTAssertTrue(GlobalSearchShortcut.isValid(keyCode: UInt32(kVK_ANSI_R), carbonModifiers: UInt32(controlKey)))
        XCTAssertTrue(GlobalSearchShortcut.isValid(keyCode: UInt32(kVK_ANSI_R), carbonModifiers: UInt32(optionKey | cmdKey)))
        XCTAssertTrue(GlobalSearchShortcut.isValid(keyCode: UInt32(kVK_F5), carbonModifiers: 0))
    }

    func testDisplayStringOrdersModifiersCanonically() {
        let shortcut = GlobalSearchShortcut(
            keyCode: UInt32(kVK_Space),
            carbonModifiers: UInt32(cmdKey | shiftKey | optionKey | controlKey)
        )
        XCTAssertEqual(shortcut.displayString, "⌃⌥⇧⌘Space")

        let fKey = GlobalSearchShortcut(
            keyCode: UInt32(kVK_F12),
            carbonModifiers: UInt32(optionKey)
        )
        XCTAssertEqual(fKey.displayString, "⌥F12")
    }

    func testCarbonModifiersFromNSEventFlags() {
        let flags: NSEvent.ModifierFlags = [.command, .control, .shift, .capsLock]
        let carbon = GlobalSearchShortcut.carbonModifiers(from: flags)
        XCTAssertEqual(carbon, UInt32(cmdKey | controlKey | shiftKey))
    }

    func testControllerRegistersDefaultAndFiresTrigger() {
        let registrar = MockHotKeyRegistrar()
        let controller = GlobalSearchShortcutController(
            defaults: defaults,
            registrar: registrar,
            isTestEnvironment: false
        )

        var triggerCount = 0
        controller.start { triggerCount += 1 }

        XCTAssertEqual(registrar.registeredShortcuts, [.defaultShortcut])
        XCTAssertFalse(controller.registrationFailed)

        registrar.simulateHotKeyPress()
        XCTAssertEqual(triggerCount, 1)
    }

    func testControllerSuspendAndResumeDuringRecording() {
        let registrar = MockHotKeyRegistrar()
        let controller = GlobalSearchShortcutController(
            defaults: defaults,
            registrar: registrar,
            isTestEnvironment: false
        )
        controller.start {}
        XCTAssertEqual(registrar.registeredShortcuts.count, 1)

        controller.setSuspended(true)
        XCTAssertEqual(registrar.unregisterCount, 1)

        controller.setSuspended(false)
        XCTAssertEqual(registrar.registeredShortcuts.count, 2)
        XCTAssertEqual(registrar.registeredShortcuts.last, .defaultShortcut)
    }

    func testControllerClearAndResetPersistence() {
        let registrar = MockHotKeyRegistrar()
        let controller = GlobalSearchShortcutController(
            defaults: defaults,
            registrar: registrar,
            isTestEnvironment: false
        )
        controller.start {}

        controller.setShortcut(nil)
        XCTAssertNil(controller.shortcut)
        XCTAssertNil(GlobalSearchShortcutStore.load(defaults: defaults))
        XCTAssertEqual(registrar.unregisterCount, 1)

        controller.resetToDefault()
        XCTAssertEqual(controller.shortcut, .defaultShortcut)
        XCTAssertEqual(GlobalSearchShortcutStore.load(defaults: defaults), .defaultShortcut)
        XCTAssertEqual(registrar.registeredShortcuts.last, .defaultShortcut)
    }

    func testControllerReportsRegistrationFailure() {
        let registrar = MockHotKeyRegistrar()
        registrar.nextStatus = OSStatus(eventHotKeyExistsErr)
        let controller = GlobalSearchShortcutController(
            defaults: defaults,
            registrar: registrar,
            isTestEnvironment: false
        )
        controller.start {}
        XCTAssertTrue(controller.registrationFailed)

        controller.setShortcut(nil)
        XCTAssertFalse(controller.registrationFailed)
    }

    func testPendingSearchFocusConsumesOnce() {
        _ = AppWindowRouter.consumePendingSearchFocus()
        XCTAssertFalse(AppWindowRouter.consumePendingSearchFocus())
    }
}

final class SearchFieldKeyboardPolicyTests: XCTestCase {
    func testNextSelectionEmptyReturnsNil() {
        XCTAssertNil(SearchFieldKeyboardPolicy.nextSelection(in: [], currentSelectionID: nil, delta: 1))
        XCTAssertNil(SearchFieldKeyboardPolicy.nextSelection(in: [], currentSelectionID: "a", delta: -1))
    }

    func testNextSelectionStepsDownAndUpAndClampsAtBounds() {
        let rows = ["a", "b", "c"]

        let firstDown = SearchFieldKeyboardPolicy.nextSelection(in: rows, currentSelectionID: nil, delta: 1)
        XCTAssertEqual(firstDown?.id, "a")
        XCTAssertEqual(firstDown?.index, 0)

        let secondDown = SearchFieldKeyboardPolicy.nextSelection(in: rows, currentSelectionID: "a", delta: 1)
        XCTAssertEqual(secondDown?.id, "b")
        XCTAssertEqual(secondDown?.index, 1)

        let clampedDown = SearchFieldKeyboardPolicy.nextSelection(in: rows, currentSelectionID: "c", delta: 1)
        XCTAssertEqual(clampedDown?.id, "c")
        XCTAssertEqual(clampedDown?.index, 2)

        let stepUp = SearchFieldKeyboardPolicy.nextSelection(in: rows, currentSelectionID: "c", delta: -1)
        XCTAssertEqual(stepUp?.id, "b")
        XCTAssertEqual(stepUp?.index, 1)

        let clampedUp = SearchFieldKeyboardPolicy.nextSelection(in: rows, currentSelectionID: "a", delta: -1)
        XCTAssertEqual(clampedUp?.id, "a")
        XCTAssertEqual(clampedUp?.index, 0)
    }

    func testNextSelectionWithMissingSelectionFallsBackToEnds() {
        let rows = ["a", "b", "c"]

        let down = SearchFieldKeyboardPolicy.nextSelection(in: rows, currentSelectionID: "stale", delta: 1)
        XCTAssertEqual(down?.id, "a")
        XCTAssertEqual(down?.index, 0)

        let up = SearchFieldKeyboardPolicy.nextSelection(in: rows, currentSelectionID: "stale", delta: -1)
        XCTAssertEqual(up?.id, "c")
        XCTAssertEqual(up?.index, 2)
    }

    func testReturnActionOpensSelectedWhenQueryIsCurrentAndRowIsOpenable() {
        XCTAssertEqual(
            SearchFieldKeyboardPolicy.returnAction(
                fieldText: "airtag",
                appliedQuery: "airtag",
                hasOpenableRow: true,
                forceDeepSearch: false
            ),
            .openSelected
        )

        // Works with trailing whitespace or empty query too (browsing recent chats).
        XCTAssertEqual(
            SearchFieldKeyboardPolicy.returnAction(
                fieldText: "airtag ",
                appliedQuery: "airtag",
                hasOpenableRow: true,
                forceDeepSearch: false
            ),
            .openSelected
        )
        XCTAssertEqual(
            SearchFieldKeyboardPolicy.returnAction(
                fieldText: "",
                appliedQuery: "",
                hasOpenableRow: true,
                forceDeepSearch: false
            ),
            .openSelected
        )
    }

    func testReturnActionRunsSearchWhenTypingNotFlushedOrNoOpenableRowOrShiftHeld() {
        // Pending typed text not yet flushed past the typing pause.
        XCTAssertEqual(
            SearchFieldKeyboardPolicy.returnAction(
                fieldText: "airtag desk",
                appliedQuery: "airtag",
                hasOpenableRow: true,
                forceDeepSearch: false
            ),
            .runSearch
        )

        // No openable match currently shown.
        XCTAssertEqual(
            SearchFieldKeyboardPolicy.returnAction(
                fieldText: "obscure",
                appliedQuery: "obscure",
                hasOpenableRow: false,
                forceDeepSearch: false
            ),
            .runSearch
        )

        // Shift+Return always forces a deep search.
        XCTAssertEqual(
            SearchFieldKeyboardPolicy.returnAction(
                fieldText: "airtag",
                appliedQuery: "airtag",
                hasOpenableRow: true,
                forceDeepSearch: true
            ),
            .runSearch
        )
    }
}
