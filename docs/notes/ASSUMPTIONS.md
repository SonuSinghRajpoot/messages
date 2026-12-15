# MySMS Flutter: assumptions made overnight

These are decisions I took without asking, based on our earlier conversations (SPEC.md in
the original Kotlin app) and the Expenses app. Each one can be changed. Tell me the number.

## Your answers (not assumptions)
- Q1: Kotlin engine (reused from MySMS) + Flutter UI.
- Q2: Separate app, installed next to the Compose MySMS.
- Q3: Full parity with phases 1–4.
- Q4: The Expenses look by default, with the Material You (wallpaper) colour option kept.

## Identity and setup
1. App id `com.mysms.flutter`. Launcher name **"Messages"** (renamed on 2026-12-13; it was "MySMS Flutter" while both apps were installed).
2. The launcher icon is the MySMS bubble glyph on **Expenza blue (#2563EB)** instead of indigo, so you can tell the apps apart at a glance.
3. The Kotlin code keeps its package `com.mysms.app`, so the copied engine is unchanged apart from removing Compose.
4. The two apps keep **separate data**: pins, settings, bills, recycle bin and search index. Nothing is copied from the Compose app. When the Flutter app becomes the default SMS app, it runs its own first bill scan.
5. I did **not** make the Flutter app your default SMS app. The Compose MySMS is still the default (checked after install).
6. **Preview mode (new):** if the Flutter app isn't the default, it can ask for read-only SMS access so you can look around. In preview, sending, new-message alerts, bill scans and reminders stay off, so there are no duplicate notifications next to the Compose app.
7. I did not grant any permission on your phone. The SMS dialog says "send and view SMS", so I left that choice to you. On the phone I skipped every onboarding permission step.
8. Release APK, arm64 only (18.6 MB), signed with the debug key (the Flutter default). That's fine for installing over USB; it is not ready for the Play Store.
9. minSdk 34 and targetSdk 36, the same as the Compose app. Android SDK 37 is installed but not targeted yet.

## Architecture
10. Settings live on the Kotlin side (SharedPreferences, the same SettingsStore), so notifications, reminders, auto-delete and the UI always agree. Flutter reads and writes them through the bridge.
11. Two channels: `mysms/engine` (requests) and `mysms/events` (pushes: sms, bills, settings, scan, nav). The view-model logic from Compose (inbox, chat, search) moved into `bridge/Bridge.kt`.
12. State management is a single `ChangeNotifier` (no Riverpod). Expenses uses Riverpod, but this app has one shared state and fewer moving parts. Riverpod is easy to add later.
13. Packages: only `flutter_svg` and `intl`, both already on this PC. No `dynamic_color` package: the wallpaper colour is read natively (`system_accent1_500`) and passed to Flutter.
14. App lock uses the system fingerprint, face or screen-lock prompt from Kotlin (same rule as before: locks on open and after 1 minute in the background), shown as an overlay above every screen.

## Design (from Expenses)
15. Colours, font (originally ExpenzaSans = Google Sans Flex; now Inter 4.1, OFL), spacing (12/16/24), radii (cards 24, items 16, buttons 12, sheets 28), bordered flat cards, filled inputs with a 2 px blue focus border, floating snackbars: all taken from `app_design.dart`, `app_theme.dart` and `app_text_styles.dart`.
16. Icons are Heroicons outline (1.5 stroke) like Expenses. The Material icon set is not used.
17. The "Colors" setting reads **"App theme (Expenza blue)"** and **"Wallpaper (Material You)"**.
18. Bottom tabs stay **Messages · Bills · Settings**, as in the Compose app.
19. Thumb-first: FABs, Save/Confirm and Unlock sit bottom-right; Cancel sits bottom-left. Every picker and confirmation is a bottom sheet, including the theme, colours, reminder times, snooze, delete confirmations and search filters.
20. The "not default" banner is a calm card with an amber icon and a **Set** button. I replaced the red error box, which felt alarming.
21. Notification channel rows in Settings are one line with the status on the right. With two lines each, the section was too long.

## Motion (calm, per your "soothing" feedback)
22. Page transition: Android's predictive-back transition (`PredictiveBackPageTransitionsBuilder`), so the back gesture previews the screen underneath.
23. Tabs cross-fade with a slight scale. Onboarding steps slide and fade.
24. List rows do not stagger in. Rows animate only when they are removed (deleted) or come back (Undo).
25. Search: the search pill flies into the search screen (Flutter Hero). This replaces Compose's container transform.
26. Success pops: Copy OTP / Copy UTR shows a tick and "Copied", and Mark paid shows a green "Paid" button with a tick for 650 ms before the bill moves. Both come with haptics.
27. Loading shows a thin progress bar, and only if loading takes longer than 300 ms (`DelayedProgress`), so fast loads show nothing.

## Feature details
28. Search adds a **"Last 6 months"** date option to 7 days, 30 days and Custom range.
29. Find-in-chat jumps to a search hit in two steps: a rough scroll, then exact alignment, because the chat list is built lazily.
30. Tapping a bill card opens its actions (Edit, Snooze or Mark as unpaid, Delete). Mark paid is a button on the card.
31. The recycle bin supports multi-select (long-press). With nothing selected, the buttons read "Restore all" and "Empty bin".
32. MMS is still not supported, as in the Compose app.
33. Backup/export and home-screen widgets were not part of phases 1–4, so they are not built.
