# Animation & Transition Audit — MySMS

Evaluation of all animations and transitions across `lib/`:
1. **Whether current animations are genuinely needed** (or over-engineered / buggy)
2. **Which missing transitions would meaningfully improve UX**

---

## Status Checklist

### Implemented Now
- [x] Respect `MediaQuery.disableAnimationsOf(context)` via `Motion.pick(context, duration)` (`motion.dart`, `toast.dart`, `keyboard_resync.dart`, `home.dart`, `inbox.dart`, `chat.dart`, `bills.dart`)
- [x] Fix Inbox multi-select header jump by overlaying the contextual bar instead of toggling `Scaffold.appBar` (`inbox.dart`)
- [x] Remove per-bubble `AnimatedContainer` overhead during normal chat scrolling (`chat.dart`)
- [x] Tune `AnimatedCheck` (`420ms`, no initial delay, no duplicate haptic, subtle settle) (`toast.dart`)
- [x] Simplify `_Composer` dual-SIM pill switch (drop triple-nested vertical roll in favor of `AnimatedSize` + fade + `AnimatedRotation`) (`chat.dart`)
- [x] Add cross-fade transition between `By month` and `By card` in `BillsScreen` (`bills.dart`)
- [x] Use `Motion` tokens in `HomeScreen._onTab()` (`home.dart`)

### Remaining Recommended Improvements
- [ ] Replace `PageView` tab sliding with Material `FadeThroughTransition` (`home.dart`)
- [ ] Add subtle `AnimatedSwitcher` fade on `Chats ↔ Transactions` and Inbox chip filter switches (`inbox.dart`, `money.dart`)
- [ ] Add smooth entrance motion for newly sent / incoming bubbles in `ChatScreen` (`chat.dart`)
- [ ] Reuse `RowTransition` for deletions/restores in `BillsScreen` and `RecycleBinScreen` (`bills.dart`, `recycle_bin.dart`)
- [ ] Switch Inbox FAB collapse from custom `AnimatedSize` label padding to `FloatingActionButton.extended(isExtended: ...)` (`inbox.dart`)
- [ ] Decouple `BillCard._markPaid` persistence from the `650ms` visual delay (`bills.dart`)

---

## 1. Current Usage — Needed vs. Over-Engineered

### Genuinely Needed (Keep)
- **`KeyboardResync` (`lib/widgets/keyboard_resync.dart`):** Slides away stale keyboard bottom insets (`280ms`, `Easing.emphasizedDecelerate`) when returning from background, solving an Android/Flutter IME inset desync.
- **`RowTransition` (`lib/theme/motion.dart`, `inbox.dart`, `chat.dart`):** Lifts, fades, and collapses space (`480ms`) on delete and reverses on Undo, keeping spatial context clear.
- **`Hero(tag: 'search')` (`inbox.dart`, `search.dart`):** Connects the inbox search pill to the active search input.
- **`AnimatedSize` on collapsible sections (`bills.dart`, `inbox.dart`):** Smoothly opens/closes `Paid` history and `_BillsDueCard` without list jumps.
- **`AnimatedScale` on `Latest messages` FAB (`chat.dart`):** Prevents the jump-to-bottom button from popping abruptly over messages.
- **Multi-select avatar `ScaleTransition` (`inbox.dart`):** Crisp tactile confirmation when selecting rows.
- **`DelayedProgress` & Search `AnimatedOpacity` (`common.dart`, `search.dart`):** Prevents 2px progress-bar flicker during fast local queries.
- **In-place confirmation swaps (`OtpChip`, `BillCard` `"Paid ✓"`) & `_TopToast` (`inbox.dart`, `bills.dart`, `toast.dart`):** Immediate feedback in thumb reach.
- **`PredictiveBackPageTransitionsBuilder` (`theme.dart`):** Native Android 14+ predictive back support.

### Over-Engineered or Problematic (Fixed or Recommended)
1. **Per-bubble `AnimatedContainer` in `ChatScreen` *(Fixed)*:** Every message bubble allocated an `AnimatedContainer` just for the find-in-chat `current` border. Now uses a plain `Container` during normal chat browsing and `AnimatedContainer` only when `find != null`.
2. **`AnimatedCheck` timing & duplicate haptic *(Fixed)*:** Previously ran a `150ms` delay + `900ms` bounce (`1.22x`) + delayed haptic inside a `2500ms` toast. Tuned to `420ms` with no initial delay, subtle `1.08x` settle, and no duplicate haptic.
3. **Triple-nested SIM pill transition *(Fixed)*:** Simplified from `AnimatedSize` + `ClipRect`/`SlideTransition`/`FadeTransition` + `AnimatedRotation` down to `AnimatedSize` + simple fade + `AnimatedRotation`.
4. **No `disableAnimations` accessibility support *(Fixed in core flows)*:** Added `Motion.pick(context, duration)` and reduced-motion shortcuts in `RowTransition`, `_TopToast`, `AnimatedCheck`, `KeyboardResync`, `HomeScreen`, `InboxScreen`, `ChatScreen`, and `BillsScreen`.
5. **Inbox FAB `AnimatedSize` squeeze *(Open)*:** Wrapping padded text inside `AnimatedSize` with `extendedIconLabelSpacing: 0` squeezes unevenly; prefer `FloatingActionButton.extended(isExtended: _fabExtended, ...)` or a static FAB like `BillsScreen`.
6. **`BillCard._markPaid` 650ms state delay *(Open)*:** `billMarkPaid` runs after a `650ms` UI delay; if the user leaves the screen before it completes, `mounted` is false and the Undo toast is skipped.

---

## 2. Missing Transitions That Enhance UX

1. **Prevent Inbox multi-select header jump *(Fixed)*:** Toggling `Scaffold.appBar` pushed the list down by `56px` right under the user's finger on long-press. Replaced with an overlaid contextual bar (`AnimatedOpacity` + `Material` + `SafeArea`).
2. **`By month ↔ By card` cross-fade *(Fixed)*:** Wrapped `_PaidHistory` groups in `AnimatedSwitcher(duration: Motion.pick(context, Motion.fast))`.
3. **Fade-through tab switching instead of `PageView` *(Open)*:** Tapping `Messages ↔ Settings` in `HomeScreen` drags `Bills` across the screen and `PageView` gestures compete with horizontal chip/balance scrolling. Using `FadeThroughTransition` (already in `animations`) fixes both.
4. **`Chats ↔ Transactions` & Inbox chip transitions *(Open)*:** Adding a quick cross-fade (`Motion.fast`) avoids harsh single-frame list swaps.
5. **New message arrival / send entrance (`chat.dart`) *(Open)*:** A calm `200ms` slide-up + fade-in for newly inserted index-0 messages makes sending feel responsive without jumping older bubbles.
6. **`RowTransition` parity in `BillsScreen` & `RecycleBinScreen` *(Open)*:** Reusing `RowTransition` when deleting/restoring bills or bin items matches the smooth behavior in Inbox and Chat.
