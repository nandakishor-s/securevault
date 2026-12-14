# SecureVault

An offline password manager for Android and iOS, built with Flutter.

<p align="center">
  <a href="https://github.com/nandakishor-s/securevault/releases/latest">
    <img src="https://img.shields.io/badge/Download-APK-3D5AFE?style=for-the-badge&logo=android&logoColor=white" alt="Download APK">
  </a>
  <a href="https://github.com/nandakishor-s/securevault/releases/latest">
    <img src="https://img.shields.io/github/v/release/nandakishor-s/securevault?style=for-the-badge&label=Release&color=7C4DFF" alt="Latest release">
  </a>
</p>

<p align="center"><sub>Android 7.0+ · 64-bit phones · <a href="https://github.com/nandakishor-s/securevault/releases/latest">install guide and SHA-256</a></sub></p>

![Architecture](docs/architecture.png)

![Key hierarchy and encryption](docs/encryption-flow.png)

## Security design

| Layer | What it does |
|---|---|
| Encryption at rest | The whole vault (entries + settings) is one AES-256-GCM encrypted file in app-private storage. Tampering is detected. |
| Master password | Turned into a key with **Argon2id** (32 MiB, random 128-bit salt). That key wraps a random 256-bit vault key. |
| Phone-lock unlock | A copy of the vault key is kept in **Android Keystore / iOS Keychain**. The hardware releases it only after fingerprint, face, PIN or pattern. |
| Account recovery | Optional. Resets a forgotten master password with the phone lock **and** three security answers. The answers (Argon2id) are mixed with a random 256-bit secret held in secure hardware, so neither one works alone. Wrong answers are rate-limited after 3 tries. |
| Brute-force guard | 5 free attempts, then a delay starting at 30 s that doubles each time, up to 1 hour. |
| Offline | No `INTERNET` permission. Cloud and device-transfer backups are disabled. |
| Screen privacy | `FLAG_SECURE` blocks screenshots, recording and the Recents preview. The app is covered when it goes to the background. |
| Auto-lock | On leaving the app (configurable) and after 5 min idle. Keys are zeroed and decrypted data is dropped on lock. |
| Encrypted backup | Settings → Backup & restore saves a `.svbackup` file encrypted with its own backup password (Argon2id + AES-256-GCM). The file reveals nothing, not even the number of items. You can restore it on a new phone during setup, or merge or replace items in an existing vault. |
| Clipboard | Copies are marked sensitive (Android 13+) and cleared after 30 s (configurable). |

A forgotten master password can be reset with account recovery. Changing it in Settings takes the same steps: phone lock, then security questions. If neither was set up, or the phone's screen lock was removed, the data can only come back from a backup. That is by design.

## Build

```bash
flutter test
flutter build apk --release --split-per-abi    # Android APKs in build/app/outputs/flutter-apk/
flutter build appbundle --release              # for Play Store (smallest download)
flutter build ipa                              # iOS (needs macOS + Xcode)
```

Release builds are signed with the private key `android/securevault-release.jks`, whose passwords are in `android/key.properties`. Both files are git-ignored. **Back them up somewhere safe.** If you lose them, you can never ship an update that installs over existing copies of the app.

## Install (Android)

Download the APK from the [latest release](https://github.com/nandakishor-s/securevault/releases/latest), open it, and allow "Install unknown apps" when asked.

## Code map

- `lib/core/crypto.dart`: AES-GCM and Argon2id
- `lib/core/vault_repository.dart`: encrypted file format, atomic writes, attempt guard
- `lib/core/device_key_store.dart`: hardware-backed phone-lock unlock
- `lib/core/recovery.dart`: security questions combined with the hardware secret
- `lib/core/backup.dart`: portable encrypted backup format
- `lib/core/vault_controller.dart`: lock/unlock state, auto-lock, persistence
- `lib/ui/`: screens (adaptive: single pane on phones, list and detail on tablets/foldables)
- `android/app/src/main/kotlin/.../MainActivity.kt`: FLAG_SECURE and sensitive clipboard

Diagrams: `python3 tool/generate_diagrams.py docs` (SVG; PNGs rendered with headless Chrome).
Icons: `flutter test tool/generate_icons.dart`.

## Contact

Built by [@nandakishor-s](https://github.com/nandakishor-s).
For questions, feedback or opportunities, email **nandakishor007.official@gmail.com**.
To report a bug, please [open an issue](https://github.com/nandakishor-s/securevault/issues).
