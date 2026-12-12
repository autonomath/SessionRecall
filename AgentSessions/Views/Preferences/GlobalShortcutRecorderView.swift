import AppKit
import Carbon.HIToolbox
import SwiftUI

/// Native macOS shortcut recorder for the system-wide SessionRecall search shortcut.
struct GlobalShortcutRecorderView: View {
    @ObservedObject var controller: GlobalSearchShortcutController

    @State private var isRecording = false
    @State private var activeModifiers: UInt32 = 0
    @State private var keyMonitor: Any?
    @State private var mouseMonitor: Any?
    @State private var windowResignObserver: NSObjectProtocol?
    @State private var anchorBox = RecorderAnchorBox()

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    Button(action: toggleRecording) {
                        Text(buttonTitle)
                            .font(.system(size: 12, weight: .medium))
                            .monospacedDigit()
                            .foregroundStyle(buttonForegroundColor)
                            .frame(minWidth: 118)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                    }
                    .buttonStyle(.plain)
                    .background(
                        RoundedRectangle(cornerRadius: 6)
                            .fill(Color(nsColor: .controlBackgroundColor))
                    )
                    .background(RecorderAnchorView(box: anchorBox))
                    .overlay(
                        RoundedRectangle(cornerRadius: 6)
                            .stroke(
                                isRecording ? Color.accentColor : Color(nsColor: .separatorColor),
                                lineWidth: isRecording ? 2 : 1
                            )
                    )
                    .accessibilityLabel(String(localized: "Global search shortcut", comment: "Settings, General: accessibility label for the global search shortcut recorder."))

                    if !isRecording, controller.shortcut != nil {
                        Button(action: { controller.setShortcut(nil) }) {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                        .help(String(localized: "Clear shortcut", comment: "Settings, General: tooltip for clearing the global search shortcut."))
                        .accessibilityLabel(String(localized: "Clear shortcut", comment: "Settings, General: accessibility label for clearing the global search shortcut."))
                    }
                }

                if controller.shortcut != .defaultShortcut {
                    Button(String(localized: "Reset", comment: "Settings, General: reset the global search shortcut to its default.")) {
                        stopRecording()
                        controller.resetToDefault()
                    }
                    .controlSize(.small)
                }
            }

            if controller.registrationFailed, let shortcut = controller.shortcut {
                Text(String(localized: "Could not register \(shortcut.displayString). Another app or macOS may already use it.", comment: "Settings, General: warning shown when macOS rejects registering the global search shortcut."))
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
        }
        .onDisappear {
            stopRecording()
        }
    }

    private var buttonTitle: String {
        if isRecording {
            if activeModifiers != 0 {
                return GlobalSearchShortcut.modifierSymbols(for: activeModifiers) + "…"
            }
            return String(localized: "Type shortcut…", comment: "Settings, General: prompt inside the global shortcut recorder while waiting for a keypress.")
        }
        if let shortcut = controller.shortcut {
            return shortcut.displayString
        }
        return String(localized: "Click to record", comment: "Settings, General: placeholder inside the global shortcut recorder when no shortcut is set.")
    }

    private var buttonForegroundColor: Color {
        if isRecording {
            return activeModifiers != 0 ? .primary : .secondary
        }
        return controller.shortcut == nil ? .secondary : .primary
    }

    private func toggleRecording() {
        if isRecording {
            stopRecording()
        } else {
            startRecording()
        }
    }

    private func startRecording() {
        guard !isRecording else { return }
        isRecording = true
        activeModifiers = 0
        controller.setSuspended(true)

        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged]) { event in
            handleRecordedEvent(event)
        }
        mouseMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { event in
            if let anchor = anchorBox.view,
               event.window === anchor.window,
               anchor.bounds.contains(anchor.convert(event.locationInWindow, from: nil)) {
                // Let the button itself toggle recording off cleanly.
                return event
            }
            stopRecording()
            return event
        }
        windowResignObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didResignKeyNotification,
            object: anchorBox.view?.window ?? NSApp.keyWindow,
            queue: .main
        ) { _ in
            Task { @MainActor in
                stopRecording()
            }
        }
    }

    private func stopRecording() {
        guard isRecording else { return }
        isRecording = false
        activeModifiers = 0
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
            self.keyMonitor = nil
        }
        if let mouseMonitor {
            NSEvent.removeMonitor(mouseMonitor)
            self.mouseMonitor = nil
        }
        if let windowResignObserver {
            NotificationCenter.default.removeObserver(windowResignObserver)
            self.windowResignObserver = nil
        }
        controller.setSuspended(false)
    }

    private func handleRecordedEvent(_ event: NSEvent) -> NSEvent? {
        if event.type == .flagsChanged {
            activeModifiers = GlobalSearchShortcut.carbonModifiers(from: event.modifierFlags)
            return nil
        }

        guard event.type == .keyDown else { return event }
        let modifiers = GlobalSearchShortcut.carbonModifiers(from: event.modifierFlags)
        let keyCode = UInt32(event.keyCode)

        // Escape cancels recording without changing the stored shortcut.
        if keyCode == UInt32(kVK_Escape), modifiers == 0 {
            stopRecording()
            return nil
        }

        // Bare Delete / Forward Delete clears the shortcut.
        if (keyCode == UInt32(kVK_Delete) || keyCode == UInt32(kVK_ForwardDelete)), modifiers == 0 {
            controller.setShortcut(nil)
            stopRecording()
            return nil
        }

        if let shortcut = GlobalSearchShortcut(event: event) {
            controller.setShortcut(shortcut)
            stopRecording()
            return nil
        }

        NSSound.beep()
        return nil
    }
}

private final class RecorderAnchorBox {
    weak var view: NSView?
}

private struct RecorderAnchorView: NSViewRepresentable {
    let box: RecorderAnchorBox

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        box.view = view
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        box.view = nsView
    }
}
