import Foundation

public struct TranslationCache: Sendable {
    public var config: TranslationCacheConfig

    private var storage: [TranslationCacheKey: TranslationCacheEntry]

    public init(
        config: TranslationCacheConfig = TranslationCacheConfig(),
        storage: [TranslationCacheKey: TranslationCacheEntry] = [:]
    ) {
        self.config = config
        self.storage = storage
    }

    public mutating func value(
        sourceText: String,
        targetLanguage: LanguageCode,
        now: Date = Date()
    ) -> TranslationSegment? {
        pruneExpired(now: now)

        let key = TranslationCacheKey(sourceText: sourceText, targetLanguage: targetLanguage)
        guard var entry = storage[key] else {
            return nil
        }

        entry.lastAccessedAt = now
        storage[key] = entry
        return entry.translation
    }

    public mutating func insert(
        _ translation: TranslationSegment,
        sourceText: String,
        now: Date = Date()
    ) {
        pruneExpired(now: now)

        let key = TranslationCacheKey(
            sourceText: sourceText,
            targetLanguage: translation.targetLanguage
        )
        storage[key] = TranslationCacheEntry(
            translation: translation,
            insertedAt: now,
            lastAccessedAt: now
        )

        trimToLimit()
    }

    public mutating func removeAll() {
        storage.removeAll()
    }

    public mutating func pruneExpired(now: Date = Date()) {
        guard let ttl = config.ttlSeconds else {
            return
        }

        storage = storage.filter { _, entry in
            now.timeIntervalSince(entry.insertedAt) < ttl
        }
    }

    public var count: Int {
        storage.count
    }

    private mutating func trimToLimit() {
        guard config.maxEntries >= 0 else {
            return
        }

        if config.maxEntries == 0 {
            storage.removeAll()
            return
        }

        while storage.count > config.maxEntries {
            guard let oldest = storage.min(by: { lhs, rhs in
                lhs.value.lastAccessedAt < rhs.value.lastAccessedAt
            }) else {
                return
            }

            storage.removeValue(forKey: oldest.key)
        }
    }
}

public struct TranslationCacheConfig: Equatable, Sendable {
    public var maxEntries: Int
    public var ttlSeconds: TimeInterval?

    public init(
        maxEntries: Int = 128,
        ttlSeconds: TimeInterval? = 10 * 60
    ) {
        self.maxEntries = maxEntries
        self.ttlSeconds = ttlSeconds
    }
}

public struct TranslationCacheKey: Hashable, Sendable {
    public var normalizedSourceText: String
    public var targetLanguage: LanguageCode

    public init(sourceText: String, targetLanguage: LanguageCode) {
        self.normalizedSourceText = Self.normalize(sourceText)
        self.targetLanguage = targetLanguage
    }

    private static func normalize(_ text: String) -> String {
        text
            .lowercased()
            .split(whereSeparator: { $0.isWhitespace })
            .joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

public struct TranslationCacheEntry: Equatable, Sendable {
    public var translation: TranslationSegment
    public var insertedAt: Date
    public var lastAccessedAt: Date

    public init(
        translation: TranslationSegment,
        insertedAt: Date,
        lastAccessedAt: Date
    ) {
        self.translation = translation
        self.insertedAt = insertedAt
        self.lastAccessedAt = lastAccessedAt
    }
}
