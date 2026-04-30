# ADR-0003: Offline availability и fallback policy

## Статус
Принято

## Дата
2026-04-30

## Контекст
Продукт обещает нативный audio-first перевод на macOS и должен работать локально, когда системные модели доступны.

При этом availability не бинарная:
- speech recognition может быть on-device или server-based;
- on-device speech model может отсутствовать для выбранного source language;
- translation language pack может быть не установлен;
- Apple Translation доступен только на поддерживаемых версиях macOS;
- пользователь может явно предпочесть offline-only режим.

Нужно зафиксировать поведение заранее, чтобы `SpeechEngine`, `TranslationEngine`, `SettingsStore` и UI не принимали разные решения о fallback.

## Решение 1: Availability проверяется до старта сессии
Перед переходом в `ready` приложение проверяет:
- разрешения на ScreenCaptureKit/system audio;
- разрешение Speech;
- поддержку source language для speech recognition;
- доступность on-device speech, если включён offline-only;
- поддержку translation source/target пары;
- наличие translation language pack, если включён offline-only.

Результат проверки оформляется как `AvailabilityReport`, а не как строка ошибки.

## Решение 2: Offline preference имеет три режима
В `SettingsStore` храним `ProcessingMode`:
- `preferOnDevice`
- `allowNetworkFallback`
- `offlineOnly`

MVP default:
- `preferOnDevice`

Поведение:
- `preferOnDevice`: сначала пробуем локальные модели, если недоступно - показываем предупреждение и можем fallback на network-capable path.
- `allowNetworkFallback`: разрешаем server-based speech/translation fallback без блокировки, но показываем статус.
- `offlineOnly`: не запускаем сессию, если нужные локальные модели недоступны.

## Решение 3: Speech и Translation имеют независимую availability
Speech availability и Translation availability не смешиваются.

Примеры:
- speech доступен локально, translation pack отсутствует;
- speech требует network fallback, translation доступен локально;
- speech source language поддержан, но translation pair не поддержана.

`AvailabilityReport` должен возвращать отдельные статусы:
- `speechStatus`
- `translationStatus`
- `captureStatus`
- `blockingIssues`
- `warnings`

## Решение 4: Missing packs - это recoverable condition
Отсутствие локальной модели не считается crash/error.

Состояние сессии:
- в `offlineOnly` это blocking issue;
- в `preferOnDevice` это warning с возможным fallback;
- в `allowNetworkFallback` это informational warning.

UI должен показывать короткое действие:
- открыть системные настройки языка/моделей, если доступен deep link;
- иначе показать инструкцию в settings panel.

## Решение 5: Никакого silent network fallback в offline-only
Если пользователь выбрал `offlineOnly`, приложение не должно незаметно уходить в network-backed режим.

Правило:
- `offlineOnly` + missing local speech model = session не стартует;
- `offlineOnly` + missing translation pack = session не стартует;
- `offlineOnly` + unsupported pair = session не стартует.

Это важная privacy boundary.

## Решение 6: Runtime degradation фиксируется событиями
Если во время сессии engine меняет режим или теряет доступность, это событие должно пройти через `EventLogger`.

События:
- `SpeechModeChanged(onDevice: Bool)`
- `TranslationModeChanged(onDevice: Bool)`
- `AvailabilityWarningRaised(code)`
- `AvailabilityBlockingIssueRaised(code)`

В MVP эти события могут писаться только в debug log, без user-facing history UI.

## Решение 7: Overlay не должен становиться экраном ошибок
Overlay показывает рабочий результат и компактные runtime statuses.

Blocking/recovery UX живёт в:
- permission flow;
- settings panel;
- menu bar status;
- optional compact warning line.

Overlay не должен превращаться в большой troubleshooting panel.

## Решение 8: Cache не подменяет availability
`TranslationCache` может вернуть недавний перевод для уже виденного сегмента, но cache hit не означает, что translation engine доступен.

Availability проверяется отдельно.
Cache - оптимизация latency и dedupe, а не fallback mechanism.

## Доменные типы
Минимальные типы:

```text
enum ProcessingMode {
  case preferOnDevice
  case allowNetworkFallback
  case offlineOnly
}

struct AvailabilityReport {
  captureStatus: CaptureAvailability
  speechStatus: SpeechAvailability
  translationStatus: TranslationAvailability
  blockingIssues: [AvailabilityIssue]
  warnings: [AvailabilityIssue]
}

struct AvailabilityIssue {
  code: AvailabilityIssueCode
  message: String
  recoveryAction: RecoveryAction?
}
```

## MVP policy table
```text
preferOnDevice + local models available:
  start locally

preferOnDevice + speech local missing:
  warn, allow speech fallback if system supports it

preferOnDevice + translation pack missing:
  warn, allow translation fallback if system supports it

allowNetworkFallback + local models missing:
  start with status indicator

offlineOnly + any required local model missing:
  block session start with recovery action
```

## Последствия
Плюсы:
- понятное privacy-поведение;
- меньше скрытых network fallback;
- единая точка принятия решений;
- проще тестировать permission/model edge cases.

Компромиссы:
- нужен отдельный `AvailabilityReport`;
- UI должен уметь показывать warnings и blocking issues;
- часть recovery зависит от возможностей macOS и доступных system settings links.

## Follow-up
Нужно отдельно описать:
1. конкретные `AvailabilityIssueCode`;
2. тексты user-facing сообщений на русском и английском;
3. способ проверки installed translation packs;
4. fallback UX для macOS ниже версии с Apple Translation framework.
