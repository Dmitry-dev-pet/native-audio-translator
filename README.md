# Native Audio Translator

Native Audio Translator is a native macOS prototype for live subtitles and translation. It can work in two modes:

- Audio mode: capture system audio, recognize speech, stabilize transcript fragments, translate them, and show the result in an overlay.
- Video/OCR mode: capture a selected screen region, recognize text with Apple Vision OCR, stabilize partial OCR results, translate them, and show live translated subtitles.

The project is built as a Swift Package and targets macOS 15.

## Why It Exists

The goal is to build a local-first translation overlay for real desktop workflows: calls, videos, streams, presentations, and screen content where copying text is not possible.

The architecture intentionally separates capture, recognition, stabilization, translation, and rendering. That keeps the pipeline testable without real macOS adapters and avoids mixing raw partial recognition results with final UI state.

## Features

- macOS menu bar app with SwiftUI `MenuBarExtra`.
- Audio translation pipeline based on ScreenCaptureKit, Apple Speech, transcript stabilization, Apple Translation, and overlay rendering.
- Video/OCR translation pipeline based on ScreenCaptureKit frames, Apple Vision OCR, OCR text stabilization, Apple Translation, and overlay rendering.
- Mouse-based OCR region selection across displays.
- Persistent OCR region and optional visible OCR region marker.
- Runtime permission flow for Screen Recording and Speech Recognition.
- App commands via `/tmp/native-audio-translator-command` for quick control from scripts or agents.
- Local `.app` bundle builder with ad-hoc local code signing.
- Diagnostics and validation executables for checking availability and runtime behavior.

## Architecture

Target pipeline for audio subtitles:

```text
AudioCapture -> SpeechEngine -> TranscriptStabilizer -> TranslationEngine -> OverlayPresenter
```

Target pipeline for video/OCR subtitles:

```text
VideoCapture -> OCRRecognizer -> OCRStabilizer -> TranslationEngine -> OverlayPresenter
```

Main modules:

- `Audio`: system audio capture contracts and ScreenCaptureKit backend.
- `Speech`: Apple Speech adapter and speech event contracts.
- `Transcript`: normalization, duplicate filtering, overlap stripping, and finalization policy.
- `Video`: screen video capture contracts and region-aware ScreenCaptureKit backend.
- `OCR`: Apple Vision OCR adapter and OCR stabilizer.
- `Translation`: Apple Translation adapter, cache, and translation contracts.
- `OverlayUI`: overlay presentation state and AppKit overlay window controller.
- `AppCore`: assembly, runtime wiring, permission flow, session state, and pipelines.
- `Settings`: user settings and selected subtitle source mode.
- `Persistence`: session storage contracts and in-memory implementation.

Architecture decisions are documented in `docs/adr/`.

## Repository Layout

```text
Package.swift
Sources/
  NativeAudioTranslatorApp/          # menu bar app and OCR region UI
  NativeAudioTranslatorCore/         # domain contracts, adapters, and pipelines
  NativeAudioTranslatorDiagnostics/  # runtime diagnostics executable
  NativeAudioTranslatorValidation/   # validation executable
scripts/
  build-app-bundle.sh
  open-app.sh
  run-app.sh
  run-bundled-app.sh
packaging/macos/Info.plist
docs/adr/
```

## Build

```bash
swift build
```

Build a local `.app` bundle:

```bash
./scripts/build-app-bundle.sh
```

The script creates:

```text
.build/NativeAudioTranslator.app
```

It also creates a local code-signing keychain under `.build/` when needed so macOS permissions belong to the app bundle rather than a transient command-line executable.

## Run

For normal local testing, run the bundled app:

```bash
./scripts/run-bundled-app.sh
```

Or open the existing bundle:

```bash
./scripts/open-app.sh
```

The app exposes a menu bar control surface with:

- audio vs video/OCR mode selection;
- source and target language selection;
- permission checks;
- OCR region selection;
- start/stop controls;
- live source and translation preview.

## Permissions

The app needs macOS permissions depending on mode:

- Screen Recording: required for ScreenCaptureKit audio/video capture.
- Speech Recognition: required for Apple Speech audio transcription.

The menu includes buttons to open the relevant System Settings panes.

## Command Control

The app watches this file for simple commands:

```text
/tmp/native-audio-translator-command
```

Supported command names include:

- `start-audio`
- `start-video`
- `start-ocr`
- `select-region`
- `select-ocr-region`
- `show-marker`
- `hide-marker`
- `mode-audio`
- `mode-video`
- `mode-ocr`
- `stop`

This is useful for agent-driven local testing without manually clicking the menu every time.

## Runtime Logs

The app writes lightweight status and runtime logs under `/tmp`, including:

```text
/tmp/native-audio-translator-app-status.log
/tmp/native-audio-translator-ocr-region.txt
/tmp/native-audio-translator-ocr-region-marker-visible.txt
```

## Current Status

This is an MVP/prototype, not a polished distributed product.

Implemented:

- native app shell;
- audio and video/OCR mode contracts;
- live OCR adapters;
- selected OCR region support;
- OCR marker UI;
- partial OCR translation flow;
- local app bundle build flow;
- ADR documentation for the architecture.

Still expected before public release:

- stronger end-to-end automated tests around live adapters;
- UX pass for first-run permissions;
- clearer export/history UI;
- release signing and notarization;
- product README screenshots or demo video.

## Portfolio Notes

This project demonstrates:

- native macOS app development with Swift, SwiftUI, AppKit, ScreenCaptureKit, Speech, Vision, and Translation;
- agent-friendly architecture with explicit module contracts and ADRs;
- real-time AI pipeline design with noisy partial results, stabilization, deduplication, and overlay rendering;
- practical desktop automation around permissions, app bundling, and local diagnostics.
