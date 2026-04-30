# ADR-0005: State machine сессии

## Статус
Принято

## Дата
2026-04-30

## Контекст
Pipeline приложения зависит от permission flow, availability checks, system audio capture, speech recognition, translation и overlay rendering.

Если сессия будет управляться набором boolean flags, быстро появятся противоречивые состояния: например, capture уже остановлен, speech engine ещё считает себя active, а overlay показывает stale partial.

## Решение 1: Сессия управляется явным enum
Основные состояния:
- `idle`
- `requestingPermissions`
- `checkingAvailability`
- `ready`
- `capturing`
- `recognizing`
- `translating`
- `paused`
- `stopping`
- `error`

`SessionController` является владельцем этого state machine.

## Решение 2: Permissions и availability - отдельные фазы
Permission flow и availability checks не смешиваются.

Переходы:
- `idle -> requestingPermissions`
- `requestingPermissions -> checkingAvailability`
- `checkingAvailability -> ready`
- `checkingAvailability -> error`, если есть blocking issue

Причина: permission denied и missing model pack требуют разных recovery actions.

## Решение 3: Capturing, recognizing и translating могут перекрываться во времени
State machine отражает основной активный phase, но события pipeline идут асинхронно.

Правило:
- `capturing` означает, что audio source started;
- `recognizing` означает, что speech engine получает audio frames;
- `translating` означает, что есть pending translation jobs;
- overlay может продолжать показывать entries после выхода из `translating`.

Для точного debug timeline используем events, а не только session state.

## Решение 4: Pause не уничтожает активный context
`paused` останавливает capture/recognition input, но не очищает:
- текущие finalized segments;
- последние overlay entries;
- настройки source/target language;
- availability report.

Возврат:
- `paused -> capturing`, если availability всё ещё валидна;
- `paused -> checkingAvailability`, если изменились языки или processing mode.

## Решение 5: Stop проходит через graceful shutdown
Остановка сессии идёт через `stopping`.

Порядок:
1. остановить `AudioCapture`;
2. завершить/отменить `SpeechEngine`;
3. финализировать активный transcript segment, если это безопасно;
4. отменить pending translations или дождаться короткого timeout;
5. очистить live overlay state;
6. перейти в `idle`.

MVP timeout:
- `stopTranslationDrainMs = 500`

## Решение 6: Error хранит recovery action
`error` должен содержать structured reason:
- permission denied;
- capture failed;
- speech unavailable;
- translation unavailable;
- model pack missing;
- unsupported language pair;
- engine runtime failure.

Ошибка должна включать optional `RecoveryAction`, чтобы UI не парсил текст.

## Решение 7: Segment state machine независим от session state
Состояния сегмента:
- `listening`
- `partial`
- `stabilizing`
- `finalized`
- `translating`
- `translated`
- `expired`
- `dropped`

`TranscriptStabilizer` владеет segment state. `SessionController` не должен вручную редактировать внутренние segment transitions.

## Решение 8: Все переходы логируются как события
Каждый session transition пишет событие:
- previous state;
- next state;
- reason;
- timestamp.

В MVP это debug log. Позже эти события могут стать session timeline.

## Основные переходы
```text
idle
  -> requestingPermissions

requestingPermissions
  -> checkingAvailability
  -> error

checkingAvailability
  -> ready
  -> error

ready
  -> capturing
  -> checkingAvailability

capturing
  -> recognizing
  -> paused
  -> stopping
  -> error

recognizing
  -> translating
  -> paused
  -> stopping
  -> error

translating
  -> recognizing
  -> paused
  -> stopping
  -> error

paused
  -> capturing
  -> checkingAvailability
  -> stopping

stopping
  -> idle

error
  -> checkingAvailability
  -> idle
```

## Последствия
Плюсы:
- меньше невалидных комбинаций состояния;
- проще тестировать permission/model edge cases;
- UI получает понятные states и recovery actions.

Компромиссы:
- нужно дисциплинированно проводить все side effects через `SessionController`;
- debug timeline требует событий поверх session state;
- часть pipeline работает асинхронно и не может быть описана только одним enum.

## Follow-up
Нужно добавить contract tests для:
1. permission denied;
2. missing offline model в `offlineOnly`;
3. pause/resume без потери overlay history;
4. graceful stop с pending translation;
5. runtime speech failure.
