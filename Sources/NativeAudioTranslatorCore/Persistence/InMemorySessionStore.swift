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
        if let timeBucket = segment.timeBucket,
           let index = segments.firstIndex(where: { $0.0.timeBucket == timeBucket }) {
            segments[index] = (segment, translation ?? segments[index].1)
            return
        }

        segments.append((segment, translation))
    }
}
