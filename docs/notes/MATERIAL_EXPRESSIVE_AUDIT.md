# Audit: Messages against current Android design (Material 3 Expressive)

Date: 2026-12-15. Review only: nothing has been changed.

**Benchmark:** what Google's own apps do on Android 16 (Messages, Gmail, Settings), which follow
Material 3 Expressive. "Baseline" below means the 2023 Material 3 that Flutter's built-in widgets
implement. Flutter has no official Material 3 Expressive widgets yet; the Flutter team says work is
under way, and community packages exist.

**Already current:** edge-to-edge screens, predictive back, a 64 dp navigation bar (Expressive's
shorter "flexible" bar) with a count badge, bottom sheets with a drag handle and 28 dp corners,
filter chips for categories, the Android 13+ notification permission, optional wallpaper colours,
and, since today, grouped cards in the inbox and a tonal (pale) New chat button.

## Gaps, most visible first

| # | Where | Now | Current Android | Visibility | Effort |
|---|---|---|---|---|---|
| 1 | **Buttons**, everywhere (27 filled, 17 outlined, 13 text) | Rounded rectangles, 12 dp corners (from Expenses) | Fully rounded (pill) buttons. Expressive also squares the corners slightly while pressed. Even baseline Material 3 uses pills. | High | Low: one theme change. The press morph needs a small custom button. |
| 2 | **Settings groups** (and the Bills and Accounts sections) | One bordered card per group, rows split by divider lines | Android 16 Settings: each row is its own rounded tile, with small gaps, rounder outer corners and no dividers. The same grouped style as the new inbox. | High | Low: one widget (`_Group`). |
| 3 | **Section titles** (13 places) | "PAYMENTS": small, uppercase, letter-spaced | Sentence case ("Payments"), in the accent colour, slightly larger. Uppercase labels are the older Material 2 style. | High | Low: one widget (`SectionLabel`). |
| 4 | **Chat bubbles** | Received bubbles have a 1 px border. Every bubble has the same corners. | Google Messages: borderless tonal bubbles. Consecutive messages from one side form a group: corners facing the neighbour are small, the outer ones round. | High | Medium |
| 5 | **Message box** in chat | Outlined pill with a border | A filled pill with no border, and a filled round send button | High | Low |
| 6 | **Screen titles** (Settings, Bills, sub-screens) | Fixed small app bar, or a fixed large title (inbox) | A large title that shrinks into the bar as you scroll (Android 16 Settings, Gmail settings) | Medium | Low to medium: Flutter's large app bar does this. |
| 7 | **Loading** (9 spinners, 7 progress bars) | Plain circular spinner; flat progress bars | Expressive loading indicator, a shape that morphs while waiting. Wavy progress bars for scan and download progress. | Medium | Medium: hand-built, or a community package. |
| 8 | **Two-way switches** (paid bills, chip messages, Transactions view) | Segmented buttons (baseline) | Connected button group: pill buttons side by side, the selected one filled and rounder. Segmented buttons still exist, but Google's apps have moved to button groups. | Medium | Low |
| 9 | **⋮ menus** (inbox, chat) | Flutter's popup menu: plain list, 16 dp corners | Expressive menus: rounder container, rounded highlight on items, gaps between groups of items, a check for on/off items | Medium | Medium: custom menu. |
| 10 | **Other lists**: search results, recycle bin, cards and accounts, new chat contacts, chip editor | Mixed: some bordered cards, some flat rows | The same grouped tiles as the inbox, so every list looks alike | Medium | Low once #2 exists |
| 11 | **Switches** | Shrunk to about 80% at your request | Standard size (Android 16 Settings uses full-size switches) | Low to medium | Trivial either way. Your call: it's a deliberate choice. |
| 12 | **Motion** | Material 3 curves (fixed timing) | Expressive spring motion: slight overshoot and settle on sheets, chips and button presses | Low: felt more than seen | Medium |
| 13 | **Toasts** | Custom floating message at the bottom | Snackbar. Ours looks and acts like one, so this is fine. | Low | None |
| 14 | **Search** | Search icon in the title row (your choice) | Gmail and Messages use a pill search bar at the top. Kept as decided; listed only for completeness. | — | — |

## How to build it

- **Hand-build #1–6, #8 and #10** by restyling standard Flutter widgets. They're shapes, spacing and
  colours, so they need no new dependency.
- **#7 and #9:** hand-build them too. A community package (`material_3_expressive`) has them, but it
  replaces Flutter's material import across the app and is third-party code in an SMS app. Better to
  take the official widgets when Flutter ships them.
- **#12:** add spring motion to sheets, chips and button presses after the visual changes. It's
  the least visible.

## Suggested order

1. Buttons, section titles, Settings groups and other lists (#1, #2, #3, #10): the whole app changes
   look at once. Low risk.
2. Chat bubbles and message box (#4, #5): the screen you use most after the inbox.
3. Collapsing titles and button groups (#6, #8).
4. Loading indicators, menus and motion (#7, #9, #12).
