import SwiftUI
import AppKit

/// Attaches to the view hierarchy and configures the hosting NSWindow
/// with an autosave name so frame/position persist across relaunches.
struct WindowAutosave: NSViewRepresentable {
    let name: String

    func makeNSView(context: Context) -> NSView {
        let v = NSView()
        DispatchQueue.main.async {
            guard let win = v.window else { return }
            // Configure autosave name once, but always keep restoration enabled.
            if win.frameAutosaveName != name {
                win.setFrameAutosaveName(name)
            }
            win.isRestorable = true
        }
        return v
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        // No-op
    }
}

struct HoldLayoutDuringLiveResize: ViewModifier {
    @State private var heldSize: CGSize?

    func body(content: Content) -> some View {
        LiveResizeLayout(heldSize: heldSize) { content }
            .clipped()
            .background {
                LiveResizeObserver { heldSize = $0 }
            }
    }

    private struct LiveResizeLayout: Layout {
        let heldSize: CGSize?

        func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
            if heldSize != nil,
               let width = proposal.width, width.isFinite, width > 0,
               let height = proposal.height, height.isFinite, height > 0 {
                return CGSize(width: width, height: height)
            }
            return subviews[0].sizeThatFits(proposal)
        }

        func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
            subviews[0].place(at: bounds.origin, anchor: .topLeading,
                              proposal: heldSize.map(ProposedViewSize.init) ?? proposal)
        }
    }
}

struct LiveResizeObserver: NSViewRepresentable {
    let onResize: (CGSize?) -> Void

    func makeNSView(context: Context) -> ObserverView {
        ObserverView(onResize: onResize)
    }

    func updateNSView(_ view: ObserverView, context: Context) {
        view.onResize = onResize
    }

    final class ObserverView: NSView {
        var onResize: (CGSize?) -> Void

        init(onResize: @escaping (CGSize?) -> Void) {
            self.onResize = onResize
            super.init(frame: .zero)
        }

        required init?(coder: NSCoder) { nil }

        override func viewWillStartLiveResize() {
            super.viewWillStartLiveResize()
            onResize(bounds.size)
        }

        override func viewDidEndLiveResize() {
            super.viewDidEndLiveResize()
            onResize(nil)
        }
    }
}
