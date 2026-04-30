# ADR-0001: Базовая архитектура нативного аудио-оверлея для перевода

## Статус
Принято

## Дата
2026-04-30

## Контекст
Мы строим нативный macOS-оверлей для перевода речи из системного аудио.

Базовая архитектура объединяет:
- модульные границы в духе OST;
- минимализм продукта в духе Subtitle;
- явный слой стабилизации текста между распознаванием и переводом.

Известные ограничения и риски:
- partial-результаты распознавания шумные и могут перекрываться;
- сегментация только по паузам не идеальна;
- рестарты распознавателя могут давать пропуски и дубликаты;
- offline-режим зависит от установленных локальных speech/translation моделей.

## Решение 1: Продуктовый scope - audio-first native translation overlay
Мы не позиционируем приложение как универсальный AI-переводчик.

Основное обещание продукта:
1. захватывать выбранный системный аудиоисточник;
2. нативно транскрибировать речь;
3. нативно переводить текст;
4. показывать результат поверх экрана;
5. работать локально, когда системные модели доступны.

## Решение 2: Стабилизация текста - отдельный доменный слой
Целевая цепочка:

`AudioCapture -> SpeechEngine -> TranscriptStabilizer -> TranslationEngine -> OverlayPresenter`

Мы не переводим raw partial-результаты напрямую.
`TranscriptStabilizer` нужен, чтобы поглощать шум сегментации, overlap, дубликаты и flicker.

## Решение 3: Модульная архитектура со строгими зонами ответственности
Целевые границы модулей:
- `AppCore`: жизненный цикл, permissions flow, wiring, orchestration.
- `AudioCapture`: выбор источника, start/stop, выдача PCM.
- `SpeechEngine`: адаптер над Speech, partial/final events, поведение source language.
- `Transcript`: assembly, dedupe, overlap stripping, pause detection, finalization.
- `Translation`: перевод стабилизированных сегментов, availability checks, cache.
- `OverlayUI`: только presentation и interaction.
- `SettingsStore`: пользовательские настройки и runtime-параметры.
- `SessionStore`: интерфейс под историю, экспорт и debug timeline; полноценная реализация позже.

Бизнес-логика не должна накапливаться в одном крупном app-state объекте.

## Решение 4: Доменные сущности не смешиваются
Мы держим отдельные модели под разные уровни pipeline:
- `AudioFrame`
- `SpeechChunk`
- `TranscriptSegment`
- `TranslationSegment`
- `OverlayEntry`

Инварианты:
- `SpeechChunk != TranscriptSegment`
- `TranscriptSegment != OverlayEntry`

Это защищает проект от ситуации, где raw recognition, stabilized transcript и UI-state становятся одной разрастающейся структурой.

## Решение 5: Состояния должны быть явными
Состояния сессии:
- `idle`
- `requestingPermissions`
- `ready`
- `capturing`
- `recognizing`
- `translating`
- `paused`
- `error`

Состояния сегмента:
- `listening`
- `partial`
- `stabilizing`
- `finalized`
- `translated`
- `expired`

Явные состояния уменьшают двусмысленность вокруг рестартов, задержанного перевода и expiry в оверлее.

## Решение 6: MVP намеренно узкий
Входит в MVP:
- один системный аудиоисточник;
- один source language;
- один target language;
- on-device preference;
- compact combined overlay;
- partial transcription;
- finalized translation;
- speech pause threshold;
- graceful permission flow.

Не входит в MVP:
- split mode;
- session history UI;
- export;
- auto language detection;
- multiple overlay windows;
- advanced accessibility hooks;
- glossary;
- speaker separation.

## Решение 7: Native-first и дисциплина зависимостей
Стек по умолчанию: Apple-native frameworks для capture, speech и translation.

Цель MVP: ноль внешних runtime-зависимостей, пока не появится сильная продуктовая причина добавить их.

## Решение 8: Settings и observability закладываются рано
`SettingsStore` обязателен для пользовательских настроек и параметров поведения.

`SessionStore` и `EventLogger` вводятся как контракты заранее, даже если их реализация в MVP будет минимальной. Это снижает риск архитектурной переделки, когда появятся история, экспорт и debug timeline.

## Последствия
Плюсы:
- предсказуемый и тестируемый pipeline;
- меньше flicker и дублей в переводе;
- понятные границы ответственности;
- ниже риск перегрузить первый релиз.

Компромиссы:
- больше проектирования в stabilizer/state handling;
- первый прототип чуть медленнее, чем монолитный pipeline;
- часть продуктовых возможностей откладывается.

## Следующие ADR
Нужно отдельно зафиксировать:
1. стратегию сегментации и finalization;
2. offline availability policy и fallback-поведение;
3. правила rendering для overlay: expiry, max lines, partial/final blending;
4. telemetry/logging и privacy boundaries.
