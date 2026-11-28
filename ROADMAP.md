# Roadmap

SimpleSTT is in daily personal use. This file lists what is planned next and what was deliberately left out, with the measurements behind each decision.

## Working today

- Push-to-talk dictation from the menu bar, pasted into the frontmost app, with the previous clipboard restored.
- Two engines: an OpenAI-compatible HTTP endpoint and Apple on-device dictation (`DictationTranscriber`).
- Recordable modifier-only shortcuts, each with its own dictation language (the language applies to the on-device engine).
- Recording overlay: Notch, Top Center or Bottom Center.
- Custom HTTP headers and the API key stored in the Keychain.
- Copy Last Transcription, launch at login, `make install`.
- A welcome window on first launch that explains and requests the two permissions.
- A time limit on on-device analysis, so a stalled transcription fails instead of hanging.

## Next

### Download on-device languages from Settings

Today the language pickers list only languages already installed on the Mac. Installing another one means leaving the app.

- Use Apple's own asset delivery: `AssetInventory.assetInstallationRequest(supporting:)` followed by `downloadAndInstall()`, with its `Progress` shown in Settings. The app downloads nothing itself and hosts no models.
- List supported but not installed languages in a separate group with a Download action.
- Measured: a language that is supported but not installed fails at analysis with `SFSpeechErrorDomain` code 3. `AssetInventory.status(forModules:)` reported `supported` for installed and for missing languages alike, so it cannot be used to tell them apart. `DictationTranscriber.installedLocales` and a non-nil installation request can.

### Custom terms for the on-device engine

Names and technical terms are sometimes misheard, mostly English terms inside Turkish speech.

- Mechanism: `AnalysisContext.contextualStrings`, which biases the recognizer itself. This is not a find-and-replace pass over the output, and no such pass is planned.
- Measured on one English sample: with the English model the bias is strong enough that a deliberately misspelled term replaced the correct word in the output. With the Turkish model the same kind of hint changed nothing.
- Open question: whether it helps for English terms spoken inside Turkish sentences. That needs a recorded Turkish sample before any UI is built. If it does not help there, drop the idea.

### Checks still owed

- Custom headers against an access proxy with its bypass rule turned off.
- Dictation with a Bluetooth headset connected, since a microphone change during recording fails the dictation by design.

## Later

- Developer ID signing and notarization. Releases are ad-hoc signed today, so macOS blocks the first launch and Accessibility has to be granted again after an update.
- Provider presets and multiple provider profiles.
- Turkish interface.
- Shortcuts that include a non-modifier key. This needs an event tap that can consume the key, where today's listen-only monitors cannot.
- Toggle recording mode (press to start, press again to stop).
- Microphone selection. The system default input is used today.
- Optional waveform display sensitivity slider in Settings if mic levels vary. Keep the current calibration as the default; affect visualization only, not microphone gain, recorded audio or recognition.

## Decided against

- **Prompt and language fields for the OpenAI-compatible engine.** The provider used during development rejects both with HTTP 400. The prompt setting was built, then removed. Either can return if a provider that accepts them becomes a target.
- **Automatic fallback from the on-device engine to the network.** A failure of the local engine is shown as a failure. Audio never leaves the Mac unless the remote engine is selected.
- **Transcription history.** Only the most recent transcription is kept, in memory, until the app quits.
- **A setting to turn clipboard restore off.** It is always on.
