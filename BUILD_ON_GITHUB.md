# Android build

Use the **Build VoiceNote Offline 1.4** workflow on main. A push to main or a manual run builds and saves an ARM64 Android artifact. A manual 1.4.0 build on main publishes the APK as a GitHub release when that tag is absent. Existing releases are never replaced.

The workflow uses Flutter 3.38.1, JDK 17, Android platforms 34–36, NDK 29.0.13113456 and CMake 3.22.1. It generates the Android wrapper with package com.offlinevoice.voice_note_offline, configures sharing, sets the icon, runs tests, downloads the models and builds the APK. Use the same commands locally from the project root. The preparation script adjusts cached plugin build files. Use a separate PUB_CACHE if sharing a development environment.

The generated Flutter project signs with a temporary development key. Use a consistent private signing key for future in-place upgrades. Do not commit a signing key or user audio.

## Verification

Run the widget test, both Dart checks under tests and Python unit tests from the workflow. On a device, check sharing a real Opus recording in airplane mode. Try Base and Small Q5 with the same recording, toggle cleanup and compare raw text before applying corrections. Test faint voices and code-switching. Measure word error rate against consented, manually transcribed recordings before making accent-accuracy claims.
