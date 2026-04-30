# ADR-0006: Контракты модулей

## Статус
Принято

## Дата
2026-04-30

## Контекст
ADR-0001 зафиксировал модульную архитектуру. Теперь нужно определить минимальные контракты между слоями, чтобы MVP можно было собирать по частям и тестировать без реальных macOS adapters.

Ключевой принцип: доменный pipeline должен быть тестируемым без ScreenCaptureKit, Speech framework, Translation framework и AppKit window.

## Решение 1: AppCore только координирует
`SessionController` связывает модули и владеет session state.

Он не должен:
- чистить overlap;
- переводить текст;
- управлять layout overlay;
- знать детали PCM conversion.

Минимальный контракт:

```text
protocol SessionControlling {
  func prepare() async
  func start() async
  func pause() async
  func stop() async
}
```

## Решение 2: AudioCapture отдаёт нормализованные AudioFrame
`AudioCapture` скрывает ScreenCaptureKit и формат источника.

Контракт:

```text
protocol AudioCapturing {
  func availableSources() async throws -> [AudioSourceDescriptor]
  func start(source: AudioSourceDescriptor) async throws -> AsyncStream<AudioFrame>
  func stop() async
}
```

MVP audio format:
- PCM;
- mono;
- 16 kHz target sample rate для SpeechEngine adapter.

## Решение 3: SpeechEngine работает с AudioFrame и выдаёт SpeechChunk
`SpeechEngine` скрывает Apple Speech и fallback mode.

Контракт:

```text
protocol SpeechRecognizing {
  func start(language: LanguageCode, mode: ProcessingMode) async throws
  func accept(_ frame: AudioFrame) async
  func events() -> AsyncStream<SpeechChunk>
  func stop() async
}
```

`SpeechChunk` может быть partial или final. Engine не решает, где заканчивается пользовательская фраза.

## Решение 4: TranscriptStabilizer - чистый доменный сервис
`TranscriptStabilizer` принимает `SpeechChunk` и события silence/restart, возвращает segment events.

Контракт:

```text
protocol TranscriptStabilizing {
  mutating func accept(_ event: TranscriptInputEvent) -> [TranscriptOutputEvent]
  mutating func flush() -> [TranscriptOutputEvent]
}
```

Он должен быть синхронным и unit-testable.

## Решение 5: TranslationEngine принимает только TranscriptSegment
`TranslationEngine` не получает raw partial speech.

Контракт:

```text
protocol Translating {
  func availability(source: LanguageCode, target: LanguageCode, mode: ProcessingMode) async -> TranslationAvailability
  func translate(_ segment: TranscriptSegment, target: LanguageCode) async throws -> TranslationSegment
}
```

MVP default: переводим только finalized segments.

## Решение 6: OverlayPresenter отделён от UI framework
`OverlayPresenter` превращает domain events в `OverlayEntry`.

Контракт:

```text
protocol OverlayPresenting {
  mutating func accept(_ event: OverlayInputEvent) -> [OverlayEntry]
  mutating func expire(now: Date) -> [OverlayEntry]
}
```

AppKit/SwiftUI слой только рендерит текущие entries.

## Решение 7: SettingsStore и SessionStore - отдельные ports
`SettingsStore`:

```text
protocol SettingsStoring {
  func load() async throws -> UserSettings
  func save(_ settings: UserSettings) async throws
}
```

`SessionStore`:

```text
protocol SessionStoring {
  func append(_ event: SessionEvent) async
  func append(segment: TranscriptSegment, translation: TranslationSegment?) async
}
```

В MVP `SessionStore` может быть in-memory/no-op.

## Решение 8: Availability - отдельный сервис, не side effect engine
Проверки доступности должны быть доступны без старта реальной сессии.

Контракт:

```text
protocol AvailabilityChecking {
  func report(settings: UserSettings) async -> AvailabilityReport
}
```

Это позволяет UI заранее показать blocking issues и recovery actions.

## Последствия
Плюсы:
- можно тестировать домен без macOS adapters;
- каждый слой имеет маленький контракт;
- проще заменить real adapters на mocks.

Компромиссы:
- больше файлов в начале проекта;
- async contracts требуют аккуратной orchestration;
- часть типов появится раньше реальной реализации.

## Follow-up
На следующем этапе нужно создать Swift Package со слоями:
- `Sources/AppCore`
- `Sources/Audio`
- `Sources/Speech`
- `Sources/Transcript`
- `Sources/Translation`
- `Sources/OverlayUI`
- `Sources/Settings`
- `Sources/Persistence`
- `Tests/TranscriptTests`
