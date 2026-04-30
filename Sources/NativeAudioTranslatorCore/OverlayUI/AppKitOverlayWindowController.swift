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
        let width = min(max((screenFrameWidth() ?? 860) * 0.90, 760), 1_320)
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

        VStack(spacing: 10) {
            if let currentEntry = visibleEntries.last {
                HStack(alignment: .bottom, spacing: 12) {
                    subtitlePane(title: "Оригинал") {
                        VStack(spacing: 4) {
                            historyRows(
                                entries: historyEntries,
                                text: { $0.source },
                                emptyPlaceholder: nil
                            )

                            activeSourceRow(currentEntry.source)
                        }
                    }

                    subtitlePane(title: "Перевод", isPrimary: true) {
                        VStack(spacing: 4) {
                            historyRows(
                                entries: historyEntries,
                                text: { $0.translation ?? "" },
                                emptyPlaceholder: "..."
                            )

                            activeTranslationRow(currentEntry)
                        }
                    }
                }
            } else {
                Text("Ожидаю речь")
                    .font(.system(size: 20, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.82))
                    .multilineTextAlignment(.center)
            }
        }
        .padding(.horizontal, 32)
        .padding(.vertical, 18)
        .frame(maxWidth: 1_320, alignment: .center)
        .background(.black.opacity(0.58), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(.white.opacity(0.08), lineWidth: 1)
        )
        .fixedSize(horizontal: false, vertical: true)
    }

    private func subtitlePane<Content: View>(
        title: String,
        isPrimary: Bool = false,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(title.uppercased())
                .font(.system(size: 10, weight: .bold, design: .rounded))
                .tracking(0.8)
                .foregroundStyle(.white.opacity(isPrimary ? 0.54 : 0.38))

            content()
        }
        .frame(maxWidth: .infinity, alignment: .bottomLeading)
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(.black.opacity(isPrimary ? 0.32 : 0.20), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(.white.opacity(isPrimary ? 0.10 : 0.06), lineWidth: 1)
        )
    }

    private func historyRows(
        entries: [OverlayEntry],
        text: @escaping (OverlayEntry) -> String,
        emptyPlaceholder: String?
    ) -> some View {
        ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
            let value = text(entry)
            if value.isEmpty == false {
                historyRow(
                    value,
                    opacity: historyOpacity(index: index, count: entries.count)
                )
            } else if let emptyPlaceholder {
                historyRow(
                    emptyPlaceholder,
                    opacity: historyOpacity(index: index, count: entries.count) * 0.65
                )
            }
        }
    }

    private func historyRow(_ text: String, opacity: Double) -> some View {
        Text(text)
            .font(.system(size: 15, weight: .semibold, design: .rounded))
            .foregroundStyle(.white.opacity(opacity))
            .multilineTextAlignment(.leading)
            .lineLimit(2)
            .minimumScaleFactor(0.86)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .frame(maxWidth: .infinity)
            .background(.white.opacity(0.045), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private func activeSourceRow(_ source: String) -> some View {
        Text(source.isEmpty ? "Слушаю..." : source)
            .font(.system(size: 16, weight: .semibold, design: .rounded))
            .foregroundStyle(.white.opacity(source.isEmpty ? 0.48 : 0.72))
            .multilineTextAlignment(.leading)
            .lineLimit(4)
            .minimumScaleFactor(0.82)
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .frame(maxWidth: .infinity)
            .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func activeTranslationRow(_ entry: OverlayEntry) -> some View {
        Text(displayTranslation(for: entry))
            .font(.system(size: 26, weight: .bold, design: .rounded))
            .foregroundStyle(translationColor(for: entry))
            .multilineTextAlignment(.leading)
            .lineLimit(5)
            .minimumScaleFactor(0.78)
            .shadow(color: .black.opacity(0.94), radius: 2, x: 0, y: 1)
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
            .frame(maxWidth: .infinity)
            .background(.black.opacity(0.34), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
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
