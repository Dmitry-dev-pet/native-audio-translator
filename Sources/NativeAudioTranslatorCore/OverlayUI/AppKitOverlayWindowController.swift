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
        let width = min(max((screenFrameWidth() ?? 860) * 0.82, 640), 1_080)
        let height = min(max(targetSize.height, 176), 620)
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
        let visibleEntries = Array(entries.suffix(5))
        let historyEntries = Array(visibleEntries.dropLast())

        VStack(spacing: 7) {
            if historyEntries.isEmpty == false {
                VStack(spacing: 4) {
                    ForEach(Array(historyEntries.enumerated()), id: \.element.id) { index, entry in
                        if let translation = entry.translation, translation.isEmpty == false {
                            historyTranslationRow(
                                translation,
                                opacity: historyOpacity(index: index, count: historyEntries.count)
                            )
                        }
                    }
                }
                .padding(.bottom, 2)
            }

            if let currentEntry = visibleEntries.last {
                if currentEntry.source.isEmpty == false {
                    Text(currentEntry.source)
                        .font(.system(size: 12, weight: .medium, design: .rounded))
                        .foregroundStyle(.white.opacity(0.54))
                        .multilineTextAlignment(.center)
                        .lineLimit(1)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 4)
                        .background(.white.opacity(0.07), in: Capsule())
                }

                VStack(spacing: 0) {
                    Text(displayTranslation(for: currentEntry))
                        .font(.system(size: 26, weight: .bold, design: .rounded))
                        .foregroundStyle(translationColor(for: currentEntry))
                        .multilineTextAlignment(.center)
                        .lineLimit(5)
                        .minimumScaleFactor(0.78)
                        .shadow(color: .black.opacity(0.94), radius: 2, x: 0, y: 1)
                }
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 18)
                .padding(.vertical, 10)
                .background(.black.opacity(0.32), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            } else {
                Text("Ожидаю речь")
                    .font(.system(size: 20, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.82))
                    .multilineTextAlignment(.center)
            }
        }
        .padding(.horizontal, 32)
        .padding(.vertical, 18)
        .frame(maxWidth: 1_080, alignment: .center)
        .background(.black.opacity(0.58), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(.white.opacity(0.08), lineWidth: 1)
        )
        .fixedSize(horizontal: false, vertical: true)
    }

    private func historyTranslationRow(_ translation: String, opacity: Double) -> some View {
        Text(translation)
            .font(.system(size: 15, weight: .semibold, design: .rounded))
            .foregroundStyle(.white.opacity(opacity))
            .multilineTextAlignment(.center)
            .lineLimit(2)
            .minimumScaleFactor(0.86)
            .padding(.horizontal, 16)
            .padding(.vertical, 5)
            .frame(maxWidth: .infinity)
            .background(.black.opacity(0.16), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
    }

    private func historyOpacity(index: Int, count: Int) -> Double {
        guard count > 1 else {
            return 0.58
        }

        let progress = Double(index) / Double(count - 1)
        return 0.34 + progress * 0.26
    }

    private func displayTranslation(for entry: OverlayEntry) -> String {
        if let translation = entry.translation, translation.isEmpty == false {
            return translation
        }

        if entry.displayState == .partial {
            return "Слушаю..."
        }

        return "Перевожу..."
    }

    private func translationColor(for entry: OverlayEntry) -> Color {
        if let translation = entry.translation, translation.isEmpty == false {
            return .white
        }

        return .white.opacity(0.68)
    }
}
