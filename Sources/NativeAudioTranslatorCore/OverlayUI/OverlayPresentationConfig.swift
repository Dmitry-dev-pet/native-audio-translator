public struct OverlayPresentationConfig: Equatable, Sendable {
    public var maxVisibleEntries: Int
    public var subtitleExpiryMs: Int
    public var translationGraceMs: Int

    public init(
        maxVisibleEntries: Int = 1,
        subtitleExpiryMs: Int = 6_000,
        translationGraceMs: Int = 1_500
    ) {
        self.maxVisibleEntries = maxVisibleEntries
        self.subtitleExpiryMs = subtitleExpiryMs
        self.translationGraceMs = translationGraceMs
    }
}
