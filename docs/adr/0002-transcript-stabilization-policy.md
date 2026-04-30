# ADR-0002: Политика стабилизации транскрипта

## Статус
Принято

## Дата
2026-04-30

## Контекст
Speech recognizer выдаёт partial-гипотезы, которые могут:
- переписывать уже показанный текст;
- дублировать overlap между обновлениями;
- дробить фразу на коротких паузах;
- создавать пропуски при рестарте распознавателя.

Если переводить raw partial напрямую, пользователь видит flicker, дубли и нестабильный перевод.

ADR-0001 выделил `TranscriptStabilizer` как отдельный доменный слой. Этот ADR фиксирует конкретную MVP-политику стабилизации.

## Решение 1: Stabilizer потребляет event stream, а не UI-state
Входные события:
- `SpeechPartial(text, timestamp, confidence?)`
- `SpeechFinal(text, timestamp, confidence?)`
- `RecognitionRestarted(timestamp)`
- `AudioSilenceWindow(durationMs, timestamp)`

Выходные события:
- `SegmentUpdated(segmentId, sourceText, status=partial)`
- `SegmentFinalized(segmentId, sourceText, finalizedAt)`
- `SegmentDropped(reason)`

`TranscriptStabilizer` владеет состоянием сборки сегментов. UI и translation layer только потребляют его события.

## Решение 2: Overlap stripping применяется к каждому partial
Для каждого входящего partial вычисляем overlap с хвостом текущего буфера.

Политика:
1. нормализовать строки для сравнения: lowercase, trim, collapsed spaces;
2. найти максимальный suffix/prefix overlap;
3. добавить только неперекрывающийся хвост;
4. сохранить исходный casing для отображения.

Цель: убрать повторы вида `...to do this to do this`, которые возникают из-за переписывания гипотез распознавателем.

## Решение 3: Dedupe делится на два уровня
Intra-segment dedupe:
- удаляет немедленные повторяющиеся n-grams внутри активного сегмента;
- особенно важен после падения confidence или недавнего restart.

Inter-segment dedupe:
- при finalization сравнивает новый сегмент с последним finalized сегментом;
- если normalized similarity выше порога, а длина почти не изменилась, сегмент отбрасывается как дубль.

MVP-параметры:
- similarity threshold: `>= 0.92`
- tiny length delta: `<= 6` символов

## Решение 4: Граница сегмента строится на pause + hold window
Пауза запускает кандидата на завершение, но finalization задерживается коротким hold window, чтобы не резать фразу слишком рано.

Правила:
- если silence >= `pauseThresholdMs`, сегмент переходит в `stabilizing`;
- ждём `finalizationHoldMs`;
- если пришло продолжение с сильным overlap, склеиваем и возвращаем сегмент в `partial`;
- иначе финализируем.

MVP-параметры:
- `pauseThresholdMs = 700`
- `finalizationHoldMs = 300`

## Решение 5: У finalization есть приоритеты
Сегмент финализируется, когда выполняется одно из условий:
1. пришёл явный `SpeechFinal`;
2. завершились pause + hold;
3. restart gap превысил safety timeout.

Приоритет:
- `SpeechFinal`;
- pause/hold;
- restart safety finalization.

MVP-параметр:
- `restartGapFinalizeMs = 900`

## Решение 6: Перед переводом нужны quality gates
Перевод запускается только если сегмент прошёл проверки:
- не пустой после normalization;
- длина >= `minCharsForTranslation`;
- не помечен как duplicate;
- status = `finalized` или status = `partial` со stability score выше порога.

MVP-политика:
- переводим только finalized segments;
- `minCharsForTranslation = 3`.

## Решение 7: UI updates проходят anti-flicker policy
`TranscriptStabilizer` отдаёт UI updates с ограничением частоты и значимости.

Правила:
- throttling partial updates через `partialUiMinIntervalMs`;
- emit только при meaningful delta;
- finalized text в overlay history не отзывается назад;
- translation replacement разрешён один раз: `draft -> final`.

MVP-параметры:
- `partialUiMinIntervalMs = 120`
- meaningful delta: минимум 2 символа или punctuation boundary.

## Решение 8: Confidence в MVP только advisory signal
`confidence` опционален и не блокирует показ текста.

В MVP:
- используем confidence как слабый сигнал для dedupe/finalization tie-breakers;
- не скрываем transcript только из-за низкого confidence.

Причина: доступность и шкала confidence зависят от режима распознавания и языка.

## Reference pseudocode
```text
onPartial(text):
  candidate = stripOverlap(active.text, text)
  candidate = intraSegmentDedupe(candidate)
  if meaningfulDelta(active.text, candidate):
    active.text = candidate
    maybeEmitPartial(active)

onSilence(duration):
  if duration >= pauseThresholdMs:
    active.status = stabilizing
    startHoldWindow(finalizationHoldMs)

onHoldExpired():
  if noContinuation:
    finalize(active)

onFinal(text):
  active.text = reconcileWithFinal(active.text, text)
  finalize(active)

finalize(segment):
  if interSegmentDuplicate(segment, lastFinalized):
    drop(segment)
  else:
    emitFinalized(segment)
    enqueueTranslation(segment)
  createNewActiveSegment()
```

## Последствия
Плюсы:
- более чистый input для TranslationEngine;
- меньше дублей и flicker;
- детерминированная обработка pause/restart boundaries.

Компромиссы:
- больше параметров для настройки;
- поведение может потребовать per-locale калибровки;
- появляется небольшая задержка из-за hold window.

## Implementation notes
Начальная структура внутри `Transcript/`:
- `SegmentAssembler`
- `OverlapStripper`
- `DuplicateFilter`
- `PauseDetector`
- `FinalizationPolicy`
- `StabilizationConfig`

Все thresholds должны жить в settings/config, а не в UI или app coordinator.

## Follow-up
Нужно сделать validation test matrix для сценариев:
1. repeated phrase partials;
2. short pause mid-sentence;
3. recognizer restart with gap;
4. fast speaker + punctuation;
5. low-confidence noisy input;
6. bilingual proper nouns.
