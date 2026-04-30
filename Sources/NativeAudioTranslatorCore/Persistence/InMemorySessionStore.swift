public actor InMemorySessionStore: SessionStoring {
    public private(set) var events: [SessionEvent]
    public private(set) var segments: [(TranscriptSegment, TranslationSegment?)]

    public init(
        events: [SessionEvent] = [],
        segments: [(TranscriptSegment, TranslationSegment?)] = []
    ) {
        self.events = events
        self.segments = segments
    }

    public func append(_ event: SessionEvent) async {
        events.append(event)
    }

    public func append(segment: TranscriptSegment, translation: TranslationSegment?) async {
        segments.append((segment, translation))
    }
}
