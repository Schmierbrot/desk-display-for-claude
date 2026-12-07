import AppKit
import SwiftUI

/// Eigene kleine Mitteilung oben rechts – für Macs, auf denen die App keine
/// Systemmitteilungen schicken darf (nicht signierte Apps). Verschwindet nach 8 Sekunden oder per Klick.
enum Toast {
    private static var open: [NSPanel] = []

    static func show(_ title: String, _ body: String) {
        DispatchQueue.main.async {
            let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 360, height: 84),
                                styleMask: [.nonactivatingPanel, .borderless], backing: .buffered, defer: false)
            panel.level = .statusBar
            panel.isFloatingPanel = true
            panel.hidesOnDeactivate = false
            panel.backgroundColor = .clear
            panel.isOpaque = false
            panel.hasShadow = true
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            let view = ToastView(title: title, message: body) { close(panel) }
            panel.contentView = NSHostingView(rootView: view)
            open.append(panel)
            arrange()
            panel.alphaValue = 0
            panel.orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { $0.duration = 0.25; panel.animator().alphaValue = 1 }
            DispatchQueue.main.asyncAfter(deadline: .now() + 8) { close(panel) }
        }
    }

    private static func close(_ p: NSPanel) {
        guard open.contains(p) else { return }
        NSAnimationContext.runAnimationGroup({ $0.duration = 0.25; p.animator().alphaValue = 0 }, completionHandler: {
            p.orderOut(nil)
            open.removeAll { $0 === p }
            arrange()
        })
    }

    /// Untereinander am oberen rechten Rand stapeln
    private static func arrange() {
        guard let screen = NSScreen.main?.visibleFrame else { return }
        var y = screen.maxY - 12
        for p in open {
            y -= p.frame.height
            p.setFrameOrigin(NSPoint(x: screen.maxX - p.frame.width - 12, y: y))
            y -= 8
        }
    }
}

private struct ToastView: View {
    let title: String
    let message: String
    let close: () -> Void
    var body: some View {
        let t = AppSettings.shared.appTheme
        HStack(alignment: .top, spacing: 12) {
            AppMark(size: 24)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(DS.font(13.5, .semibold))
                Text(message).font(DS.font(12)).foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .frame(width: 360, height: 84, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(t.surface.color))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(t.gradient, lineWidth: 1.2))
        .preferredColorScheme(.dark)
        .contentShape(Rectangle())
        .onTapGesture(perform: close)
    }
}
