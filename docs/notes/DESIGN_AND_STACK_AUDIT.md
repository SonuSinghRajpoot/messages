# Component, Design Consistency & Tech Stack Audit — MySMS

Audit of **design system / component consistency** across `lib/theme/`, `lib/widgets/`, and `lib/screens/`, combined with a **framework, library, and API currency check** across `pubspec.yaml`, `pubspec.lock`, Gradle, and `android/`.

---

## Summary Checklist

### Part 1 — Component & Design Consistency
- [ ] **P0** Fix white-on-pastel dark-mode contrast in `confirmSheet` danger button and `BillCard` / `_PaidRow` (`common.dart`, `bills.dart`)
- [ ] **P1** Propagate Material You `wallpaperSeed` colors into `AppColors` (`textSecondary`, `border`, `hintStyle`) (`design.dart`, `theme.dart`)
- [ ] **P1** Unify `bodyLarge` / `bodyMedium` weight (`w400` vs `w500`) across `AppTheme` and screens (`theme.dart`, screens)
- [ ] **P1** Pass `business` flag to `Avatar` in Search hits (`lib/screens/search.dart`)
- [ ] **P2** Consolidate card styling (`AppCard` vs `cardDecoration` vs unused `CardThemeData`) and corner radii (`design.dart`, `theme.dart`, `common.dart`)
- [ ] **P2** Align horizontal screen gutters (`12` vs `16` vs `20`) and tab header padding (`inbox.dart`, `bills.dart`, `settings.dart`)
- [ ] **P2** Replace inline Unicode glyphs (`✓`, `›`) with `HeroIcon`s and fix `OtpChip` double checkmark (`inbox.dart`, `bills.dart`, `chat.dart`)
- [ ] **P2** Align FAB scroll-collapse behavior (`BillsScreen` vs `InboxScreen`) and sheet `showDragHandle` / padding (`bills.dart`, `chat.dart`, `recycle_bin.dart`)
- [ ] **P3** Use `Motion` tokens everywhere (`home.dart`, `common.dart`), remove unused `categoryColor()`, and sync `ASSUMPTIONS.md`

### Part 2 — Frameworks, Libraries & Modern APIs
- [ ] **P1** Remove deprecated AGP 8 flags (`android.newDsl=false`, `android.builtInKotlin=false`) and migrate to AGP 9 built-in Kotlin (`android/gradle.properties`, `settings.gradle.kts`)
- [ ] **P2** Upgrade `flutter_svg` (`2.3.0` → `2.6.0`) and evaluate `animations` (`2.2.0` → `3.0.0`) (`pubspec.yaml`, `pubspec.lock`)
- [ ] **P2** Remove deprecated `year2023: false` flags once M3 defaults match (`theme.dart`, `settings.dart`)
- [ ] **P2** Upgrade SQLite `FTS4` → `FTS5` (guaranteed on `minSdk = 34`) (`SearchIndex.kt`)
- [ ] **P3** Evaluate precompiled vector graphics for `AppIcons`, `ActivityResult` / `FlutterFragmentActivity` migration, and incremental storage vs. full-JSON rewrites

---

## Part 1: Component & Design Consistency Findings

### 1. Dark-mode semantic contrast bugs (`Colors.white` on light pastels)
- **Locations:**
  - `lib/widgets/common.dart` (`confirmSheet`, line 215): `FilledButton.styleFrom(backgroundColor: ctx.danger, foregroundColor: Colors.white)`
  - `lib/screens/bills.dart` (`BillCard`, lines 214–217): `disabledBackgroundColor: context.success, disabledForegroundColor: Colors.white`
  - `lib/screens/bills.dart` (`_PaidRow`, line 394): `HeroIcon(AppIcons.check, size: 9, color: Colors.white)` on `context.success`
- **What happens:** In dark mode (`lib/theme/design.dart` lines 51–56), `errorDark` (`#F87171`) and `successDark` (`#34D399`) are bright pastels. `AppTheme.dark()` correctly pairs them with `onError: Colors.black` and `onTertiary: Colors.black` (`theme.dart` lines 59–61), but those three widgets override foreground to `Colors.white` (~2.8:1 contrast on `#F87171` and ~1.9:1 on `#34D399`).
- **How to fix:** Use `ctx.colors.onError` / `context.colors.onTertiary` (or introduce darker solid fill tokens for buttons in dark mode).

### 2. Material You (`wallpaperSeed`) only tints half the UI
- **Locations:** `lib/theme/theme.dart` (lines 11–47, 83, 190) and `lib/theme/design.dart` (lines 66–70)
- **What happens:** When `Wallpaper (Material You)` is enabled, `ColorScheme.fromSeed(seedColor: seed)` tints `surface`, `primary`, and containers. However:
  - `AppColors` (`context.textSecondary`, `context.textTertiary`, `context.border`) returns fixed cool-slate (`#64748B`, `#E2E8F0`) / neutral grey (`#A0A0A0`, `#2E2E2E`) instead of `colors.onSurfaceVariant` / `colors.outlineVariant`.
  - `_build(ColorScheme s)` hardcodes `border = dark ? AppDesign.darkBorder : AppDesign.border` and `hintStyle` using `AppDesign.textTertiary` / `darkTextTertiary`.
- **How to fix:** Read `textSecondary` from `colors.onSurfaceVariant` and `border` from `colors.outlineVariant` (or pass `s.outlineVariant` / `s.onSurfaceVariant` inside `_build`), keeping the explicit `AppDesign` values in the non-seeded `ColorScheme`.

### 3. Hardcoded colors duplicating or bypassing tokens
- **Locations:**
  - `lib/theme/theme.dart` (lines 195, 200): `switchTheme` hardcodes `Color(0xFF8A8A8A)` and `Color(0xFF94A3B8)` instead of `AppDesign.darkTextTertiary` / `AppDesign.outlineLight`.
  - `lib/widgets/common.dart` (lines 305–312): `categoryColor()` hardcodes `const Color(0xFFEC4899)` and is unused anywhere in `lib/`.

### 4. Competing card mechanisms & inconsistent corner radii
- **Locations:**
  - `lib/theme/theme.dart` (lines 124–132): `cardTheme` configures `CardThemeData` with `itemRadius` (`16`), but no screen uses `Card`.
  - `lib/widgets/common.dart` (lines 111–126): `AppCard` defaults to `cardRadius` (`24`).
  - `lib/theme/design.dart` (lines 75–79): `context.cardDecoration()` defaults to `cardRadius` (`24`) and is used directly in `SettingsScreen` (`_Group`, `_FontSheet`, `ChipOrderScreen`) and `_NoReplyBar` (`chat.dart`).
- **Radius drift across sibling surfaces:**
  - `BillCard` & `_PaidHistory` (`bills.dart` L174, L333) use `24px`; `InboxScreen` cards (`_DefaultBanner`, `_BillsDueCard`, `_SpamSummary`) and `_NoReplyBar` (`chat.dart`) override to `16px`.
  - Icon containers inside cards vary between `12px` (`_DefaultBanner`, `_BillsDueCard`, `BillCard`), `10px` (`_PaidRow`), `24px` (`OnboardingScreen`), and circles (`EmptyState`, `LockGate`).
  - Pill radii are hardcoded outside `AppDesign`: `28` (`_SearchPill` / `SearchScreen` bar) and `26` (`_Composer` `TextField` in `chat.dart` L758).
- **How to fix:** Standardize when to use `24` (grouped containers/hero cards) vs `16` (compact banners/items), remove unused `CardThemeData` or route `AppCard` through it, and add `pillRadius` to `AppDesign`.

### 5. Body text renders at two different weights (`w400` vs `w500`)
- **Locations:** `lib/theme/theme.dart` (lines 95–96) vs. overrides in `chat.dart` (L539, L754), `inbox.dart` (L534), `toast.dart` (L147), `settings.dart` (L600).
- **What happens:** `AppTheme` sets `bodyLarge` and `bodyMedium` to `FontWeight.w500`. Five widgets manually pass `.copyWith(fontWeight: FontWeight.w400)` to look like regular prose, while `EmptyState`, `OnboardingScreen`, `SearchScreen` snippets, `_BillDetails`, and `RecycleBinScreen` stay at `w500`.
- **How to fix:** Change `bodyLarge` and `bodyMedium` in `AppTheme` to `FontWeight.w400` and remove the manual `w400` overrides (keep `titleSmall`/`labelLarge` at `w600` for emphasis).

### 6. Left-margin alignment & header spacing drift
- **Locations:**
  - Tab titles (`Messages`, `Bills`, `Settings`) start at `20px` (`inbox.dart` L148, `bills.dart` L56, `settings.dart` L51).
  - `SectionLabel` starts at `16px` (`common.dart` L60), `_PaidHistory` group headers at `16px` (`bills.dart` L321), and `ListTile`s / `_ConversationRow` at `16px`.
  - Cards, `_SearchPill`, and chip strip start at `screenH = 12px`.
  - `InboxScreen` header uses `fromLTRB(20, 12, 8, 4)` vs `fromLTRB(20, 12, 20, 0)` on `BillsScreen` and `SettingsScreen`.
- **How to fix:** Pick consistent gutter tokens (e.g., `screenH = 16` for cards/headers or `20` for headers + `16` for content) so section titles and cards share clean vertical alignment lines.

### 7. Iconography, `Avatar`, FAB, and Bottom Sheet inconsistencies
- **Unicode glyphs & double checkmark:**
  - `OtpChip` (`inbox.dart` L605–L612) renders `HeroIcon(AppIcons.check)` **and** `'Copied ✓'` side by side (two checkmarks).
  - `BillCard` uses `'Paid ✓'` (`bills.dart` L219) and `_NoReplyBar` uses `'Bills ($unpaidBills) ›'` (`chat.dart` L819) instead of `HeroIcon(AppIcons.check)` / `HeroIcon(AppIcons.chevronRight)`.
- **`Avatar` missing `business` flag in Search:**
  - `SearchScreen` (`search.dart` L393) doesn't pass `business:` to `Avatar(...)`, so business senders like `HDFC Bank` show `"HB"` initials in Search results instead of the building icon shown in `InboxScreen` and `ChatScreen`. (Avatar sizes also vary slightly: `48`, `40`, `38`.)
- **FAB collapse mismatch:**
  - `InboxScreen` collapses its extended FAB on scroll (`inbox.dart` L118–L135), while `BillsScreen` (`bills.dart` L45–L50) keeps its `'Add bill'` FAB permanently extended over scrolled cards.
- **Bottom sheet & button styling duplication:**
  - `showDragHandle: true` is already set in `bottomSheetTheme` (`theme.dart` L211), yet passed redundantly in `bills.dart` (L239), `recycle_bin.dart` (L69), and `chat.dart` (L237). Sheet bottom padding varies (`8`, `16`, `24`).
  - `_Composer` send button (`chat.dart` L775–L781) manually colors `HeroIcon` instead of setting `foregroundColor` / `disabledForegroundColor` in `IconButton.styleFrom`.

### 8. Motion token bypasses & doc drift
- **Motion tokens bypassed:**
  - `lib/screens/home.dart` (line 48) uses `Durations.medium2` + `Curves.easeInOut` instead of `Motion.medium` + `Motion.emphasized`.
  - `DelayedProgress` (`lib/widgets/common.dart`, line 104) uses `Duration(milliseconds: 200)` instead of `Motion.fast`.
- **`ASSUMPTIONS.md` drift:** Items 22, 24, and 27 in `ASSUMPTIONS.md` describe a `0.96 → 1` fade+scale page transition, staggered list-row entrance, and shimmer skeletons, whereas the app uses `PredictiveBackPageTransitionsBuilder`, no row entrance stagger, and `DelayedProgress` / `LinearProgressIndicator`.

---

## Part 2: Frameworks, Libraries & API Currency Audit

Verified against `flutter --version`, `flutter pub outdated`, `pubspec.yaml`, `pubspec.lock`, `android/settings.gradle.kts`, `android/gradle.properties`, `android/app/build.gradle.kts`, and `gradlew` build output.

### Current Stack Snapshot

| Layer / Package | Current Version | Status / Better Option Today | Where Used |
|---|---|---|---|
| **Flutter / Dart SDK** | `3.47.7` / `3.13.5` | Up to date (stable channel) | Project SDK |
| **Gradle / AGP / Kotlin** | `9.3.1` / `9.1.0` / `2.4.0` | Versions are current, **but** build uses deprecated AGP 8 compatibility flags (removed in AGP 10.0) | `android/gradle.properties`, `settings.gradle.kts` |
| **`flutter_svg`** | `2.3.0` (`^2.2.3` in `pubspec.yaml`) | **Outdated** (`2.6.0` directly upgradable; transitive `vector_graphics` `1.2.3 → 1.3.2`, `xml` `6.6.1 → 7.2.0`) | `lib/theme/icons.dart` |
| **`animations`** | `2.2.0` (`^2.2.0` in `pubspec.yaml`) | **Major version behind** (`3.0.0` available) | `lib/screens/onboarding.dart` (`PageTransitionSwitcher` / `SharedAxisTransition`) |
| **`intl`** | `0.20.3` | Up to date | `lib/engine.dart`, `lib/screens/bills.dart` |
| **`flutter_lints`** | `6.0.0` | Up to date | `analysis_options.yaml` |
| **`androidx.core:core-ktx`** | `1.17.0` | Up to date | `android/app/build.gradle.kts` |
| **`kotlinx-coroutines-android`** | `1.10.2` | Up to date | `android/app/build.gradle.kts` |

### Specific Upgrade & Modernization Findings

1. **Deprecated AGP 8 flags & Kotlin plugin setup (`android/gradle.properties`, `android/settings.gradle.kts`)**
   - `android/gradle.properties` (lines 4–6) sets `android.newDsl=false` and `android.builtInKotlin=false`, and `settings.gradle.kts` (line 23) applies `org.jetbrains.kotlin.android`.
   - Running `gradlew` emits deprecation warnings that both flags and `org.jetbrains.kotlin.android` are deprecated in AGP 9 and will be **removed in AGP 10.0**.
   - **Action:** Migrate to AGP 9's built-in Kotlin and new DSL (removing both flags from `gradle.properties` and the `org.jetbrains.kotlin.android` plugin declaration).

2. **Upgrade `flutter_svg` (`2.3.0` → `2.6.0`) & `animations` (`2.2.0` → `3.0.0`)**
   - `flutter pub outdated` shows 11 upgradable locked dependencies (`flutter_svg` `2.6.0`, `vector_graphics` `1.3.2`, `http` `1.7.0`, `meta` `1.19.0`, etc.) and `animations` `3.0.0` available as a major upgrade.
   - **Note on `animations`:** It is only used in one place (`OnboardingScreen` `SharedAxisTransition`). If you don't need Material's exact `SharedAxisTransition` curve, a small native `AnimatedSwitcher` + `SlideTransition`/`FadeTransition` using `Motion` tokens could even eliminate the dependency completely—or upgrade to `3.0.0`.
   - **Note on `AppIcons` (`lib/theme/icons.dart`):** Currently parses 34 SVG strings at runtime via `SvgPicture.string(...)`. Using `vector_graphics` precompiled assets or a generated icon font avoids runtime XML parsing and speeds up first-frame icon rendering.

3. **Deprecated `year2023: false` Material 3 flags (`lib/theme/theme.dart` L251–252, `lib/screens/settings.dart` L604–605)**
   - Both `ProgressIndicatorThemeData` and `Slider` pass `year2023: false` with `// ignore: deprecated_member_use`. On Flutter `3.47.7`, this opt-in flag is deprecated and slated for removal once the updated M3 look is the sole default. Remove the flags once verified against Flutter 3.47+ visual output.

4. **SQLite `FTS4` instead of `FTS5` (`android/.../search/SearchIndex.kt`, lines 43–44)**
   - `SearchIndex.kt` creates `CREATE VIRTUAL TABLE fts USING fts4(...)` + `fts4aux(fts)` and runs a `supportsUnicode61` probe (`lines 179–183`).
   - Because `minSdk = 34` (Android 14+, shipping SQLite 3.42+), **FTS5** (`USING fts5(...)` and `fts5vocab`) is guaranteed available on all target devices, with faster indexing, native BM25 relevance ranking, and cleaner prefix queries.

5. **Deprecated `onActivityResult` / `startActivityForResult` (`MainActivity.kt` L145–149, `Bridge.kt` L128)**
   - `MainActivity` overrides `@Deprecated("Deprecated in Java") onActivityResult` for `RoleManager.ROLE_SMS` (`startActivityForResult`) alongside `requestPermissions` / `onRequestPermissionsResult`.
   - Modern Android uses Jetpack Activity Result APIs (`registerForActivityResult`), which require `ComponentActivity` (in Flutter, switching `MainActivity` from `FlutterActivity` to `FlutterFragmentActivity` if you want `ActivityResultContracts`). Keep as-is if staying lightweight on `FlutterActivity`, or migrate to `FlutterFragmentActivity` + `registerForActivityResult` to eliminate the deprecated override.

6. **Raw JSON file rewrites (`BillStore.kt`, `RecycleBin.kt`) vs. SQLite / Jetpack DataStore**
   - `BillStore.kt` and `RecycleBin.kt` serialize and atomically rewrite the full JSON array file on every change (`tmp.writeText(arr.toString()); tmp.renameTo(file)`), and `SettingsStore.kt` uses raw `SharedPreferences`.
   - Fine for small lists (< a few hundred bills), but if you expand into a full transaction ledger (`FUNCTIONAL_AND_TRANSACTION_GAPS.md`), moving bills/transactions/bin into SQLite (alongside `search.db`) avoids O(N) rewrites and enables indexed queries.

7. **Minor manifest & SDK alignment**
   - `AndroidManifest.xml` (line 22) sets `android:label="Messages"`, whereas `README.md` / `ASSUMPTIONS.md` describe `"MySMS Flutter"` / `"MySMS"`.
   - `compileSdk` / `targetSdk` is `36` (`app/build.gradle.kts` L9, L23), while `ASSUMPTIONS.md` (line 21) notes Android SDK 37 is already installed locally.
