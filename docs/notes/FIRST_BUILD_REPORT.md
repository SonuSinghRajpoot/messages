# MySMS Flutter: morning report

> **Current state (2026-12-13):** this app is installed as **"Messages"** (`com.mysms.flutter`) and is
> your default SMS app. The report below was written on the first night, before that, and is kept as a record.

A Flutter rebuild of MySMS. The UI is Flutter, in the Expenses app's look. The SMS engine is the
tested Kotlin code from the original Kotlin app. It was first installed on your phone **next to** the Compose
MySMS, which was then still your default SMS app.

See **ASSUMPTIONS.md** for every decision I made without asking (33 items).

## What's done
| Area | Status |
|---|---|
| Kotlin engine copied into `android/app/src/main/kotlin/com/mysms/app` (no Compose) | ✅ builds |
| Bridge Kotlin ↔ Flutter (`bridge/Bridge.kt`, `lib/engine.dart`) | ✅ |
| Default-SMS-role pieces (receivers, headless send service, sms:/smsto: links, share) | ✅ in manifest |
| Theme: Expenses colours, ExpenzaSans font, radii, spacing, Heroicons; light/dark/system; wallpaper colours | ✅ checked on phone |
| Onboarding (default app, preview, notifications, contacts, SIM, exact alarms) | ✅ checked on phone |
| Inbox: chips with unread counts, pinned, OTP copy chip, bills-due card, spam summary, long-press actions, undo delete, FAB that shrinks on scroll | ✅ built · ⚠️ not seen with real messages |
| Chat: bubbles, day headers, OTP chip, scam warning, failed → retry, SIM chip, find-in-chat, no-reply bar with Bills (n) | ✅ built · ⚠️ not seen with real messages |
| New chat (contacts + number), forward | ✅ built |
| Bills: sections, scan progress, Mark paid pop, snooze, edit/add sheet, delete, paid history | ✅ checked on phone (add → paid → next month's copy → delete) |
| Search: grouped results, highlights, recent searches, bottom filters (category, date, debit/credit, SIM) | ✅ screen checked · ⚠️ results not seen (needs SMS access) |
| Settings: all phase 1–4 options, chip order, recycle bin, app lock, auto-delete OTPs, licences | ✅ checked on phone |
| Tests | ✅ 39 Kotlin engine tests + 4 Dart tests pass · `flutter analyze` clean |

## Not verified (needs you)
I could not see real messages in the Flutter app. Android's SMS permission dialog says "send and
view SMS", and I didn't want to grant that on your phone while you were asleep. To try it:

1. Open **MySMS Flutter** → Messages → **Allow reading** (preview, Compose stays default), or
2. Tap **Set** to make it the default SMS app (you can switch back in system settings).

Then check: the inbox with real data, a chat, the OTP copy chip, search results and jump-to-message.
The first bill scan only runs once it is the default.

## Build and install
PowerShell, from this folder:

```powershell
flutter build apk --release --target-platform android-arm64
```

```powershell
& "$env:LOCALAPPDATA\Android\Sdk\platform-tools\adb.exe" install -r build\app\outputs\flutter-apk\app-release.apk
```

## Layout
- `lib/main.dart`: app, theme mode, navigation requests from notifications and links
- `lib/engine.dart`: channel calls, models, Indian ₹/date formatting
- `lib/app_model.dart`: shared state mirrored from the engine
- `lib/theme/`: Expenses tokens (`design.dart`), theme, Heroicons, motion
- `lib/screens/`: onboarding, home tabs, inbox, chat, new chat, bills, search, settings, recycle bin, lock
- `android/.../bridge/`: the Kotlin side of the bridge, biometric prompt
- `assets/fonts/`: Inter 4.1 with its OFL licence (originally ExpenzaSans)
