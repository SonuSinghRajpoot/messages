# Functional & Modern Transaction Gap Analysis — MySMS

Technical review of the Kotlin engine (`android/app/src/main/kotlin/com/mysms/app/`) and its integration with the Flutter UI (`lib/`), focusing on core functional gaps and what is missing for modern digital transactions (UPI, RuPay-on-UPI, e-mandates, cards, refunds, forex, investments, and contemporary fraud).

---

## Summary Checklist

### Core Engine & Functional Gaps
- [ ] **P0** Fix Search `LIMIT 300` pre-filtering truncation (`SearchIndex.kt`, `Bridge.kt`)
- [ ] **P1** Decouple thread-level category from latest message snippet alone (`SmsRepository.kt`)
- [ ] **P1** Replace catch-all `Category.TRANSACTIONS` fallback with a dedicated Updates/Service category (`Classifier.kt`)
- [ ] **P1** Allow read-only bill scan in Preview mode (`Bridge.kt`)
- [ ] **P2** Route incoming `Category.BILLS` SMS to `CH_BILLS` or dedicated bill-statement channel (`Notifier.kt`)
- [ ] **P2** Add clickable links/UPI IDs/phone numbers in non-scam chat bubbles (`lib/screens/chat.dart`)
- [ ] **P2** Add bulk selection in Inbox/Chat and CSV/JSON export

### Modern Transaction Gaps & Capabilities
- [ ] **P1** Separate `FAILED` / `DECLINED` and `REFUND` / `REVERSAL` from `DEBIT` / `CREDIT` (`Classifier.kt`, `TxnDirection.kt`)
- [ ] **P1** Build a structured `Transaction` parser (amount, rail, merchant/VPA, account last-4, balance/limit, UTR)
- [ ] **P1** Surface e-mandates / UPI Autopay / SI Hub 24h pre-debit notices instead of dropping them (`BillParser.kt`)
- [ ] **P2** Add multi-currency / forex detection (`USD`, `EUR`, `GBP`, `AED`, `SGD`, `$`, `€`, `£`) (`Classifier.kt`, `QueryParser.kt`)
- [ ] **P2** Add a chronological Transactions ledger & live Account Balance / Credit Limit snapshot
- [ ] **P2** Expand `Senders.KNOWN` & `ScamDetector` for 2026 financial senders and UPI/APK/impersonation scams
- [ ] **P3** Add 1-tap `Copy UTR`, suspicious-txn alerts, and export/deep-link to the Expenses app

---

## Part 1: Core Engine & Functional Gaps

### 1. Search filters miss older transactions (`LIMIT 300` applied before category/direction)
- **Location:** `android/app/src/main/kotlin/com/mysms/app/search/SearchIndex.kt` (`SearchQuery.limit = 300`, line 32; `search()`, line 147) and `android/app/src/main/kotlin/com/mysms/app/bridge/Bridge.kt` (`search()`, lines 477–490)
- **What happens:** `SearchIndex.search` runs `ORDER BY m.date DESC LIMIT 300` *before* `Bridge.search` filters rows by `category` and `TxnDirection`. If a user filters by `Category = TRANSACTIONS` + `Debit` (or `Category = BILLS`) without text, only the newest 300 messages across the entire inbox are scanned—older matching transactions beyond those 300 messages are silently missed.
- **Also in `Bridge.search` (lines 499–505):** Bill search is skipped whenever `subId != null` or `direction != null`, and does not match `accountRef` / last-4 digits (only `b.biller` and exact `totalDue`/`minDue`).
- **How to fix:**
  - Store `category` and `direction` (or parsed transaction metadata) in `search.db` (`meta` table) during `SearchIndex.sync()` so filtering happens inside SQLite *before* `LIMIT`.
  - Allow matching `b.accountRef` in bill search.

### 2. Thread category depends solely on the latest snippet
- **Location:** `android/app/src/main/kotlin/com/mysms/app/data/SmsRepository.kt` (`loadConversations`, lines 80–84)
- **What happens:** Every conversation row is categorized using `categorize(first, snippet)` (the single most recent message). Because banks/merchants send **OTPs, UPI debits, card bills, and offers** from the same sender ID (e.g., `HDFCBK`, `SBIINB`), receiving an OTP causes the entire bank thread to disappear from the **Transactions** chip and jump into **OTP** until another transaction arrives.
- **How to fix:**
  - Track thread capabilities/tags or separate message-level browsing (see Part 3: *Chronological Transactions Ledger*), or let a bank/sender thread appear in `Transactions` if it contains recent transactions even when its latest snippet is an OTP.

### 3. Catch-all fallback dumps non-financial noise into `TRANSACTIONS`
- **Location:** `android/app/src/main/kotlin/com/mysms/app/classify/Classifier.kt` (lines 44–45)
- **What happens:** After checking Contact, OTP, Personal/Scam, Promotional `-P`, Bill, Transaction, and Promo, `Classifier.classify` falls back to:
  ```kotlin
  // Service updates (deliveries, account alerts) without a better fit. [Assumption]
  return Category.TRANSACTIONS
  ```
  Courier updates, flight reminders, telecom validity notices, missed-call carrier alerts, and generic service SMS all land in `Transactions`.
- **How to fix:** Introduce a separate `UPDATES` / `SERVICE` (or `OTHER`) category/chip—or route non-financial service alerts out of `Transactions`—so `Transactions` stays strictly financial.

### 4. Preview mode leaves the Bills tab empty
- **Location:** `android/app/src/main/kotlin/com/mysms/app/bridge/Bridge.kt` (`"startScan"`, line 288) and `README.md` (lines 29–33)
- **What happens:** `startScan` checks `if (activity.isDefaultSmsApp())` before running `c.bills.initialScan()`. Users trying the app in Preview mode (`Allow reading` without switching default SMS app) see an empty Bills tab and cannot evaluate bill detection.
- **How to fix:** Allow `initialScan()` when `activity.canReadSms()` is true (still keeping reminder alarms/notifications gated on `isDefaultSmsApp()` so there are no duplicate alerts).

### 5. Notification channel routing, clickable links, and bulk operations
- **Notification channel (`Notifier.kt`, line 54):** `channelFor(Category.BILLS)` routes incoming bill-statement SMS to `CH_TRANSACTIONS` instead of `CH_BILLS`.
- **Non-scam links/numbers (`lib/screens/chat.dart`, line 465):** Chat bubbles render `SelectableText` with no tappable URLs, phone numbers, or UPI IDs (even though `Bridge.kt` exposes `"openUrl"` and `"dial"`). Only scam messages disable links—legitimate links should be tappable (ideally with a confirmation prompt or domain preview).
- **Bulk triage & export:** `RecycleBinScreen` supports multi-select, but `InboxScreen` and `ChatScreen` only support single-item long-press actions, and there is no CSV/JSON export or local backup of bills/transactions.

---

## Part 2: Gaps for Modern ("This Age") Transactions

Currently, a "transaction" is only a raw SMS matching `AMOUNT && TXN_VERB` (`Classifier.kt` line 48) with a first-word `DEBIT`/`CREDIT` regex (`TxnDirection.kt` lines 8–22). That breaks down on modern payment patterns:

### 1. Failed, Declined, and Pending transactions are misclassified as Debits
- **Location:** `Classifier.kt` (lines 48, 57–60) and `TxnDirection.kt` (lines 8–9)
- **What happens:** `"Txn of Rs 1,200 on Card XX1234 declined due to insufficient funds"` or `"UPI payment of Rs 499 failed"` matches `AMOUNT` + `txn`/`debited`/`paid` and classifies as `TRANSACTIONS` + `DEBIT`.
- **How to fix:** Add explicit `FAILED` / `DECLINED` / `PENDING` / `REVERSED` status detection before assigning `DEBIT`/`CREDIT`, and exclude failed/declined messages from spend totals and `Debit` search results.

### 2. Refunds, Reversals & Cashback are mixed with Income (`CREDIT`)
- **Location:** `TxnDirection.kt` (line 9)
- **What happens:** `CREDIT_WORDS` includes `refund(ed)?` and `cashback` alongside `credited`, `received`, and `deposited`. Refunds and reversals are net-zero adjustments to prior spending, not income.
- **How to fix:** Introduce a distinct `REFUND` / `REVERSAL` (or `TxnKind`: `DEBIT`, `CREDIT`, `REFUND`, `FAILED`, `AUTOPAY_NOTICE`, `SELF_TRANSFER`) so users can filter real credits vs. refunds accurately.

### 3. UPI Autopay, e-Mandates & Subscriptions are explicitly dropped
- **Location:** `BillParser.kt` (`isAutomatic`, lines 36, 159–162)
- **What happens:** `BillParser` rejects any SMS matching `standing instruction`, `e-mandate`, `si hub`, `auto-debit`, `auto pay`, `to be debited`, `will be debited`, `nach`.
- **Why this matters today:** Under RBI e-mandate rules, banks and card issuers send 24-hour pre-debit SMS for OTT subscriptions (Netflix, Spotify, YouTube, Apple/Google), SIPs, broadband, and UPI Autopay mandates (`"Rs 649 will be auto-debited on 15-Dec for..."`). Dropping them removes visibility into upcoming recurring charges and forgotten subscriptions.
- **How to fix:** Parse these into a separate **"Upcoming Auto-debits / Mandates"** model (distinct from manual-pay Bills, without loud overdue alarms) so users can see scheduled auto-debits for the week and ensure sufficient account/UPI balance.

### 4. Modern UPI, RuPay-on-UPI, and Self-Transfer nuances aren't parsed
- **Missing fields:** No extraction of:
  - **Payment rail:** `UPI`, `UPI Lite` (wallet load vs micro-txn), `RuPay Credit Card on UPI` (mentions both UPI and Card `XX1234`), `Credit Card`, `Debit Card`, `ATM`, `IMPS / NEFT / RTGS`, `Wallet / BNPL`.
  - **Counterparty / Merchant / VPA:** e.g., `to VPA swiggy@axisbank`, `at ZOMATO`, `Info: UPI/...`.
  - **Reference / UTR:** 12-digit UPI Ref / UTR / RRN number.
  - **Account & Balance / Credit Limit:** Account/card last-4 + `Avl bal Rs ...` / `Avail Lmt Rs ...`.
  - **Self-transfers:** Transfers between a user's own accounts (e.g., HDFC `••1234` debited + SBI `••4821` credited for the same amount within minutes) currently look like one spend + one income.

### 5. International / Forex transactions are missed
- **Location:** `Classifier.kt` (`AMOUNT`, line 55) and `QueryParser.kt` (`AMOUNT_IN_TEXT`, line 6)
- **What happens:** Both regexes only recognize `Rs.`, `INR`, and `₹`. Card/forex alerts such as `"Spent USD 20.00 on HDFC Bank Card XX1234 at OPENAI"` or `"EUR 45.50"` fail `isTransaction()`, land in fallback, and are not indexed as amounts in search.
- **How to fix:** Support common ISO currency codes and symbols (`USD`, `EUR`, `GBP`, `AED`, `SGD`, `AUD`, `CAD`, `JPY`, `$`, `€`, `£`) in both `Classifier` and `QueryParser`, storing currency code + amount.

### 6. Investments, SIPs, FASTag, and BNPL/Wallets aren't distinguished
- **Location:** `Classifier.kt` (`Senders.KNOWN`, lines 113–128)
- **What happens:** High-frequency modern financial senders (e.g., Zerodha, Groww, CAMS, KFintech, BSE/NSE, IHMCL/NHAI FASTag, Simpl, LazyPay, Amazon Pay Later, NPCI) are missing from `KNOWN` and aren't tagged separately from consumption spending.

### 7. Contemporary Financial Scam Vectors
- **Location:** `ScamDetector.kt` (lines 4–30) and `Classifier.kt` (lines 32–34)
- **What happens:**
  - `ScamDetector` covers KYC/PAN expiry, lottery prizes, electricity disconnection, WFH links, and card/SIM blocked + short links.
  - It misses newer patterns: fake **UPI collect / QR / "receive money by entering PIN"** lures, **APK / remote-access** lures, **courier / customs / TRAI / "digital arrest"** threats, and **spoofed debit/UPI texts from 10-digit personal phone numbers** (in `Classifier.kt` lines 32–34, a personal 10-digit number sending fake `"Rs 4,999 debited from A/c..."` without a link or KYC word falls into `Category.PERSONAL`).

---

## Part 3: Recommended Capabilities to Build Next

1. **Structured `Transaction` Extraction & Chronological Ledger**
   - Add a `TransactionParser` (parallel to `OtpParser` and `BillParser`) producing:
     `amount`, `currency`, `status` (`SUCCESS`, `FAILED`, `REVERSED`, `UPCOMING_AUTOPAY`), `direction` (`DEBIT`, `CREDIT`, `REFUND`, `SELF_TRANSFER`), `rail` (`UPI`, `UPI_LITE`, `CARD`, `RUPAY_UPI`, `BANK_TRANSFER`, `ATM`, `WALLET`), `merchant`, `vpa`, `utr`, `accountRef`, `availableBalance`, `availableLimit`.
   - Expose a **chronological Transactions feed** (either as a view toggle inside `InboxScreen`'s Transactions chip or a dedicated sub-view) instead of collapsing 20 HDFC transactions into 1 sender thread row.

2. **Live Account Balances & Credit Card Limits Strip**
   - Track the latest `availableBalance` / `availableLimit` per `(senderKey, accountRef)` from parsed SMS.
   - Surface a compact horizontal card strip (e.g., `HDFC ••1234 — ₹24,310`, `SBI Card ••4821 — ₹1.45L avail`) plus **Low Balance** warnings before due bills or upcoming auto-debits.

3. **Upcoming Auto-debits / Subscriptions Section**
   - Repurpose `BillParser.isAutomatic()` hits into a read-only **"Auto-pay & Mandates"** section on the Bills tab showing scheduled e-mandate debits for the next 7 days and total upcoming auto-debit commitment.

4. **Transaction Bubble Actions & "Expenses" App Bridge**
   - On transaction messages in Chat / Ledger:
     - **1-tap Copy UTR / Ref** chip (mirroring `OtpChip`)
     - **Report / Not me** quick action showing the bank's fraud helpline or block-card shortcut
     - **Send to Expenses** (intent/deep-link or local CSV export passing pre-parsed `amount`, `merchant`, `accountRef`, `date`, and `direction` to your Expenses app)

5. **Enhanced Financial Search**
   - Index `rail`, `status`, `accountRef`, and `utr` in `search.db` so users can filter/search by `"failed"`, `"refund"`, `"UPI"`, `"••1234"`, or amount thresholds (e.g., `> 5000`).
