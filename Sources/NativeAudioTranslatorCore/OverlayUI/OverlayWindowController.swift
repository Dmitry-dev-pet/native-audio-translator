public actor OverlayWindowController: OverlayWindowControlling {
    public private(set) var state: OverlayWindowState

    public init(state: OverlayWindowState = OverlayWindowState()) {
        self.state = state
    }

    public func show() async {
        state.isVisible = true
    }

    public func hide() async {
        state.isVisible = false
    }

    public func setLocked(_ isLocked: Bool) async {
        state.isLocked = isLocked
    }

    public func render(entries: [OverlayEntry]) async {
        state.entries = entries
    }
}
