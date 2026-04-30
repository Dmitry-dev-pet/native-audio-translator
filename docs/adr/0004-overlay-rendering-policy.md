# ADR-0004: Политика отображения overlay

## Статус
Принято

## Дата
2026-04-30

## Контекст
Оверлей - последняя стадия pipeline:

`TranscriptStabilizer -> TranslationEngine -> OverlayPresenter -> OverlayUI`

Он должен быть компактным, предсказуемым и не превращаться в debug panel. Пользователь смотрит видео, звонок или презентацию, поэтому overlay обязан занимать минимум внимания и показывать только актуальный текст.

## Решение 1: MVP использует compact combined overlay
В MVP поддерживается один режим:
- source transcript и translation в одном compact bubble;
- fixed always-on-top window;
- drag для изменения позиции;
- lock/unlock для защиты от случайного перетаскивания.

Split mode и multi-window режимы откладываются.

## Решение 2: Overlay показывает разные уровни уверенности визуально
Статусы отображения:
- `partial`: live source text, визуально легче;
- `stabilizing`: source text удерживается без резких изменений;
- `finalized`: source text считается закреплённым;
- `translated`: показывается translation;
- `expired`: entry удаляется из видимой истории.

Правило: finalized text нельзя откатывать назад. Можно только добавить translation или заменить draft translation на final translation.

## Решение 3: История ограничена последними N entry
Overlay показывает последние `maxVisibleEntries`.

MVP default:
- `maxVisibleEntries = 3`

При переполнении старые entries скрываются первыми. Скрытие не удаляет сегменты из `SessionStore`, если он включён.

## Решение 4: Expiry управляется на уровне OverlayEntry
У каждого `OverlayEntry` есть `expiresAt`.

MVP default:
- finalized entry живёт `subtitleExpiryMs = 6000`;
- partial entry не expire-ится, пока активен соответствующий segment;
- translated entry наследует expiry source segment, но может продлить его на `translationGraceMs`.

MVP parameter:
- `translationGraceMs = 1500`

## Решение 5: Partial updates throttled до попадания в UI
Overlay не должен сам решать, какие partial updates значимы.

`TranscriptStabilizer` уже применяет anti-flicker policy, а `OverlayPresenter` дополнительно защищает UI от слишком частого repaint.

MVP parameter:
- `overlayRenderMinIntervalMs = 80`

## Решение 6: Source и translation имеют стабильное размещение
В combined mode:
- source text находится сверху;
- translation text находится ниже;
- если translation ещё нет, нижняя строка резервируется только при необходимости;
- если source скрыт настройкой, translation занимает основной visual weight.

MVP default:
- source visible: `true`
- translation visible: `true`

## Решение 7: Max lines важнее полного текста
Оверлей не должен резко расти по высоте.

MVP defaults:
- `sourceMaxLines = 2`
- `translationMaxLines = 3`

Если текст не помещается, UI использует line clamp. Полный текст остаётся в `SessionStore`/debug timeline, когда они включены.

## Решение 8: Runtime warnings не захватывают overlay
Overlay может показать компактный status line, но не должен становиться экраном ошибок.

Допустимые статусы:
- missing translation pack warning;
- network fallback active;
- microphone/speech permission pending;
- paused.

Blocking recovery живёт в settings/menu bar flow.

## Доменные типы
Минимальная структура:

```text
struct OverlayEntry {
  id: OverlayEntryID
  source: String
  translation: String?
  displayState: OverlayDisplayState
  createdAt: Date
  updatedAt: Date
  expiresAt: Date?
}

enum OverlayDisplayState {
  case partial
  case stabilizing
  case finalized
  case translated
  case warning
  case expired
}
```

## Последствия
Плюсы:
- overlay остаётся спокойным и компактным;
- UI не принимает доменные решения о стабилизации;
- правила expiry и max lines можно тестировать отдельно.

Компромиссы:
- часть полного текста может быть визуально обрезана;
- split mode откладывается;
- нужен отдельный `OverlayPresenter`, а не прямое обновление view из translation layer.

## Follow-up
Нужно отдельно решить:
1. точные visual tokens: opacity, font size, blur, background;
2. keyboard shortcuts для lock/pause;
3. поведение overlay на нескольких displays;
4. accessibility labels для overlay controls.
