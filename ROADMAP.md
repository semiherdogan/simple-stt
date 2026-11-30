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
- Downloading on-device dictation languages from Settings, performed by macOS.
- Lowering the system volume while recording, as an option.

## Next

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

## Decided against

- **Prompt and language fields for the OpenAI-compatible engine.** The provider used during development rejects both with HTTP 400. The prompt setting was built, then removed. Either can return if a provider that accepts them becomes a target.
- **Automatic fallback from the on-device engine to the network.** A failure of the local engine is shown as a failure. Audio never leaves the Mac unless the remote engine is selected.
- **Transcription history.** Only the most recent transcription is kept, in memory, until the app quits.
- **A setting to turn clipboard restore off.** It is always on.
- **Using the asset status API to detect installed languages.** Measured: `AssetInventory.status(forModules:)` reported `supported` for installed and for missing languages alike, and a missing language fails at analysis with `SFSpeechErrorDomain` code 3. The app compares against `DictationTranscriber.installedLocales` instead.
- **A waveform sensitivity setting.** A fixed scale fit one microphone and saturated on a louder one, and a USB microphone with a constant offset in its signal showed high bars in silence. The level is now measured around the signal's mean and the bars scale themselves to the microphone. Only the display is affected.
