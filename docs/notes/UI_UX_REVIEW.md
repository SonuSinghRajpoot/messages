# UI & UX Review Findings — MySMS (Flutter)

Static UI/UX review of `lib/screens/`, `lib/theme/`, and `lib/widgets/`. Items are ordered by priority so you can tackle functional bugs and high-impact friction first.

---

## Summary Checklist

- [x] **P0** Preserve chat draft when sending fails (`lib/screens/chat.dart`)
- [x] **P0** Fix Search filter sheet dismissal clearing active filters (`lib/screens/search.dart`)
- [x] **P0** Guard empty `dueText` indexing in `BillCard` (`lib/screens/bills.dart`)
- [x] **P1** Add Undo toast when marking a bill as paid (`lib/screens/bills.dart`) — *also fixed repeating-bill Undo in `BillRepository.kt`*
- [x] **P1** Resolve `SelectableText` vs. `GestureDetector.onLongPress` gesture conflict on chat bubbles (`lib/screens/chat.dart`)
- [x] **P1** Replace blank `SizedBox.shrink()` loading states with loading indicators (`chat.dart`, `recycle_bin.dart`, `new_chat.dart`)
- [x] **P1** Improve Search UX: `< 2` char hint, direct bill details, truncation notice, and sticky Clear button (`lib/screens/search.dart`)
- [ ] **P2** Add swipe actions / better action discoverability and FAB recovery on Inbox (`lib/screens/inbox.dart`, `lib/screens/home.dart`) — *Partial: FAB recovery fixed; swipe actions & `PageView` swipe overlap open*
- [x] **P2** Polish Chat find-in-chat `0/0`, scroll-to-latest button, and delete animation (`lib/screens/chat.dart`)
- [x] **P2** Allow reading full message in Recycle Bin before restoring/deleting (`lib/screens/recycle_bin.dart`)
- [ ] **P2** Fix Bill Editor controller disposal, numeric validation, and `"By card"` label (`lib/screens/bills.dart`) — *Partial: disposal & numeric validation fixed; `"By card"` label open*
- [ ] **P2** Tighten Settings & Onboarding clarity (`lib/screens/settings.dart`, `lib/screens/onboarding.dart`) — *Partial: plural grammar & step counter fixed; channel grouping, onboarding back button, & `alarms` `"Next"` wording open*
- [x] **P3** Fix `textTertiary` contrast, fixed heights at large font scales, and missing `IconButton` tooltips (`design.dart`, `theme.dart`, screens) — *Note: `NavigationBarThemeData.height: 64` remains fixed*

---

## P0 — Functional Bugs Affecting UX

### 1. Chat draft is cleared before `send` succeeds
- **Location:** `lib/screens/chat.dart` (`_ChatScreenState._send`, lines 139–153)
- **What happens:** `_draft.clear()` runs synchronously before `await Engine.call('send', ...)`. If sending throws an error, `"Couldn't send"` is shown in a toast, but the user's typed message is already lost.
- **How to fix:**
  - Capture `final text = _draft.text.trim();`, clear `_draft` only after `Engine.call('send', ...)` succeeds (or restore `_draft.text = text` in the `catch` block if `_draft.text` is still empty).
  - Pass `_sending` into `_Composer` to disable/indicate sending state cleanly while awaiting the bridge call.

### 2. Dismissing Search filter sheets resets active filters to `null`
- **Location:** `lib/screens/search.dart` (`_pickCategory`, lines 123–131; `_pickSim`, lines 156–164; `_pickDirection`, lines 166–175)
- **What happens:** `pickSheet` returns `null` when the user dismisses the bottom sheet (taps scrim or presses Back). Because `null` is also used as the value for `"All (except spam)"`, `"Both SIMs"`, and `"Both"`, dismissing the sheet without picking anything overwrites and clears the active filter. (`_pickDate` avoids this because `_DateFilter.any` is a non-null enum value and checks `if (v == null) return;`.)
- **How to fix:** Use a sentinel wrapper or enum (e.g., `const _all = Object();` or a dedicated sealed/enum value) for the "All/Both" option so `null` unambiguously means "user dismissed without choosing", then return early when `v == null`.

### 3. Potential `RangeError` crash when `Bill.dueText` is empty
- **Location:** `lib/screens/bills.dart` (`_BillCardState.build`, line 199) and `lib/engine.dart` (line 170)
- **What happens:** `Bill.dueText` defaults to `''` (`m['dueText'] as String? ?? ''`), and `BillCard` executes `${b.dueText[0].toUpperCase()}${b.dueText.substring(1)}`. An empty `dueText` will throw a `RangeError` and break the Bills list.
- **How to fix:** Guard with `b.dueText.isEmpty ? '' : '${b.dueText[0].toUpperCase()}${b.dueText.substring(1)}'` (or extract a small helper `String _capitalize(String s)`).

---

## P1 — High-Impact UX & Flow Issues

### 4. One-tap "Mark paid" has no Undo
- **Location:** `lib/screens/bills.dart` (`_BillCardState._markPaid`, lines 129–136; lines 203–221)
- **What happens:** Tapping `Mark paid` waits 650 ms, marks the bill paid, and immediately removes it from the unpaid sections into the `Paid` section (which is collapsed by default: `_showPaid = false`). An accidental tap makes the bill vanish with no obvious way to undo.
- **How to fix:** After `Engine.call('billMarkPaid', {'id': widget.bill.id})`, call `showToast(context, '${widget.bill.biller} marked paid', action: 'Undo', onAction: () => Engine.call('billMarkUnpaid', {'id': widget.bill.id}))`.

### 5. `SelectableText` competes with `GestureDetector.onLongPress` in Chat
- **Location:** `lib/screens/chat.dart` (`_Bubble.build`, lines 435–468)
- **What happens:** `SelectableText(m.body)` is nested inside `GestureDetector(onLongPress: onLongPress)`. In Flutter, `SelectableText` registers its own long-press recognizer for text selection, which can intercept or conflict with the bubble's action sheet (`Copy`, `Forward`, `Retry`, `Delete`).
- **How to fix:** Render `Text` (or `SelectionArea` only on demand) inside the bubble so `onLongPress` reliably opens `_messageActions`, and optionally add a `"Select text"` action in `_messageActions` (or show a selectable dialog/sheet) if partial-text copying is needed.

### 6. Blank loading states (`SizedBox.shrink()`)
- **Locations:**
  - `lib/screens/chat.dart` (lines 325–326: `msgs == null ? const SizedBox.shrink()`, and lines 364–365: `info == null ? const SizedBox(height: 72)`)
  - `lib/screens/recycle_bin.dart` (lines 78–79: `e == null ? const SizedBox.shrink()`)
  - `lib/screens/new_chat.dart` (lines 24–26, 74–94: `_contacts` starts empty with no loading or empty state)
- **What happens:** Slow queries briefly show an empty canvas. In `NewChatScreen`, if contacts permission is denied or a search matches nothing, the user only sees blank space below the search field.
- **How to fix:**
  - Show a centered `CircularProgressIndicator` (or subtle `LinearProgressIndicator` at the top) while data is `null`.
  - In `NewChatScreen`, track `_loading` and show an `EmptyState` when `_contacts` is empty (with a prompt to allow Contacts if denied) or when filtered results are empty and `!looksLikeNumber`.

### 7. Search UX gaps (`< 2` chars, bill tap target, truncation, `"Clear all"`)
- **Location:** `lib/screens/search.dart`
- **Issues & fixes:**
  1. **1-character query dead end (lines 64–67):** When `text.length == 1` and `!_hasFilters`, `_results` stays `null` and Recent Searches remain on screen with no explanation. Show a subtle inline hint (`"Type at least 2 characters to search"`) when `text.length == 1 && !_hasFilters`.
  2. **Bill result opens tab instead of bill (lines 401–405):** Tapping a bill in `_Results` pops back to Home and switches to `HomeTab.bills`, forcing the user to hunt for the bill. Open `showBillDetails(context, b)` directly (or pass the bill to focus it).
  3. **Silent result truncation (lines 410, 414):** `SectionLabel('Transactions · ${txns.length}')` shows the full count while rendering only `txns.take(50)` and `msgs.take(150)`. Add a subtle footer note when `txns.length > 50` or `msgs.length > 150` (e.g., `"Showing top 50 results — refine your search or filters"`).
  4. **Hidden `"Clear all"` button (lines 273–285):** `"Clear all"` is placed at the trailing end of the horizontal `ListView`, so it can be scrolled off-screen when filters are active. Pin a clear icon/button outside the scrollable chip list or place it first when `_hasFilters` is true.

---

## P2 — Polish, Layout & Flow Improvements

### 8. Inbox action discoverability, FAB collapse state, and `PageView` swipe conflicts
- **Locations:** `lib/screens/inbox.dart` (lines 105–128, 169–185, 432–440) and `lib/screens/home.dart` (lines 64–74)
- **Issues & fixes:**
  - **Long-press-only row actions (`inbox.dart` L434):** Pin, Mark read/unread, Spam, and Delete are hidden behind long-press (the Spam banner even has to explain `"Long-press a chat..."` at L413). Consider adding `Dismissible` swipe actions (e.g., swipe to delete with Undo / mark read) or a subtle secondary action.
  - **Stuck collapsed FAB (`inbox.dart` L123–128):** Scrolling down shrinks `FloatingActionButton.extended` (`_fabExtended = false`). If the user then switches to a chip with few/no rows (non-scrollable), there's no reverse scroll event to re-expand the FAB. Reset `_fabExtended = true` in `_select(InboxChip c)` and when `list.length` shrinks.
  - **`PageView` vs. horizontal chip `ListView` (`home.dart` L64–74 vs. `inbox.dart` L169):** Full-screen horizontal `PageView` swipes between `Messages`, `Bills`, and `Settings` can accidentally trigger when scrolling the Inbox category chips horizontally. Consider `NeverScrollableScrollPhysics()` on `PageView` (keeping tap transitions) or ensuring horizontal gestures on the chip strip don't bubble to `PageView`.

### 9. Chat screen polish: Find `0/0`, scroll-to-latest, and message delete transition
- **Location:** `lib/screens/chat.dart`
- **Issues & fixes:**
  - **Redundant `0/0` before typing (lines 277, 686):** AppBar shows `0/0` immediately when `Search in chat` opens (`_findCtl.text.length < 2`), alongside `_FindBar` showing `No matches`. Hide the counter in the AppBar until `_findCtl.text.trim().length >= 2`.
  - **No jump-to-latest button:** When jumping to an older search hit or scrolling deep into history in the reversed `ListView`, add a small floating down-arrow pill once `_scroll.offset > 400` to return to the bottom (`offset = 0`).
  - **Snapping message deletion (lines 166–178):** Unlike `InboxScreen` (which uses `RowTransition`), deleting a single message snaps out on the next `smsVersion` refresh. Wrapping bubbles in `RowTransition` (or `AnimatedSwitcher`) will make single-message delete + Undo match the Inbox polish.

### 10. Recycle Bin: No way to read a full deleted message
- **Location:** `lib/screens/recycle_bin.dart` (lines 102–109)
- **What happens:** Message bodies are truncated at `maxLines: 2`, and `onTap` immediately toggles multi-selection. Users cannot read a full message before deciding whether to restore or permanently delete it.
- **How to fix:** On tap (when not already in multi-select mode), open a bottom sheet showing the full message text, expiry note, `Restore`, and `Delete permanently`; keep `onLongPress` (or tapping the avatar) to enter multi-select mode.

### 11. Bill Editor cleanup & `"By card"` wording
- **Location:** `lib/screens/bills.dart`
- **Issues & fixes:**
  - **Controller leak (lines 519–521):** `_BillEditorState` creates `_name`, `_amount`, and `_min` `TextEditingController`s without overriding `dispose()`. Add `dispose()` to clean them up.
  - **Silent invalid number handling (lines 527, 545–546):** Entering invalid text in `Amount` or `Minimum due` silently parses to `null` via `double.tryParse` without warning. Validate numeric fields (e.g., `inputFormatters` or inline `errorText`) when non-empty.
  - **`"By card"` label (line 295):** `_PaidHistory` groups all paid bill kinds (electricity, mobile, broadband, loans, insurance, cards) by `b.title`, so `"By biller"` or `"By account"` is more accurate than `"By card"`.

### 12. Settings & Onboarding clarity
- **Locations:** `lib/screens/settings.dart` and `lib/screens/onboarding.dart`
- **Issues & fixes:**
  - **Settings vertical density (`settings.dart` L98–122):** Six separate notification channel rows appear near the top of Settings, pushing Bills and Privacy down. Grouping them under a single `"Notification categories"` row (opening a sub-screen or sheet) keeps Settings scannable.
  - **Plural grammar (`settings.dart` L133):** `'${remindDays.map((d) => d).join(', ')} days before'` renders `"1 days before"` when `remindDays` is `[1]`. Handle singular `1 day before` when `remindDays.length == 1 && remindDays.first == 1`.
  - **Onboarding step context (`onboarding.dart` L93–98, L141–149):** The 8-step flow only shows an unlabeled `LinearProgressIndicator`. Adding a subtle step counter (e.g., `Step 2 of 8`) and clearer secondary copy on the `alarms` step (`"Skip"` instead of `"Next"` before granting) reduces ambiguity.

---

## P3 — Accessibility, Contrast & Font Scaling

### 13. Low contrast on `textTertiary` / `darkTextTertiary`
- **Locations:** `lib/theme/design.dart` (lines 32, 40), `lib/theme/theme.dart` (line 190), `lib/screens/chat.dart` (line 479), `lib/screens/inbox.dart` (line 455)
- **What happens:**
  - Light mode: `textTertiary` (`#94A3B8`) on `surface` (`#F8FAFC`) has ~2.6:1 contrast.
  - Dark mode: `darkTextTertiary` (`#707070`) on `darkSurface` (`#121212`) has ~3.8:1 contrast.
  - Both are used on `11–12sp` message timestamps, inbox times, and input hints, falling below WCAG AA (4.5:1 for normal/small text).
- **How to fix:** Darken `textTertiary` (e.g., `#64748B` or `#526075`) and lighten `darkTextTertiary` (e.g., `#8E8E93` / `#9CA3AF`) so timestamps and hints stay ≥ 4.5:1 while remaining visually muted.

### 14. Fixed heights clip at large text scales (`fontScale` up to `1.3x`)
- **Locations:** `lib/main.dart` (lines 99–101), plus:
  - `lib/screens/inbox.dart`: chip bar `SizedBox(height: 52)` (L167), `_SearchPill` `SizedBox(height: 52)` (L264), and `Text('Search messages, bills, amounts')` lacking `maxLines: 1, overflow: TextOverflow.ellipsis` (L269–270)
  - `lib/screens/search.dart`: search bar `SizedBox(height: 52)` (L202), filter bar `SizedBox(height: 60)` (L257)
  - `lib/screens/bills.dart`: header `SizedBox(height: 48)` (L57)
  - `lib/screens/settings.dart`: header `SizedBox(height: 48)` (L53)
  - `lib/theme/theme.dart`: `NavigationBarThemeData.height: 64` (L225)
- **What happens:** Because `main.dart` multiplies system text scaling by `m.fontScale` (up to `1.3x` at step `+3`), fixed heights can clip text or cause `RenderFlex` overflows on narrow phones.
- **How to fix:** Replace `SizedBox(height: ...)` wrappers with `ConstrainedBox(constraints: BoxConstraints(minHeight: ...))`, and add `maxLines: 1, overflow: TextOverflow.ellipsis` to `_SearchPill`'s placeholder text.

### 15. Missing `IconButton` tooltips, touch target floor, and failure semantics
- **Locations:**
  - Missing `tooltip:` on `IconButton`:
    - `lib/screens/bills.dart` (line 188 — card menu button)
    - `lib/screens/new_chat.dart` (line 54 — Back)
    - `lib/screens/recycle_bin.dart` (lines 72–75 — Back / Clear selection)
    - `lib/screens/settings.dart` (`ChipOrderScreen`, line 511 — Back)
    - `lib/screens/search.dart` (lines 341–344 — Remove recent search)
  - Small touch target at `-3` (`0.85x`) font scale: `OtpChip` (`lib/screens/inbox.dart`, line 522) uses `vertical: 8` padding without a minimum height; add `ConstrainedBox(constraints: const BoxConstraints(minHeight: 40))` (or `MaterialTapTargetSize.padded`).
  - Failed bubble semantics: `lib/screens/chat.dart` (line 437) — wrap failed bubbles in `Semantics(button: true, onTapHint: 'Retry sending message')` so screen readers announce the tap-to-retry action.
