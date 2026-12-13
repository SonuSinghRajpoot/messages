# Bills Tab Visual Hierarchy & Card Redesign Proposal

Design and hierarchy review of `BillCard`, `_AutoPaySection`, and `BillsScreen` in `lib/screens/bills.dart` (alongside `lib/engine.dart` and `android/.../bills/ReminderScheduler.kt`), with concrete layout and typography proposals for developer handoff.

---

## Implementation Checklist

- [ ] **P1** Split `BillCard` amount into hero amount (`totalDue` / `remaining`) + supporting line (`minDue` / `amountFromEarlier`) (`lib/screens/bills.dart`, `lib/engine.dart`)
- [ ] **P1** Pin account `••1234` pill separately from biller name & remove duplicate category label (`lib/screens/bills.dart`, `lib/engine.dart`)
- [ ] **P1** Replace raw colored due text with a soft tinted status pill + calm due date (`lib/screens/bills.dart`)
- [ ] **P1** Differentiate `Overdue` / `Due today` urgency vs. `Upcoming` (> 7 days) cards (`lib/screens/bills.dart`)
- [ ] **P1** Redesign `_AutoPaySection` with mini `DateTile` (`13 DEC`), `"Today"`/`"Tomorrow"` urgency badge, bolder amount, and trailing `chevronRight` (`lib/screens/bills.dart`)
- [ ] **P2** Fix `"You're all caught up."` empty state appearing above active `_AutoPaySection` (`lib/screens/bills.dart`)
- [ ] **P2** Move `_AutoPaySection` helper text into the section header (`lib/screens/bills.dart`)
- [ ] **P3** *(Optional)* Add top "Needed in next 7 days" cash-outflow summary strip (`lib/screens/bills.dart`)

---

## 1. Current Hierarchy Issues

### A. `BillCard` (`lib/screens/bills.dart`, lines 275–368)
1. **Compound `amountText` string at `20sp` (`titleLarge`):**
   `ReminderScheduler.amountText` (`ReminderScheduler.kt`, lines 97–110) returns concatenated strings such as `"Total ₹27,666.39 · Min ₹1,252"`, `"₹12,000 left · Min ₹1,252"`, `"Last premium ₹8,462"`, or `"Amount not known"`. Rendering the whole string at `20sp` makes labels (`Total`, `Min`) compete with the rupee figure, wraps awkwardly on narrow screens, and makes `"Amount not known"` overly loud.
2. **Duplicate kind label & truncated account digits:**
   `Bill.title` (`lib/engine.dart`, line 222) builds `"$biller ••1234"` (where `biller` already includes `"Credit Card"`, `"Loan EMI"`, or `"Insurance"`), and the subtitle repeats `b.kindLabel` (`"Credit card · Monthly"`). On narrow phones, `maxLines: 1, overflow: TextOverflow.ellipsis` clips the trailing `••1234` digits.
3. **Uniform visual weight across urgency states:**
   `Overdue`, `Due today`, and `Upcoming` (25 days out) share identical card size, `44×44` icon, and `Mark paid` tonal button—differing only in accent color.
4. **Contradictory empty state (`lib/screens/bills.dart`, line 167):**
   When `unpaid.isEmpty` and `_auto.isNotEmpty`, `"You're all caught up."` appears directly above `"AUTO-PAY · NEXT 7 DAYS"`.

### B. `_AutoPaySection` (`lib/screens/bills.dart`, lines 400–511)
1. **Visually identical to Paid History (`_PaidRow`):**
   Both `_AutoPaySection` and `_PaidRow` (`bills.dart`, lines 622–700) use a `36×36` grey rounded-`10` icon box, `bodyLarge w500` title, `12sp` grey metadata, and right-aligned amount. Scheduled upcoming auto-debits look like completed payment history.
2. **Timing urgency buried in `12sp` grey text:**
   `"Today"` and `"Tomorrow"` blend into `"Today · Card: ••1234"` in `textSecondary` instead of standing out.
3. **Missing tap affordance & detached caption:**
   Tapping a row opens the bank's SMS in `ChatScreen`, but there is no trailing `chevronRight` cue, and `"Debited automatically..."` sits below the card instead of framing the section header.

---

## 2. Proposed Redesigns

### Proposal 1: 3-Tier `BillCard` Hierarchy (Identity → Hero Amount + Status Pill → Date & Action)

```text
BEFORE                                    AFTER
┌───────────────────────────────────┐     ┌───────────────────────────────────┐
│ [💳] HDFC Bank Credit Card ••... ⋮│     │ [💳] HDFC Bank          [••1234] ⋮│
│      Credit card · Monthly        │     │      Credit card · Monthly        │
│                                   │     │                                   │
│ Total ₹27,666.39 · Min ₹1,252     │     │ ₹27,666.39          [Due in 3d] │
│ Due in 3 days · 15 Dec [Mark paid]│     │ Min ₹1,252 · Due 15 Dec           │
│                                   │     │                       [Mark paid] │
└───────────────────────────────────┘     └───────────────────────────────────┘
```

#### Changes to Apply
1. **Split amount into Hero Figure + Supporting Metadata:**
   - Use `Bill.remaining` / `Bill.totalDue` (`lib/engine.dart`) directly instead of relying solely on `amountText`:
     - **Hero line:** `headlineMedium` (`24sp w700`, `tabularFigures`) for the rupee amount (`Fmt.money` / `Fmt.rupees`), or muted `bodyLarge` (`"Amount pending"`) when `totalDue == null && minDue == null`.
     - **Supporting line (`bodySmall`, `textSecondary`):** Put `"Min ₹1,252"`, `"₹12,000 left of ₹27,666"`, or `"Based on last bill"` below the hero figure.
2. **Pin account `••1234` as a non-truncating pill:**
   - Display `b.biller` cleanly on the left (avoiding appending `Credit Card` if `kindLabel` is shown below, or omitting redundant `kindLabel` when already in `b.biller`) and place `••${b.last4}` in a compact `surfaceContainerHigh` pill (`labelMedium`, `tabularFigures`) before the `⋮` menu button so it never truncates.
3. **Add a soft status pill + differentiate urgency:**
   - Move `dueText` into a compact tinted pill opposite the hero amount (`accent.withValues(alpha: 0.12)` background, `accent` `labelMedium` text), with `"Due 15 Dec"` in `bodySmall` beside/below.
   - For **Overdue / Due today**, use a primary `FilledButton` (`Mark paid`) or a subtle `accent` border tint; keep `FilledButton.tonal` and tighter vertical padding (`14px`) for `Upcoming` (> 7 days) bills.

---

### Proposal 2: Calendar-Led `_AutoPaySection` (Distinct from Paid History)

```text
BEFORE                                    AFTER
AUTO-PAY · NEXT 7 DAYS           ₹14,500  AUTO-PAY · NEXT 7 DAYS    Total ₹14,500
┌───────────────────────────────────┐     Debited automatically — keep balance ready
│ [↺] Netflix                       │     ┌───────────────────────────────────┐
│     Today · Card: ••1234      ₹649│     │ [13 ] Netflix          [Today]  ₹649 ›│
├───────────────────────────────────┤     │ [DEC] Card ••1234                   │
│ [↺] SIP Mutual Fund               │     ├───────────────────────────────────┤
│     Tue, 16 Dec · A/c: ••45  ₹10k │     │ [16 ] Mutual Fund SIP         ₹10,000 ›│
└───────────────────────────────────┘     │ [DEC] Tue · A/c ••4521              │
Debited automatically. Keep enough...     └───────────────────────────────────┘
```

#### Changes to Apply
1. **Replace `AppIcons.restore` box with a mini `DateTile` (`40×40`):**
   - Render day (`13`) + short month (`DEC`) stacked inside a `rounded-12` container (`primaryContainer` tint for Today/Tomorrow, `surfaceContainerHigh` for later in the week). This immediately distinguishes scheduled upcoming debits from completed `_PaidRow` history.
2. **Highlight `"Today"` / `"Tomorrow"` with an inline status pill:**
   - When `diff <= 1`, render a small `Today` / `Tomorrow` pill (`primaryContainer` or `warning` soft tint) instead of burying it inside grey `bodySmall` text.
3. **Emphasize debit amount & add tap cue:**
   - Render row amounts in `titleSmall` (`w600`, `tabularFigures`) and add a `HeroIcon(AppIcons.chevronRight, size: 16, color: context.textTertiary)` on the right to indicate tapping opens the pre-debit SMS.
4. **Move caption to header & fix empty state:**
   - Place `"Debited automatically — keep enough balance or limit."` directly under `SectionLabel('Auto-pay · next 7 days')`.
   - At `bills.dart` line 167, guard `unpaid.isEmpty && scanning == null` when `_auto.isNotEmpty` (either hide `"You're all caught up."` or soften to `"No manual bills due"`).

---

### Proposal 3 *(Optional)*: Top "Needed in Next 7 Days" Summary Strip

When `overdue`, `week`, or `_auto` are non-empty, show a compact top summary `AppCard`:
- **Left:** `"Needed in next 7 days"` + combined INR total (`headlineSmall` / `titleLarge`, `tabularFigures`).
- **Right / Sub-row:** Compact breakdown chips (`₹27,666 bills` · `₹14,500 auto-pay`).
