public struct OverlayWindowState: Equatable, Sendable {
    public var isVisible: Bool
    public var isLocked: Bool
    public var entries: [OverlayEntry]

    public init(
        isVisible: Bool = false,
        isLocked: Bool = false,
        entries: [OverlayEntry] = []
    ) {
        self.isVisible = isVisible
        self.isLocked = isLocked
        self.entries = entries
    }
}

public protocol OverlayWindowControlling: Sendable {
    func show() async
    func hide() async
    func setLocked(_ isLocked: Bool) async
    func render(entries: [OverlayEntry]) async
}
