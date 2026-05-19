# Speechy

Speechy is a hidden macOS menu bar dictation app. Double-press `fn` to start recording, press `fn` once while recording to transcribe with the bundled `gpt-4o-mini-transcribe` deployment and paste into the active text field, or double-press `fn` while recording to cancel.

## Build

```bash
xcodegen generate
xcodebuild -project Speechy.xcodeproj -scheme Speechy -configuration Debug build
```

## Setup

Speechy needs:

- Microphone access for recording.
- Accessibility access for global hotkey monitoring and pasting into the active app.
- Apple's built-in double-`fn` Dictation shortcut disabled in System Settings > Keyboard.
- An API key saved in Speechy Setup or available as `AZURE_OPENAI_API_KEY`.

The default endpoint and deployment come from `azure-foundry-models.md`.
