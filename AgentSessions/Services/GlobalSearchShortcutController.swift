import AppKit
import Carbon.HIToolbox
import Combine
import Foundation

/// A system-wide keyboard shortcut represented as a Carbon virtual key code and modifier mask.
struct GlobalSearchShortcut: Codable, Equatable, Sendable {
    let keyCode: UInt32
    let carbonModifiers: UInt32

    /// Default system-wide shortcut: ⌃⌥⌘R (R for Recall).
    static let defaultShortcut = GlobalSearchShortcut(
        keyCode: UInt32(kVK_ANSI_R),
        carbonModifiers: UInt32(controlKey | optionKey | cmdKey)
    )

    static let supportedCarbonModifiersMask: UInt32 = UInt32(controlKey | optionKey | shiftKey | cmdKey)
    static let requiredPrimaryModifiersMask: UInt32 = UInt32(controlKey | optionKey | cmdKey)

    init(keyCode: UInt32, carbonModifiers: UInt32) {
        self.keyCode = keyCode
        self.carbonModifiers = carbonModifiers & Self.supportedCarbonModifiersMask
    }

    /// Creates a validated shortcut from an AppKit key-down event.
    /// Returns `nil` for bare modifier presses or unmodified non-function keys.
    init?(event: NSEvent) {
        let keyCode = UInt32(event.keyCode)
        let modifiers = Self.carbonModifiers(from: event.modifierFlags)
        guard Self.isValid(keyCode: keyCode, carbonModifiers: modifiers) else {
            return nil
        }
        self.init(keyCode: keyCode, carbonModifiers: modifiers)
    }

    static func isValid(keyCode: UInt32, carbonModifiers: UInt32) -> Bool {
        guard !isModifierOnlyKey(keyCode) else { return false }
        let normalized = carbonModifiers & supportedCarbonModifiersMask
        if isFunctionKey(keyCode) {
            return true
        }
        return (normalized & requiredPrimaryModifiersMask) != 0
    }

    static func carbonModifiers(from flags: NSEvent.ModifierFlags) -> UInt32 {
        let relevant = flags.intersection(.deviceIndependentFlagsMask)
        var mask: UInt32 = 0
        if relevant.contains(.control) { mask |= UInt32(controlKey) }
        if relevant.contains(.option)  { mask |= UInt32(optionKey) }
        if relevant.contains(.shift)   { mask |= UInt32(shiftKey) }
        if relevant.contains(.command) { mask |= UInt32(cmdKey) }
        return mask
    }

    static func modifierSymbols(for carbonModifiers: UInt32) -> String {
        var result = ""
        if (carbonModifiers & UInt32(controlKey)) != 0 { result += "⌃" }
        if (carbonModifiers & UInt32(optionKey)) != 0  { result += "⌥" }
        if (carbonModifiers & UInt32(shiftKey)) != 0   { result += "⇧" }
        if (carbonModifiers & UInt32(cmdKey)) != 0     { result += "⌘" }
        return result
    }

    var displayString: String {
        Self.modifierSymbols(for: carbonModifiers) + Self.keyLabel(for: keyCode)
    }

    static func isModifierOnlyKey(_ keyCode: UInt32) -> Bool {
        switch Int(keyCode) {
        case kVK_Command, kVK_RightCommand,
             kVK_Shift, kVK_RightShift,
             kVK_CapsLock,
             kVK_Option, kVK_RightOption,
             kVK_Control, kVK_RightControl,
             kVK_Function:
            return true
        default:
            return false
        }
    }

    static func isFunctionKey(_ keyCode: UInt32) -> Bool {
        switch Int(keyCode) {
        case kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5,
             kVK_F6, kVK_F7, kVK_F8, kVK_F9, kVK_F10,
             kVK_F11, kVK_F12, kVK_F13, kVK_F14, kVK_F15,
             kVK_F16, kVK_F17, kVK_F18, kVK_F19, kVK_F20:
            return true
        default:
            return false
        }
    }

    static func keyLabel(for keyCode: UInt32) -> String {
        if let special = specialKeyLabels[Int(keyCode)] {
            return special
        }
        if let translated = translateKeyCode(keyCode) {
            return translated
        }
        if let fallback = fallbackANSIKeyLabels[Int(keyCode)] {
            return fallback
        }
        return "Key \(keyCode)"
    }

    private static func translateKeyCode(_ keyCode: UInt32) -> String? {
        guard let inputSource = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
              let rawLayout = TISGetInputSourceProperty(inputSource, kTISPropertyUnicodeKeyLayoutData) else {
            return nil
        }
        let layoutData = unsafeBitCast(rawLayout, to: CFData.self)
        guard let bytes = CFDataGetBytePtr(layoutData) else { return nil }
        let keyboardLayout = UnsafeRawPointer(bytes).assumingMemoryBound(to: UCKeyboardLayout.self)

        var deadKeyState: UInt32 = 0
        var chars = [UniChar](repeating: 0, count: 4)
        var actualLength: Int = 0
        let status = UCKeyTranslate(
            keyboardLayout,
            UInt16(keyCode),
            UInt16(kUCKeyActionDisplay),
            0,
            UInt32(LMGetKbdType()),
            OptionBits(kUCKeyTranslateNoDeadKeysBit),
            &deadKeyState,
            chars.count,
            &actualLength,
            &chars
        )
        guard status == noErr, actualLength > 0 else { return nil }
        let raw = String(utf16CodeUnits: chars, count: actualLength)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return nil }
        return raw.uppercased()
    }

    private static let specialKeyLabels: [Int: String] = [
        kVK_Space: "Space",
        kVK_Return: "↩",
        kVK_ANSI_KeypadEnter: "⌤",
        kVK_Tab: "⇥",
        kVK_Delete: "⌫",
        kVK_ForwardDelete: "⌦",
        kVK_Escape: "⎋",
        kVK_LeftArrow: "←",
        kVK_RightArrow: "→",
        kVK_UpArrow: "↑",
        kVK_DownArrow: "↓",
        kVK_Home: "↖",
        kVK_End: "↘",
        kVK_PageUp: "⇞",
        kVK_PageDown: "⇟",
        kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5",
        kVK_F6: "F6", kVK_F7: "F7", kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10",
        kVK_F11: "F11", kVK_F12: "F12", kVK_F13: "F13", kVK_F14: "F14", kVK_F15: "F15",
        kVK_F16: "F16", kVK_F17: "F17", kVK_F18: "F18", kVK_F19: "F19", kVK_F20: "F20",
    ]

    private static let fallbackANSIKeyLabels: [Int: String] = [
        kVK_ANSI_A: "A", kVK_ANSI_B: "B", kVK_ANSI_C: "C", kVK_ANSI_D: "D",
        kVK_ANSI_E: "E", kVK_ANSI_F: "F", kVK_ANSI_G: "G", kVK_ANSI_H: "H",
        kVK_ANSI_I: "I", kVK_ANSI_J: "J", kVK_ANSI_K: "K", kVK_ANSI_L: "L",
        kVK_ANSI_M: "M", kVK_ANSI_N: "N", kVK_ANSI_O: "O", kVK_ANSI_P: "P",
        kVK_ANSI_Q: "Q", kVK_ANSI_R: "R", kVK_ANSI_S: "S", kVK_ANSI_T: "T",
        kVK_ANSI_U: "U", kVK_ANSI_V: "V", kVK_ANSI_W: "W", kVK_ANSI_X: "X",
        kVK_ANSI_Y: "Y", kVK_ANSI_Z: "Z",
        kVK_ANSI_0: "0", kVK_ANSI_1: "1", kVK_ANSI_2: "2", kVK_ANSI_3: "3",
        kVK_ANSI_4: "4", kVK_ANSI_5: "5", kVK_ANSI_6: "6", kVK_ANSI_7: "7",
        kVK_ANSI_8: "8", kVK_ANSI_9: "9",
        kVK_ANSI_Minus: "-", kVK_ANSI_Equal: "=",
        kVK_ANSI_LeftBracket: "[", kVK_ANSI_RightBracket: "]",
        kVK_ANSI_Backslash: "\\", kVK_ANSI_Semicolon: ";",
        kVK_ANSI_Quote: "'", kVK_ANSI_Comma: ",",
        kVK_ANSI_Period: ".", kVK_ANSI_Slash: "/", kVK_ANSI_Grave: "`",
    ]
}

/// Persists the user's global search shortcut in `UserDefaults`.
/// Distinguishes an unset preference (uses `GlobalSearchShortcut.defaultShortcut`)
/// from an explicitly cleared shortcut (stays disabled across restarts).
enum GlobalSearchShortcutStore {
    private struct StoredPayload: Codable {
        let shortcut: GlobalSearchShortcut?
    }

    static func load(defaults: UserDefaults = .standard) -> GlobalSearchShortcut? {
        guard let data = defaults.data(forKey: PreferencesKey.globalSearchShortcut) else {
            return .defaultShortcut
        }
        guard let decoded = try? JSONDecoder().decode(StoredPayload.self, from: data) else {
            return .defaultShortcut
        }
        return decoded.shortcut
    }

    static func save(_ shortcut: GlobalSearchShortcut?, defaults: UserDefaults = .standard) {
        let payload = StoredPayload(shortcut: shortcut)
        guard let data = try? JSONEncoder().encode(payload) else { return }
        defaults.set(data, forKey: PreferencesKey.globalSearchShortcut)
    }
}

@MainActor
protocol GlobalHotKeyRegistering: AnyObject {
    func register(shortcut: GlobalSearchShortcut, onTrigger: @escaping @MainActor () -> Void) -> OSStatus
    func unregister()
}

/// Registers a single system-wide Carbon hot key without requiring Accessibility permissions.
@MainActor
final class CarbonGlobalHotKeyRegistrar: GlobalHotKeyRegistering {
    private static let hotKeySignature: OSType = 0x5352_4543 // 'SREC'
    private static let hotKeyIdentifier: UInt32 = 1

    private var eventHandlerRef: EventHandlerRef?
    private var hotKeyRef: EventHotKeyRef?
    private var onTrigger: (@MainActor () -> Void)?

    deinit {
        if let hotKeyRef {
            UnregisterEventHotKey(hotKeyRef)
        }
        if let eventHandlerRef {
            RemoveEventHandler(eventHandlerRef)
        }
    }

    func register(shortcut: GlobalSearchShortcut, onTrigger: @escaping @MainActor () -> Void) -> OSStatus {
        unregister()
        self.onTrigger = onTrigger

        let installStatus = installHandlerIfNeeded()
        guard installStatus == noErr else { return installStatus }

        let hotKeyID = EventHotKeyID(signature: Self.hotKeySignature, id: Self.hotKeyIdentifier)
        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(
            shortcut.keyCode,
            shortcut.carbonModifiers,
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &ref
        )
        if status == noErr {
            hotKeyRef = ref
        }
        return status
    }

    func unregister() {
        if let hotKeyRef {
            UnregisterEventHotKey(hotKeyRef)
            self.hotKeyRef = nil
        }
        onTrigger = nil
    }

    private func installHandlerIfNeeded() -> OSStatus {
        guard eventHandlerRef == nil else { return noErr }
        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        let userData = Unmanaged.passUnretained(self).toOpaque()
        let callback: EventHandlerUPP = { _, eventRef, userData in
            guard let eventRef, let userData else { return OSStatus(eventNotHandledErr) }
            var hotKeyID = EventHotKeyID()
            let status = GetEventParameter(
                eventRef,
                EventParamName(kEventParamDirectObject),
                EventParamType(typeEventHotKeyID),
                nil,
                MemoryLayout<EventHotKeyID>.size,
                nil,
                &hotKeyID
            )
            guard status == noErr,
                  hotKeyID.signature == CarbonGlobalHotKeyRegistrar.hotKeySignature,
                  hotKeyID.id == CarbonGlobalHotKeyRegistrar.hotKeyIdentifier else {
                return OSStatus(eventNotHandledErr)
            }
            let registrar = Unmanaged<CarbonGlobalHotKeyRegistrar>.fromOpaque(userData).takeUnretainedValue()
            DispatchQueue.main.async {
                registrar.handleHotKeyPressed()
            }
            return noErr
        }
        return InstallEventHandler(
            GetApplicationEventTarget(),
            callback,
            1,
            &eventType,
            userData,
            &eventHandlerRef
        )
    }

    private func handleHotKeyPressed() {
        onTrigger?()
    }
}

/// Owns the registered system-wide search shortcut and syncs changes with Carbon and UserDefaults.
@MainActor
final class GlobalSearchShortcutController: ObservableObject {
    static let shared = GlobalSearchShortcutController()

    @Published private(set) var shortcut: GlobalSearchShortcut?
    @Published private(set) var registrationFailed: Bool = false

    private let defaults: UserDefaults
    private let registrar: GlobalHotKeyRegistering
    private let isTestEnvironment: Bool
    private var triggerHandler: (@MainActor () -> Void)?
    private var isSuspended: Bool = false
    private var isStarted: Bool = false

    init(
        defaults: UserDefaults = .standard,
        registrar: GlobalHotKeyRegistering? = nil,
        isTestEnvironment: Bool = AppRuntime.isRunningTests
    ) {
        self.defaults = defaults
        self.registrar = registrar ?? CarbonGlobalHotKeyRegistrar()
        self.isTestEnvironment = isTestEnvironment
        self.shortcut = GlobalSearchShortcutStore.load(defaults: defaults)
    }

    func start(onTrigger: @escaping @MainActor () -> Void) {
        guard !isTestEnvironment else { return }
        triggerHandler = onTrigger
        isStarted = true
        applyRegistration()
    }

    func setShortcut(_ newShortcut: GlobalSearchShortcut?) {
        shortcut = newShortcut
        GlobalSearchShortcutStore.save(newShortcut, defaults: defaults)
        applyRegistration()
    }

    func resetToDefault() {
        setShortcut(.defaultShortcut)
    }

    /// Temporarily unregisters the global hot key while the user is recording a new shortcut
    /// so pressing the current shortcut captures it instead of activating the main window.
    func setSuspended(_ suspended: Bool) {
        guard isSuspended != suspended else { return }
        isSuspended = suspended
        applyRegistration()
    }

    private func applyRegistration() {
        guard isStarted, !isTestEnvironment else { return }
        if isSuspended || shortcut == nil {
            registrar.unregister()
            if shortcut == nil {
                registrationFailed = false
            }
            return
        }
        guard let shortcut, let triggerHandler else {
            registrar.unregister()
            registrationFailed = false
            return
        }
        let status = registrar.register(shortcut: shortcut, onTrigger: triggerHandler)
        registrationFailed = (status != noErr)
    }
}
