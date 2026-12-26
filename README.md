# VoiceNote Offline 2.0.0

- Fast uses Base and Balanced uses Small Q5. Both work offline out of the box.
- For **Trini Pro**, choose Offline in settings, select Trini Pro, then import the separate accento-q4.bin file from Files. It uses a Trinidadian Creole English adapter merged into Whisper Large v3 Turbo. The app verifies the 524 MB model before installation.
- For **Maximum**, import Accento first and download Parakeet once over Wi-Fi (661 MB). Open Compare versions after transcription to review up to 50 differences. Neither transcript is guaranteed correct.
- Edit a word or phrase, then tap Learn a correction to save a proposed replacement locally. Similar-sounding name suggestions need your approval.
- Neural noise reduction and estimated speaker labels are optional. Compare versions shows the dominant speaker for each Whisper segment. Mixed voices may share one label. These tools and Maximum support clips up to 30 minutes and need extra memory.

No Trinidadian accuracy benchmark or on-device speed measurement has been established for this build. Check names, numbers and dialect spellings against the recording.

## Get started

1. Download the APK from a completed release and open it on your phone. If you use an Actions artifact, unzip it first. Android can update a previous installation only when the signing certificate matches. Save important text and preferences before removing a differently signed version.
2. Tap the sliders, choose Offline, enable **Trini mode** and tap **Done**. Use English or Auto-detect for Trinidadian speech. An explicit non-English language disables the dialect rules.
3. Share a recording from WhatsApp to VoiceNote Offline or tap **Choose audio**. Tap **Transcribe offline**. Edit the result, expand the editor, copy or share.
4. Tap **Compare versions** to see the raw text, the dialect version, the English version and any proposed retry. Selecting a version replaces current edits.

## Other features

- Trini mode adds local expressions and place names to the recognition prompt. It selects English for offline auto-detect. Accuracy varies by speaker, accent and recording.
- **Keep dialect** preserves recognized wording apart from your saved corrections. **Standard English** expands a limited set of common phrases. For example, “Allyuh coming down south or wah?” becomes “Are you all coming down south or what?” Check the raw version for important details. This is a rule-based aid, not a complete translator.
- Add a name in Vocabulary or enter one correction per line, such as `Dee Bay => Debe`. Corrections match whole phrases without regard to case. Tap Done to save locally. Clear and save to remove. The app only remembers corrections you explicitly save.
- **Clean up speech** applies a high-pass filter, mild steady-noise reduction and dynamic gain. Disable it if it changes quiet speech. **Skip silence** has a separate switch for faint voices.
- **Review unclear speech** checks up to three short, timestamped passages per note when using Tiny or Base offline. It looks for repetition, unusual speech density and inaudibility markers. These are heuristics, not model confidence scores. It retries those passages from the original recording with Small Q5 and offers a separate alternative when appropriate.
- Select **Small Q5** for an entire recording if Base struggles. It uses a 190 MB quantized model. Base uses 148 MB. The APK bundles both and Silero VAD. Allow additional free space for local model copies and decoded audio. The three smaller model families can remain in memory briefly between recordings.

## Privacy

Offline recognition runs locally. Other models require a one-time download or import. Optional online mode sends the selected audio and vocabulary hints to Groq only after you enter a key, approve the recording and submit. The API key stays in memory. Personal replacement rules run locally. Saved settings and vocabulary are in the app's private storage. Temporary WAV files are removed after processing. File picker and OS caches may persist. Copy any important transcript before changing recordings.

## Build and test

See [Build on GitHub](BUILD_ON_GITHUB.md) and the [workflow](.github/workflows/build-android-apk.yml). The source archive excludes large recognition weights. The build downloads them and verifies their hashes. Android is the target for this release. The older iOS templates are untested.

Model sources and licenses are listed in [assets/models](assets/models/README.txt). DM Sans uses the [SIL Open Font License](assets/fonts/OFL.txt).
