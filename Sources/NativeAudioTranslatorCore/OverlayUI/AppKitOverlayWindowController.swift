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
        let width = min(max(targetSize.width, 320), 720)
        let height = min(max(targetSize.height, 72), 260)
        let screenFrame = panel.screen?.visibleFrame ?? NSScreen.main?.visibleFrame
        let origin: NSPoint

        if let screenFrame {
            origin = NSPoint(
                x: screenFrame.midX - width / 2,
                y: screenFrame.minY + 96
            )
        } else {
            origin = panel.frame.origin
        }

        let frame = NSRect(origin: origin, size: NSSize(width: width, height: height))
        panel.setFrame(frame, display: true, animate: false)
        hostingView.frame = NSRect(origin: .zero, size: frame.size)
    }
}

private struct OverlayContentView: View {
    var entries: [OverlayEntry]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(entries) { entry in
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(color(for: entry.displayState))
                            .frame(width: 7, height: 7)

                        Text(label(for: entry.displayState))
                            .font(.system(size: 10, weight: .bold, design: .rounded))
                            .textCase(.uppercase)
                            .foregroundStyle(.white.opacity(0.72))

                        Spacer(minLength: 0)
                    }

                    if entry.source.isEmpty == false {
                        Text(entry.source)
                            .font(.system(size: 13, weight: .medium, design: .rounded))
                            .foregroundStyle(.white.opacity(entry.displayState == .partial ? 0.72 : 0.88))
                            .lineLimit(2)
                    }

                    if let translation = entry.translation, translation.isEmpty == false {
                        Text(translation)
                            .font(.system(size: 18, weight: .semibold, design: .rounded))
                            .foregroundStyle(.white)
                            .lineLimit(3)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            if entries.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Ожидаю речь")
                        .font(.system(size: 12, weight: .bold, design: .rounded))
                        .foregroundStyle(.white.opacity(0.7))

                    Text("Перевод появится здесь")
                        .font(.system(size: 18, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white.opacity(0.86))
                }
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
        .frame(maxWidth: 720, alignment: .leading)
        .background(.black.opacity(0.68), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(.white.opacity(0.12), lineWidth: 1)
        )
        .fixedSize(horizontal: false, vertical: true)
    }

    private func label(for state: OverlayDisplayState) -> String {
        switch state {
        case .partial:
            return "слушаю"
        case .stabilizing:
            return "стабилизирую"
        case .finalized:
            return "перевожу"
        case .translated:
            return "переведено"
        case .warning:
            return "внимание"
        case .expired:
            return "истекло"
        }
    }

    private func color(for state: OverlayDisplayState) -> Color {
        switch state {
        case .partial:
            return .cyan
        case .stabilizing:
            return .yellow
        case .finalized:
            return .orange
        case .translated:
            return .green
        case .warning:
            return .red
        case .expired:
            return .gray
        }
    }
}
