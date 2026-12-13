# Messages

An Android SMS app for India that understands money: transactions, OTPs, bills and auto-debits.
Everything is worked out on the phone. Messages never leave it.

## Features

- **Inbox with categories:** Personal, Transactions, OTP, Updates, Offers (plus Bills and Spam,
  hidden by default). Reorder, hide, pick the chip the inbox opens on, and make up to three of
  your own chips from senders and keywords.
- **OTPs:** a copy button on the row while the code is valid, and a Copy action on the
  notification. Optional auto-delete.
- **Bills:** found in bank, card, insurance and utility SMS. Due dates, partial payments, the
  payment SMS that settled a bill, reminders, and names you give each card or account.
- **Auto-pay:** upcoming UPI Autopay, card e-mandate and NACH debits for the next 7 days, with a
  warning when the last reported balance won't cover one.
- **Transactions:** balances and card limits, a transactions list, and CSV export.
- **Search:** full-text search on the phone, with filters for date, type, debit/credit and SIM.
- **Safety:** scam warnings for phishing messages, spam detection, an app lock, a recycle bin
  and auto-delete rules, each with a Never option.
- **Updates:** checks this repository's releases once a day and offers new versions.

## Privacy

- No account, no analytics, no servers.
- Message content is processed on the phone only.
- The only network request reads this repository's latest release (version number and APK) to
  offer updates. It can be turned off in Settings → Updates.

## Requirements

- Android 14 (API 34) or later.
- To send and receive, Messages must be the default SMS app. Android asks when you open it.

## Install

Download the APK from the [latest release](https://github.com/SonuSinghRajpoot/messages/releases/latest)
and open it. Android may ask you to allow installs from your browser or file manager first.

Messages has its own package name (`com.mysms.flutter`), so it installs alongside Google Messages
and doesn't replace or change it.

## Build

The UI is Flutter. The SMS engine is Kotlin under `android/app/src/main/kotlin`, connected through
a method channel (`lib/engine.dart` ↔ `bridge/Bridge.kt`).

```sh
flutter pub get
flutter analyze
flutter test
(cd android && ./gradlew :app:testDebugUnitTest)
flutter build apk --release --target-platform android-arm64
```

Needs Flutter 3.38 or later, and JDK 17 or later.

### Release signing

Updates install only over a build signed with the same key. Create `android/key.properties`
(git-ignored) that points to your keystore:

```properties
storeFile=/absolute/path/to/messages-release.jks
storePassword=...
keyAlias=messages
keyPassword=...
```

Without this file, release builds are signed with the debug key. They work for testing, but can't
update an install signed with the release key. Keep the keystore and its password backed up:
losing them means users must uninstall to get new versions.

## Publishing a release

1. Raise `version:` in `pubspec.yaml`, for example `1.0.1+2`. The part after `+` must go up for
   every release.
2. Build the release APK as above.
3. Create a GitHub release tagged `v1.0.1`, attach
   `build/app/outputs/flutter-apk/app-release.apk` (any name ending in `.apk`), and write the
   release notes. The app shows these notes when it offers the update.

The app compares the tag with its own version. It installs a download only if the download is
the same app, a newer version, and signed with the same key.

## Project layout

| Path | What |
|---|---|
| `lib/` | Flutter UI: screens, theme, widgets, and the model mirrored from the engine |
| `android/app/src/main/kotlin/com/mysms/app/` | Engine: SMS storage, classifier, bills, money, search index, notifications, updates |
| `android/app/src/test/` | Kotlin unit tests |
| `test/` | Dart tests |
| `docs/notes/` | Design reviews and decisions made while building |
