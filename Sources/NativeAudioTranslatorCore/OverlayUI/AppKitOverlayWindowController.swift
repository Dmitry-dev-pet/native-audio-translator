import AppKit
import SwiftUI

public actor AppKitOverlayWindowController: OverlayWindowControlling {
    private let host: AppKitOverlayWindowHost

    public init() {
        self.host = AppKitOverlayWindowHost()
    }

    public func show() async {
        await host.show()
    }

    public func hide() async {
        await host.hide()
    }

    public func setLocked(_ isLocked: Bool) async {
        await host.setLocked(isLocked)
    }

    public func render(entries: [OverlayEntry]) async {
        await host.render(entries: entries)
    }
}

@MainActor
private final class AppKitOverlayWindowHost: @unchecked Sendable {
    private var panel: NSPanel?
    private var hostingView: NSHostingView<OverlayContentView>?

    func show() {
        ensurePanel()
        panel?.orderFrontRegardless()
    }

    func hide() {
        panel?.orderOut(nil)
    }

    func setLocked(_ isLocked: Bool) {
        ensurePanel()
        panel?.ignoresMouseEvents = isLocked
    }

    func render(entries: [OverlayEntry]) {
        ensurePanel()
        hostingView?.rootView = OverlayContentView(entries: entries)
        resizeToContent()
    }

    private func ensurePanel() {
        guard panel == nil else {
            return
        }

        let rootView = OverlayContentView(entries: [])
        let hostingView = NSHostingView(rootView: rootView)
        hostingView.frame = NSRect(x: 0, y: 0, width: 520, height: 160)

        let panel = NSPanel(
            contentRect: hostingView.frame,
            styleMask: [.nonactivatingPanel, .borderless],
            backing: .buffered,
            defer: false
        )
        panel.contentView = hostingView
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.isMovableByWindowBackground = true
        panel.ignoresMouseEvents = false
        panel.hidesOnDeactivate = false

        if let screenFrame = NSScreen.main?.visibleFrame {
            let x = screenFrame.midX - hostingView.frame.width / 2
            let y = screenFrame.minY + 96
            panel.setFrameOrigin(NSPoint(x: x, y: y))
        }

        self.hostingView = hostingView
        self.panel = panel
    }

    private func resizeToContent() {
        guard let panel, let hostingView else {
            return
        }

        let targetSize = hostingView.fittingSize
        let width = min(max((screenFrameWidth() ?? 860) * 0.72, 560), 920)
        let height = min(max(targetSize.height, 84), 220)
        let screenFrame = panel.screen?.visibleFrame ?? NSScreen.main?.visibleFrame
        let origin: NSPoint

        if let screenFrame {
            origin = NSPoint(
                x: screenFrame.midX - width / 2,
                y: screenFrame.minY + 72
            )
        } else {
            origin = panel.frame.origin
        }

        let frame = NSRect(origin: origin, size: NSSize(width: width, height: height))
        panel.setFrame(frame, display: true, animate: false)
        hostingView.frame = NSRect(origin: .zero, size: frame.size)
    }

    private func screenFrameWidth() -> CGFloat? {
        panel?.screen?.visibleFrame.width ?? NSScreen.main?.visibleFrame.width
    }
}

private struct OverlayContentView: View {
    var entries: [OverlayEntry]

    var body: some View {
        VStack(spacing: 6) {
            if let entry = entries.last {
                if let translation = entry.translation, translation.isEmpty == false {
                    Text(translation)
                        .font(.system(size: 26, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                        .shadow(color: .black.opacity(0.9), radius: 2, x: 0, y: 1)
                } else if entry.source.isEmpty == false {
                    Text(entry.source)
                        .font(.system(size: 22, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white.opacity(0.9))
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                        .shadow(color: .black.opacity(0.9), radius: 2, x: 0, y: 1)
                }

                if entry.source.isEmpty == false, entry.translation?.isEmpty == false {
                    Text(entry.source)
                        .font(.system(size: 13, weight: .medium, design: .rounded))
                        .foregroundStyle(.white.opacity(0.62))
                        .multilineTextAlignment(.center)
                        .lineLimit(1)
                }
            } else {
                Text("Ожидаю речь")
                    .font(.system(size: 20, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.82))
                    .multilineTextAlignment(.center)
            }
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 16)
        .frame(maxWidth: 920, alignment: .center)
        .background(.black.opacity(0.58), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(.white.opacity(0.08), lineWidth: 1)
        )
        .fixedSize(horizontal: false, vertical: true)
    }
}
