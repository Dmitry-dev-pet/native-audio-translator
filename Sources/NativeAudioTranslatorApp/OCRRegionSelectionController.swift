import AppKit
import NativeAudioTranslatorCore

@MainActor
final class OCRRegionSelectionController {
    private var panel: NSPanel?
    private var selectionView: OCRRegionSelectionView?
    private var completion: ((VideoOCRRegion?) -> Void)?

    func beginSelection(completion: @escaping (VideoOCRRegion?) -> Void) {
        cancelSelection()
        self.completion = completion

        let frame = NSScreen.screens
            .map(\.frame)
            .reduce(NSScreen.main?.frame ?? .zero) { $0.union($1) }

        let view = OCRRegionSelectionView(frame: NSRect(origin: .zero, size: frame.size))
        view.onComplete = { [weak self] region in
            self?.finish(region)
        }
        view.onCancel = { [weak self] in
            self?.finish(nil)
        }

        let panel = NSPanel(
            contentRect: frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.contentView = view
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.level = .screenSaver
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.ignoresMouseEvents = false
        panel.hidesOnDeactivate = false
        panel.makeKeyAndOrderFront(nil)
        panel.orderFrontRegardless()

        self.panel = panel
        self.selectionView = view
    }

    func cancelSelection() {
        panel?.orderOut(nil)
        panel = nil
        selectionView = nil
        completion = nil
    }

    private func finish(_ region: VideoOCRRegion?) {
        panel?.orderOut(nil)
        panel = nil
        selectionView = nil

        let completion = completion
        self.completion = nil
        completion?(region)
    }
}

private final class OCRRegionSelectionView: NSView {
    var onComplete: ((VideoOCRRegion?) -> Void)?
    var onCancel: (() -> Void)?

    private var startPoint: NSPoint?
    private var currentPoint: NSPoint?

    override var acceptsFirstResponder: Bool { true }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        window?.makeFirstResponder(self)
        NSCursor.crosshair.set()
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.black.withAlphaComponent(0.46).setFill()
        bounds.fill()

        if let selectedRect {
            NSColor.clear.setFill()
            selectedRect.fill(using: .clear)

            NSColor.systemBlue.withAlphaComponent(0.18).setFill()
            selectedRect.fill()

            NSColor.systemBlue.setStroke()
            let path = NSBezierPath(rect: selectedRect)
            path.lineWidth = 2
            path.stroke()

            drawHint(in: selectedRect)
        } else {
            drawCenteredHint()
        }
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        startPoint = point
        currentPoint = point
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        currentPoint = convert(event.locationInWindow, from: nil)
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        currentPoint = convert(event.locationInWindow, from: nil)

        guard let selectedRect, selectedRect.width >= 24, selectedRect.height >= 16 else {
            onCancel?()
            return
        }

        onComplete?(region(fromViewRect: selectedRect))
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 {
            onCancel?()
            return
        }

        super.keyDown(with: event)
    }

    private var selectedRect: NSRect? {
        guard let startPoint, let currentPoint else {
            return nil
        }

        return NSRect(
            x: min(startPoint.x, currentPoint.x),
            y: min(startPoint.y, currentPoint.y),
            width: abs(startPoint.x - currentPoint.x),
            height: abs(startPoint.y - currentPoint.y)
        )
    }

    private func region(fromViewRect viewRect: NSRect) -> VideoOCRRegion? {
        guard let window else {
            return nil
        }

        let minScreenPoint = window.convertPoint(toScreen: viewRect.origin)
        let maxScreenPoint = window.convertPoint(toScreen: NSPoint(x: viewRect.maxX, y: viewRect.maxY))
        let screenRect = NSRect(
            x: min(minScreenPoint.x, maxScreenPoint.x),
            y: min(minScreenPoint.y, maxScreenPoint.y),
            width: abs(maxScreenPoint.x - minScreenPoint.x),
            height: abs(maxScreenPoint.y - minScreenPoint.y)
        )
        let center = NSPoint(x: screenRect.midX, y: screenRect.midY)

        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(center) }),
              let displayID = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
        else {
            return nil
        }

        let clipped = screenRect.intersection(screen.frame)
        guard clipped.isNull == false, clipped.width > 0, clipped.height > 0 else {
            return nil
        }

        let normalized = CGRect(
            x: (clipped.minX - screen.frame.minX) / screen.frame.width,
            y: (clipped.minY - screen.frame.minY) / screen.frame.height,
            width: clipped.width / screen.frame.width,
            height: clipped.height / screen.frame.height
        )

        return VideoOCRRegion(
            sourceId: "screen-capture-kit.display.\(displayID.uint32Value)",
            normalizedRect: normalized
        )
    }

    private func drawCenteredHint() {
        let text = "Выделите мышкой область субтитров. Esc — отмена."
        drawText(
            text,
            at: NSPoint(x: bounds.midX, y: bounds.midY),
            centered: true
        )
    }

    private func drawHint(in rect: NSRect) {
        let text = "\(Int(rect.width)) x \(Int(rect.height))"
        drawText(
            text,
            at: NSPoint(x: rect.midX, y: rect.maxY + 22),
            centered: true
        )
    }

    private func drawText(_ text: String, at point: NSPoint, centered: Bool) {
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 16, weight: .semibold),
            .foregroundColor: NSColor.white,
            .backgroundColor: NSColor.black.withAlphaComponent(0.45)
        ]
        let attributed = NSAttributedString(string: text, attributes: attributes)
        let size = attributed.size()
        let origin = centered
            ? NSPoint(x: point.x - size.width / 2, y: point.y - size.height / 2)
            : point
        attributed.draw(at: origin)
    }
}
