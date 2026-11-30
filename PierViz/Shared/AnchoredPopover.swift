import AppKit
import SwiftUI

extension View {
    /// A popover shown with AppKit's NSPopover, anchored to this view. SwiftUI's
    /// own `.popover` is unreliable when the view already lives inside the
    /// menubar NSPopover; a nested NSPopover behaves like a normal child.
    func anchoredPopover<Content: View>(isPresented: Binding<Bool>,
                                        edge: NSRectEdge = .minY,
                                        @ViewBuilder content: @escaping () -> Content) -> some View {
        background(AnchoredPopover(isPresented: isPresented, edge: edge, content: content))
    }
}

private struct AnchoredPopover<Content: View>: NSViewRepresentable {
    @Binding var isPresented: Bool
    let edge: NSRectEdge
    let content: () -> Content

    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeNSView(context: Context) -> NSView { NSView() }

    func updateNSView(_ view: NSView, context: Context) {
        let c = context.coordinator
        c.onClose = { isPresented = false }
        if isPresented {
            if let p = c.popover, p.isShown {
                (p.contentViewController as? NSHostingController<Content>)?.rootView = content()
                return
            }
            // Defer until the view is in a window and laid out.
            DispatchQueue.main.async {
                guard view.window != nil, c.popover?.isShown != true else { return }
                let p = NSPopover()
                p.behavior = .transient
                p.animates = true
                let host = NSHostingController(rootView: content())
                // Size it before showing: NSPopover positions for its default
                // 320×320 and would otherwise grow upward from there.
                p.contentSize = host.view.fittingSize
                p.contentViewController = host
                p.delegate = c
                c.popover = p
                p.show(relativeTo: view.bounds, of: view, preferredEdge: edge)
            }
        } else if let p = c.popover, p.isShown {
            p.performClose(nil)
        }
    }

    static func dismantleNSView(_ view: NSView, coordinator: Coordinator) {
        coordinator.popover?.close()
    }

    final class Coordinator: NSObject, NSPopoverDelegate {
        var popover: NSPopover?
        var onClose: () -> Void = {}
        func popoverDidClose(_ notification: Notification) {
            popover = nil
            onClose()
        }
    }
}
