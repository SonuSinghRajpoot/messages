import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../app_model.dart';
import '../engine.dart';
import '../theme/design.dart';
import '../theme/icons.dart';
import '../theme/motion.dart';
import '../widgets/common.dart';
import 'accounts.dart';
import 'chat.dart';

/// Bills (SPEC §10–11): found in SMS or added by hand, with reminders until paid.
class BillsScreen extends StatefulWidget {
  const BillsScreen({super.key});

  @override
  State<BillsScreen> createState() => _BillsScreenState();
}

/// Bills playing their exit animation before they are deleted.
final _deleting = ValueNotifier<Set<int>>({});

/// Bills just marked paid (already saved), kept in place as unpaid for a moment so the green
/// "Paid" shows before the card moves to the paid list.
final _paying = ValueNotifier<Map<int, Bill>>({});

/// Animates the bill's card out, then deletes it.
void deleteBillAnimated(int id) => _deleting.value = {..._deleting.value, id};

class _BillsScreenState extends State<BillsScreen> {
  @override
  void initState() {
    super.initState();
    _deleting.addListener(_changed);
    _paying.addListener(_changed);
  }

  @override
  void dispose() {
    _deleting.removeListener(_changed);
    _paying.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  bool _showPaid = false;
  bool _fabExtended = true; // shrinks to an icon while scrolling down, as in the inbox

  /// Auto-debits banks announced for the next 7 days (read from messages, refreshed as they arrive).
  List<Map<String, Object?>> _auto = const [];
  List<Map<String, Object?>> _balances = const [];
  int _autoVersion = -1;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final v = AppScope.of(context).smsVersion;
    if (v != _autoVersion) {
      _autoVersion = v;
      Engine.list('autoDebits')
          .then((a) {
            if (mounted) setState(() => _auto = a);
          })
          .catchError((_) {});
      Engine.list('balances')
          .then((b) {
            if (mounted) setState(() => _balances = b);
          })
          .catchError((_) {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final m = AppScope.of(context);
    // A bill just marked paid stays in its unpaid spot for a moment (see [_paying]).
    final holding = _paying.value;
    final unpaid = [
      for (final b in m.bills)
        if (holding[b.id] != null) holding[b.id]! else if (!b.isPaid) b,
    ]..sort((a, b) => a.dueEpochDay.compareTo(b.dueEpochDay));
    final overdue = unpaid.where((b) => b.daysUntil < 0).toList();
    final week = unpaid.where((b) => b.daysUntil >= 0 && b.daysUntil <= 7).toList();
    final later = unpaid.where((b) => b.daysUntil > 7).toList();
    final paid = m.bills.where((b) => b.isPaid && !holding.containsKey(b.id)).toList()
      ..sort((a, b) => (b.paidAt ?? 0).compareTo(a.paidAt ?? 0));
    final scanning = m.scanProgress;

    // An announced auto-debit that pays a bill shows on the bill ("Auto-pay on 15 Dec") and is
    // left out of the Auto-pay list, so it isn't counted twice.
    final autoFor = <int, Map<String, Object?>>{};
    for (final b in unpaid) {
      final a = autoDebitFor(b, _auto);
      if (a != null) autoFor[b.id] = a;
    }
    final autos = _auto.where((a) => !autoFor.values.contains(a)).toList();

    List<Widget> section(String title, List<Bill> bills) => [
      if (bills.isNotEmpty) SectionLabel(title),
      for (final b in bills)
        RowTransition(
          key: ValueKey('bill-${b.id}-${b.isPaid}'),
          removing: _deleting.value.contains(b.id),
          onRemoved: () async {
            await Engine.call('billDelete', {'id': b.id});
            _deleting.value = {..._deleting.value}..remove(b.id);
          },
          child: Padding(
            padding: const EdgeInsets.fromLTRB(AppDesign.screenH, 0, AppDesign.screenH, 10),
            child: BillCard(bill: b, autoPay: autoFor[b.id]),
          ),
        ),
    ];

    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'fab-bills',
        onPressed: () => showBillEditor(context),
        tooltip: 'Add bill',
        extendedPadding: const EdgeInsets.symmetric(horizontal: 16),
        extendedIconLabelSpacing: 0,
        icon: HeroIcon(AppIcons.plus, color: context.colors.onPrimary),
        label: AnimatedSize(
          duration: Motion.medium,
          curve: Motion.emphasized,
          child: _fabExtended
              ? const Padding(
                  padding: EdgeInsetsDirectional.only(start: 12, end: 4),
                  child: Text('Add bill', maxLines: 1, softWrap: false),
                )
              : const SizedBox.shrink(),
        ),
      ),
      body: NotificationListener<UserScrollNotification>(
        onNotification: (n) {
          final ext = n.direction != ScrollDirection.reverse;
          if (n.direction != ScrollDirection.idle && ext != _fabExtended) setState(() => _fabExtended = ext);
          return false;
        },
        child: CustomScrollView(
          slivers: [
            SliverSafeArea(
              bottom: false,
              sliver: SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 48),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Text('Bills', style: context.text.headlineMedium),
                    ),
                  ),
                ),
              ),
            ),
            if (scanning != null)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Finding bills in your messages…',
                        style: context.text.bodyMedium?.copyWith(color: context.textSecondary),
                      ),
                      const SizedBox(height: 8),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: LinearProgressIndicator(value: scanning, minHeight: 6),
                      ),
                    ],
                  ),
                ),
              ),
            if (unpaid.isEmpty && scanning == null)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.only(top: 40),
                  child: EmptyState(
                    icon: AppIcons.check,
                    title: autos.isNotEmpty
                        ? 'No bills to pay by hand'
                        : m.bills.isEmpty
                        ? 'No upcoming bills'
                        : "You're all caught up.",
                    body: autos.isNotEmpty
                        ? 'Auto-pay below takes care of itself.'
                        : m.bills.isEmpty
                        ? 'Bills found in your messages appear here. You can also add one.'
                        : null,
                  ),
                ),
              ),
            SliverList.list(
              children: [
                ...section('Overdue', overdue),
                ...section('Due this week', week),
                ...section('Upcoming', later),
                if (autos.isNotEmpty) _AutoPaySection(items: autos, balances: _balances),
                if (paid.isNotEmpty) ...[
                  SectionLabel(
                    'Paid',
                    trailing: TextButton(
                      onPressed: () => setState(() => _showPaid = !_showPaid),
                      child: Text(_showPaid ? 'Hide' : 'Show ${paid.length}'),
                    ),
                  ),
                  AnimatedSize(
                    duration: Motion.pick(context, Motion.medium),
                    curve: Motion.emphasized,
                    alignment: Alignment.topCenter,
                    child: _showPaid
                        ? Column(
                            children: [
                              _PaidHistory(paid: paid),
                              Padding(
                                padding: const EdgeInsets.all(8),
                                child: Text('Paid bills stay here for 12 months.', style: context.text.bodySmall),
                              ),
                            ],
                          )
                        : const SizedBox(width: double.infinity),
                  ),
                ],
                const SizedBox(height: 110),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class BillCard extends StatefulWidget {
  const BillCard({super.key, required this.bill, this.autoPay});
  final Bill bill;

  /// An announced auto-debit that pays this bill, if any.
  final Map<String, Object?>? autoPay;

  @override
  State<BillCard> createState() => _BillCardState();
}

class _BillCardState extends State<BillCard> {
  bool _paid = false;

  Future<void> _markPaid() async {
    final bill = widget.bill;
    if (!await confirmMarkPaid(context, bill) || !mounted) return;
    HapticFeedback.heavyImpact();
    final hold = Motion.pick(context, const Duration(milliseconds: 650));
    // The toast goes on the root screen, so it still shows (with Undo) if this card is gone.
    final root = Navigator.of(context, rootNavigator: true).context;
    setState(() => _paid = true);
    // Saved at once; the card just stays put for a moment showing "Paid".
    _paying.value = {..._paying.value, bill.id: bill};
    await Engine.call('billMarkPaid', {'id': bill.id});
    await Future.delayed(hold);
    _paying.value = {..._paying.value}..remove(bill.id);
    if (root.mounted) showPaidToast(root, bill);
  }

  void _details() => showBillDetails(context, widget.bill, onMarkPaid: _markPaid);

  void _menu() {
    final b = widget.bill;
    showActionSheet(
      context,
      title: b.title,
      actions: [
        SheetAction('Edit', AppIcons.compose, () => showBillEditor(context, bill: b)),
        SheetAction(accountSettingsLabel(b.kind), AppIcons.settings, () => showAccountEditorFor(context, b)),
        if (!b.isPaid)
          SheetAction('Snooze', AppIcons.clock, () {
            Engine.call('billSnooze', {'id': b.id});
            showToast(context, 'Snoozed');
          }),
        if (b.isPaid)
          SheetAction('Mark as unpaid', AppIcons.restore, () => Engine.call('billMarkUnpaid', {'id': b.id})),
        SheetAction('Delete', AppIcons.trash, () async {
          final ok = await confirmSheet(
            context,
            title: 'Delete ${b.displayName}?',
            body: 'Its reminders stop. Your messages are not affected.',
            confirm: 'Delete',
            danger: true,
          );
          if (ok) deleteBillAnimated(b.id);
        }, danger: true),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final b = widget.bill;
    final auto = widget.autoPay;
    // Overdue and due-today bills ask for action; the rest stay calm.
    // Set to auto-pay in its card settings: no "Mark paid", a calm "Auto-pay" pill instead.
    final autoSet = b.autoPaySet && !b.isPaid && auto == null;
    final urgent = !b.isPaid && b.daysUntil <= 0 && auto == null && !autoSet;
    final accent = b.overdue ? context.danger : (b.daysUntil == 0 ? context.warning : context.colors.primary);
    final amount = b.amount;
    final hero = b.partlyPaid ? (amount! - b.paidAmount).clamp(0, amount).toDouble() : amount;
    final secondary = context.text.bodySmall?.copyWith(color: context.textSecondary);
    final what = b.kind == 'INSURANCE' ? 'premium' : 'bill';
    final basedOn = !b.amountFromEarlier
        ? null
        : b.amountFromDate == null
        ? 'Based on last $what'
        : 'Based on ${DateFormat(Fmt.of(b.amountFromDate!).year == DateTime.now().year ? 'MMM' : 'MMM yyyy').format(Fmt.of(b.amountFromDate!))} $what';
    final support = [
      if (b.partlyPaid)
        '${Fmt.rupeesWhole(b.paidAmount)} paid of ${Fmt.rupeesWhole(amount!)}'
      else if (b.totalDue != null && b.minDue != null)
        'Min ${Fmt.rupees(b.minDue!)}',
      ?basedOn,
    ].join(' · ');
    final dueDay = Fmt.date(b.dueDate);
    final status = b.overdue
        ? (b.daysUntil == -1 ? 'Overdue 1 day' : 'Overdue ${-b.daysUntil} days')
        : b.daysUntil == 0
        ? 'Due today'
        : b.daysUntil == 1
        ? 'Due tomorrow · $dueDay'
        : 'Due $dueDay · in ${b.daysUntil} days';
    final second = [
      [b.kindLabel, if (b.last4 != null) '••${b.last4}'].join(' '),
      if (b.repeat != BillRepeat.NONE) b.repeat.label,
    ].join(' · ');

    // One sentence for TalkBack instead of a dozen fragments.
    final spoken = [
      '${b.displayName} ${b.kindLabel.toLowerCase()}${b.last4 != null ? ' ending ${b.last4}' : ''}',
      hero != null ? '${Fmt.rupees(hero)} ${b.partlyPaid ? 'left' : 'due'}' : 'amount not known',
      if (auto != null) 'auto-pay on ${_autoDay(auto)}' else if (autoSet) 'paid by auto-pay, $status' else status,
    ].join(', ');

    final markPaid = AnimatedSwitcher(
      duration: Motion.pick(context, Motion.fast),
      child: _paid
          ? FilledButton(
              key: const ValueKey('paid'),
              style: FilledButton.styleFrom(
                disabledBackgroundColor: context.success,
                disabledForegroundColor: context.onSuccess,
              ),
              onPressed: null,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  HeroIcon(AppIcons.check, size: 16, color: context.onSuccess),
                  const SizedBox(width: 6),
                  const Text('Paid'),
                ],
              ),
            )
          : urgent
          ? FilledButton(
              key: const ValueKey('pay'),
              style: _compact,
              onPressed: _markPaid,
              child: const Text('Mark paid'),
            )
          : FilledButton.tonal(
              key: const ValueKey('pay'),
              style: _compact,
              onPressed: _markPaid,
              child: const Text('Mark paid'),
            ),
    );

    return Semantics(
      label: spoken,
      container: true,
      child: AppCard(
        onTap: _details,
        // A faint accent edge marks overdue / due-today cards without changing their size.
        border: urgent ? accent.withValues(alpha: 0.45) : null,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // 1. Who: icon, bank, kind and account digits (the digits never get cut off).
            Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  alignment: Alignment.center,
                  child: HeroIcon(billIcon(b), color: accent),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: ExcludeSemantics(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          b.displayName,
                          style: context.text.titleMedium,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        Text(second, style: secondary, maxLines: 1, overflow: TextOverflow.ellipsis),
                      ],
                    ),
                  ),
                ),
                // The 48 dp touch area centres the thin dots ~20 dp in from the edge; shift it so
                // the dots line up with the content's right edge (the touch area stays full size).
                Transform.translate(
                  offset: const Offset(22, 0),
                  child: IconButton(tooltip: 'More', icon: HeroIcon(AppIcons.more, size: 20), onPressed: _menu),
                ),
              ],
            ),
            const SizedBox(height: 14),
            // 2. How much, then the detail behind it.
            ExcludeSemantics(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    hero != null ? Fmt.rupees(hero) : 'Amount not known',
                    style: hero != null
                        ? context.text.titleLarge?.copyWith(fontFeatures: const [FontFeature.tabularFigures()])
                        : context.text.bodyLarge?.copyWith(color: context.textSecondary),
                  ),
                  if (b.partlyPaid) ...[
                    const SizedBox(height: 6),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(3),
                      child: LinearProgressIndicator(
                        value: (b.paidAmount / amount!).clamp(0, 1).toDouble(),
                        minHeight: 4,
                        color: context.success,
                        backgroundColor: context.colors.surfaceContainerHighest,
                      ),
                    ),
                  ],
                  if (support.isNotEmpty) ...[const SizedBox(height: 4), Text(support, style: secondary)],
                  // The payment SMS that changed this bill, so an automatic change can be checked.
                  if (b.paymentDate != null && b.paymentThreadId != null)
                    _InlineLink(
                      text: 'Payment found ${Fmt.date(Fmt.of(b.paymentDate!))}',
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => ChatScreen(threadId: b.paymentThreadId!, messageId: b.paymentSmsId),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            // 3. When, and the action. Wraps below at large text sizes instead of squeezing.
            SizedBox(
              width: double.infinity,
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 12,
                runSpacing: 8,
                children: [
                  ExcludeSemantics(
                    child: auto != null
                        ? _Pill(
                            text: 'Auto-pay on ${_autoDay(auto)}',
                            color: context.colors.primary,
                            icon: AppIcons.restore,
                          )
                        : autoSet
                        ? _Pill(text: 'Auto-pay · $status', color: context.colors.primary, icon: AppIcons.restore)
                        : urgent
                        ? _Pill(text: status, color: accent)
                        : Text(
                            status,
                            style: context.text.labelLarge?.copyWith(
                              color: b.daysUntil <= 3 ? context.warning : context.textSecondary,
                            ),
                          ),
                  ),
                  // Auto-pay bills need no tap; "Mark paid" stays in the details sheet.
                  if (auto == null && !autoSet) markPaid,
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// "Today", "Tomorrow" or "Mon, 15 Dec" for an auto-debit's day.
String _autoDay(Map<String, Object?> a) {
  final d = DateTime.utc(1970).add(Duration(days: (a['dateEpochDay'] as num).toInt()));
  final now = DateTime.now();
  final diff = d.difference(DateTime.utc(now.year, now.month, now.day)).inDays;
  return diff == 0
      ? 'today'
      : diff == 1
      ? 'tomorrow'
      : DateFormat('EEE, d MMM').format(d);
}

/// The announced auto-debit that pays [b]: same amount (within 1%) and a date within 5 days of
/// the due date. Matching on the card's digits alone would be wrong: a charge *on* a card
/// ("Netflix to be debited from card 1234") is spending, not the card's bill.
Map<String, Object?>? autoDebitFor(Bill b, List<Map<String, Object?>> autos) {
  final targets = [b.remaining, b.totalDue, b.minDue].whereType<double>().where((v) => v > 0);
  if (targets.isEmpty || b.isPaid) return null;
  for (final a in autos) {
    if (a['currency'] != 'INR') continue;
    final amt = (a['amount'] as num).toDouble();
    final day = (a['dateEpochDay'] as num).toInt();
    if ((day - b.dueEpochDay).abs() > 5) continue;
    if (targets.any((t) => (t - amt).abs() <= (t * 0.01).clamp(1, double.infinity))) return a;
  }
  return null;
}

/// Small tinted label with text (never colour alone).
class _Pill extends StatelessWidget {
  const _Pill({required this.text, required this.color, this.icon});
  final String text;
  final Color color;
  final String? icon;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
    decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(20)),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (icon != null) ...[HeroIcon(icon!, size: 14, color: color), const SizedBox(width: 5)],
        Flexible(
          child: Text(
            text,
            style: context.text.labelMedium?.copyWith(color: color, fontWeight: FontWeight.w700),
          ),
        ),
      ],
    ),
  );
}

/// A small tappable line with a chevron ("Payment found 12 Dec ›").
class _InlineLink extends StatelessWidget {
  const _InlineLink({required this.text, required this.onTap});
  final String text;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: text,
    excludeSemantics: true,
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 40),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            HeroIcon(AppIcons.check, size: 14, color: context.success),
            const SizedBox(width: 6),
            Text(text, style: context.text.labelMedium?.copyWith(color: context.colors.primary)),
            HeroIcon(AppIcons.chevronRight, size: 14, color: context.colors.primary),
          ],
        ),
      ),
    ),
  );
}

/// Opens a bill's details sheet.
void showBillDetails(BuildContext context, Bill bill, {VoidCallback? onMarkPaid}) {
  HapticFeedback.selectionClick();
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (_) => _BillDetails(
      bill: bill,
      onMarkPaid:
          onMarkPaid ??
          () async {
            if (!await confirmMarkPaid(context, bill) || !context.mounted) return;
            showPaidToast(context, bill);
            Engine.call('billMarkPaid', {'id': bill.id});
          },
    ),
  );
}

/// Compact "Mark paid": less side padding and a 40 dp body (the touch area stays 48 dp).
final _compact = FilledButton.styleFrom(
  padding: const EdgeInsets.symmetric(horizontal: 16),
  minimumSize: const Size(0, 40),
  visualDensity: VisualDensity.compact,
);

/// Asks before marking a bill paid, naming the bill and amount so the right one is confirmed.
Future<bool> confirmMarkPaid(BuildContext context, Bill b) {
  final amount = b.remaining ?? b.amount;
  final what = [
    [b.kindLabel, if (b.last4 != null) '••${b.last4}'].join(' '),
    if (amount != null) Fmt.rupees(amount),
    'due ${Fmt.date(b.dueDate)}',
  ].join(' · ');
  return confirmSheet(
    context,
    title: 'Mark ${b.displayName} paid?',
    body: '$what\nIt moves to Paid and its reminders stop.',
    confirm: 'Mark paid',
  );
}

/// "Biller marked paid" with Undo, so an accidental tap is one tap to reverse.
void showPaidToast(BuildContext context, Bill bill) => showToast(
  context,
  '${bill.displayName} marked paid',
  subtitle: 'Moved to Paid',
  action: 'Undo',
  onAction: () => Engine.call('billMarkUnpaid', {'id': bill.id}),
);

/// Auto-debits coming up (UPI Autopay, card e-mandates, NACH). They need no action, only enough
/// money, so each row leads with its date and warns when the account's last reported balance
/// (or card limit) won't cover it.
class _AutoPaySection extends StatelessWidget {
  const _AutoPaySection({required this.items, required this.balances});
  final List<Map<String, Object?>> items;
  final List<Map<String, Object?>> balances;

  /// The last balance (or available limit for a card) the same bank reported for the same
  /// account within 3 days; null when unsure, so it never guesses.
  double? _available(Map<String, Object?> a) {
    final acct = (a['account'] as String?)?.replaceAll(RegExp(r'\D'), '');
    if (acct == null || acct.isEmpty) return null;
    final cutoff = DateTime.now().subtract(const Duration(days: 3)).millisecondsSinceEpoch;
    for (final b in balances) {
      final other = (b['account'] as String?)?.replaceAll(RegExp(r'\D'), '');
      if (b['bank'] != a['bank'] || other == null || other.isEmpty) continue;
      if (!(other.endsWith(acct) || acct.endsWith(other))) continue;
      if ((b['date'] as int) < cutoff) continue;
      final card = a['isCard'] == true;
      final v = (card ? (b['availableLimit'] ?? b['balance']) : (b['balance'] ?? b['availableLimit'])) as num?;
      return v?.toDouble();
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final inr = items
        .where((a) => a['currency'] == 'INR')
        .fold<double>(0, (s, a) => s + (a['amount'] as num).toDouble());
    // Other currencies can't be added to the rupee total: shown beside it instead.
    final foreign = [
      for (final a in items.where((a) => a['currency'] != 'INR'))
        Fmt.money((a['amount'] as num).toDouble(), a['currency'] as String),
    ];
    final today = DateTime.now();
    final secondary = context.text.bodySmall?.copyWith(color: context.textSecondary);
    final tabular = const [FontFeature.tabularFigures()];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionLabel(
          'Auto-pay · next 7 days',
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 0),
          trailing: Text(
            [if (inr > 0) Fmt.rupeesWhole(inr), ...foreign].join(' + '),
            style: context.text.labelLarge?.copyWith(color: context.textSecondary, fontFeatures: tabular),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 2, 16, 8),
          child: Text('Debited automatically. Keep enough balance or limit.', style: secondary),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(AppDesign.screenH, 0, AppDesign.screenH, 4),
          child: AppCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                for (final (i, a) in items.indexed) ...[
                  if (i > 0) Divider(height: 1, indent: 68, color: context.border),
                  _AutoPayRow(a: a, today: today, available: _available(a)),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _AutoPayRow extends StatelessWidget {
  const _AutoPayRow({required this.a, required this.today, required this.available});
  final Map<String, Object?> a;
  final DateTime today;
  final double? available;

  @override
  Widget build(BuildContext context) {
    final d = DateTime.utc(1970).add(Duration(days: (a['dateEpochDay'] as num).toInt()));
    final diff = d.difference(DateTime.utc(today.year, today.month, today.day)).inDays;
    final soon = diff <= 1;
    final amount = (a['amount'] as num).toDouble();
    final currency = a['currency'] as String? ?? 'INR';
    final short = currency == 'INR' && available != null && available! < amount ? amount - available! : null;
    final name = a['merchant'] as String? ?? 'Auto-pay';
    final named = AppScope.read(context).accountName(a['bank'] as String?, a['account'] as String?);
    final acct = a['account'] == null ? null : named ?? '${a['isCard'] == true ? 'Card' : 'A/c'} ••${a['account']}';
    final when = diff == 0
        ? 'Today'
        : diff == 1
        ? 'Tomorrow'
        : DateFormat('EEE').format(d);
    final secondary = context.text.bodySmall?.copyWith(color: context.textSecondary);

    return Semantics(
      button: true,
      label: [
        '$name, ${Fmt.money(amount, currency)}, ${diff == 0
            ? 'today'
            : diff == 1
            ? 'tomorrow'
            : DateFormat('EEEE d MMMM').format(d)}',
        ?acct,
        if (short != null) 'balance ${Fmt.rupeesWhole(available!)}, ${Fmt.rupeesWhole(short)} short',
      ].join(', '),
      excludeSemantics: true,
      child: InkWell(
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => ChatScreen(threadId: a['threadId'] as int, messageId: a['smsId'] as int),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
          child: Row(
            children: [
              // Date tile: sets scheduled debits apart from the paid history's icons.
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: soon ? context.colors.primaryContainer : context.colors.surfaceContainerHigh,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      '${d.day}',
                      style: context.text.titleSmall?.copyWith(
                        height: 1.1,
                        fontWeight: FontWeight.w700,
                        color: soon ? context.colors.onPrimaryContainer : null,
                      ),
                    ),
                    Text(
                      DateFormat('MMM').format(d).toUpperCase(),
                      style: context.text.labelSmall?.copyWith(
                        height: 1.1,
                        fontSize: 9,
                        letterSpacing: 0.6,
                        color: soon ? context.colors.onPrimaryContainer : context.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            name,
                            style: context.text.bodyLarge?.copyWith(fontWeight: FontWeight.w600),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (soon) ...[
                          const SizedBox(width: 8),
                          _Pill(text: when, color: diff == 0 ? context.warning : context.colors.primary),
                        ],
                      ],
                    ),
                    Text(
                      [if (!soon) when, ?acct].join(' · '),
                      style: secondary,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    // Only when the bank's own last balance for this account is lower.
                    if (short != null)
                      Text(
                        'Balance ${Fmt.rupeesWhole(available!)} · ${Fmt.rupeesWhole(short)} short',
                        style: context.text.labelMedium?.copyWith(color: context.warning, fontWeight: FontWeight.w600),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Text(
                Fmt.money(amount, currency),
                style: context.text.titleSmall?.copyWith(
                  fontWeight: FontWeight.w600,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              const SizedBox(width: 2),
              HeroIcon(AppIcons.chevronRight, size: 16, color: context.textTertiary),
            ],
          ),
        ),
      ),
    );
  }
}

/// Icon for a kind of bill, so a card, a loan and a policy look different at a glance.
String billIcon(Bill b) => switch (b.kind) {
  'CREDIT_CARD' => AppIcons.card,
  'LOAN' => AppIcons.banknotes,
  'INSURANCE' => AppIcons.shield,
  'ELECTRICITY' => AppIcons.bolt,
  'MOBILE' => AppIcons.phone,
  'BROADBAND' => AppIcons.wifi,
  _ => AppIcons.calendarDays,
};

enum _PaidView { month, card }

/// Paid bills as history: compact rows grouped by the month paid or by card / account, each
/// group with what was paid. Unpaid bills stay as full cards because they need action.
class _PaidHistory extends StatefulWidget {
  const _PaidHistory({required this.paid});
  final List<Bill> paid;

  /// What was paid: the recorded payments, else the bill amount (marked paid by hand).
  static double? amountOf(Bill b) => b.paidAmount > 0 ? b.paidAmount : b.totalDue;

  @override
  State<_PaidHistory> createState() => _PaidHistoryState();
}

class _PaidHistoryState extends State<_PaidHistory> {
  @override
  Widget build(BuildContext context) {
    // Remembered in settings, so the list opens the way it was left, even after a restart.
    final m = AppScope.of(context);
    final view = m.paidView == 'CARD' ? _PaidView.card : _PaidView.month;
    final now = DateTime.now();
    // Bills arrive newest payment first, so groups come out in that order too.
    final groups = <String, List<Bill>>{};
    for (final b in widget.paid) {
      final String key;
      if (view == _PaidView.month) {
        final d = Fmt.of(b.paidAt ?? 0);
        key = DateFormat(d.year == now.year ? 'MMMM' : 'MMMM yyyy').format(d);
      } else {
        key = b.title;
      }
      groups.putIfAbsent(key, () => []).add(b);
    }
    final secondary = context.text.labelLarge?.copyWith(color: context.textSecondary);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(AppDesign.screenH, 0, AppDesign.screenH, 4),
          child: SegmentedButton<_PaidView>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(value: _PaidView.month, label: Text('By month')),
              ButtonSegment(value: _PaidView.card, label: Text('By card')),
            ],
            selected: {view},
            onSelectionChanged: (s) {
              HapticFeedback.selectionClick();
              m.set('paidView', s.first == _PaidView.card ? 'CARD' : 'MONTH');
            },
          ),
        ),
        AnimatedSwitcher(
          duration: Motion.pick(context, Motion.fast),
          child: Column(
            key: ValueKey(view),
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final entry in groups.entries) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(AppDesign.screenH + 4, 12, AppDesign.screenH + 4, 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(entry.key, style: secondary, maxLines: 1, overflow: TextOverflow.ellipsis),
                      ),
                      const SizedBox(width: 12),
                      Text(
                        Fmt.rupeesWhole(entry.value.fold<double>(0, (sum, b) => sum + (_PaidHistory.amountOf(b) ?? 0))),
                        style: secondary?.copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(AppDesign.screenH, 0, AppDesign.screenH, 12),
                  child: AppCard(
                    padding: EdgeInsets.zero,
                    child: Column(
                      children: [
                        for (final (i, b) in entry.value.indexed) ...[
                          if (i > 0) Divider(height: 1, indent: 64, color: context.border),
                          _PaidRow(bill: b),
                        ],
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _PaidRow extends StatelessWidget {
  const _PaidRow({required this.bill});
  final Bill bill;

  @override
  Widget build(BuildContext context) {
    final b = bill;
    final amount = _PaidHistory.amountOf(b);
    // "Card: 1234, Paid on: 05 Dec 26"
    final meta = [
      if (b.last4 != null) '${b.accountLabel}: ${b.last4}',
      if (b.paidAt != null) 'Paid on: ${DateFormat('dd MMM yy').format(Fmt.of(b.paidAt!))}',
    ].join(', ');
    final strong = context.text.bodyLarge?.copyWith(fontWeight: FontWeight.w500);
    return InkWell(
      onTap: () => showBillDetails(context, b),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        child: Row(
          children: [
            // Neutral tile; the small green check is the only colour, meaning "done".
            SizedBox(
              width: 38,
              height: 38,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: context.colors.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    alignment: Alignment.center,
                    child: HeroIcon(billIcon(b), size: 18, color: context.textSecondary),
                  ),
                  Positioned(
                    right: -2,
                    bottom: -2,
                    child: Container(
                      width: 16,
                      height: 16,
                      decoration: BoxDecoration(
                        color: context.success,
                        shape: BoxShape.circle,
                        border: Border.all(color: context.card, width: 2),
                      ),
                      alignment: Alignment.center,
                      child: HeroIcon(AppIcons.check, size: 9, color: context.onSuccess),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(b.displayName, style: strong, maxLines: 1, overflow: TextOverflow.ellipsis),
                  if (meta.isNotEmpty)
                    Text(meta, style: context.text.bodySmall?.copyWith(color: context.textSecondary), maxLines: 1),
                ],
              ),
            ),
            if (amount != null) ...[
              const SizedBox(width: 12),
              Text(
                Fmt.rupeesWhole(amount),
                style: strong?.copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// A bill's details: amount, due date and account, the SMS it came from (with a way to open it
/// in its chat), then the actions. Shown when a bill card is tapped.
class _BillDetails extends StatelessWidget {
  const _BillDetails({required this.bill, required this.onMarkPaid});
  final Bill bill;
  final VoidCallback onMarkPaid;

  @override
  Widget build(BuildContext context) {
    final b = bill;
    final facts = [
      b.isPaid && b.paidAt != null ? 'Paid ${Fmt.date(Fmt.of(b.paidAt!))}' : 'Due ${Fmt.date(b.dueDate)}',
      if (b.accountRef != null) b.accountRef!,
      if (b.repeat != BillRepeat.NONE) b.repeat.label,
    ].join(' · ');
    void act(VoidCallback f) {
      Navigator.pop(context);
      f();
    }

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.85),
        child: SingleChildScrollView(
          padding: const EdgeInsets.only(bottom: 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 0, 24, 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(b.title, style: context.text.titleLarge),
                    const SizedBox(height: 4),
                    Text(
                      b.amountText,
                      style: context.text.titleMedium?.copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
                    ),
                    if (b.amountFromEarlier)
                      Text(
                        'This message has no amount; showing the last one for this account.',
                        style: context.text.bodySmall?.copyWith(color: context.textSecondary),
                      ),
                    const SizedBox(height: 4),
                    Text(facts, style: context.text.bodyMedium?.copyWith(color: context.textSecondary)),
                    if (b.smsBody != null) ...[
                      const SizedBox(height: 16),
                      Text('Original message', style: context.text.labelLarge?.copyWith(color: context.textSecondary)),
                      const SizedBox(height: 8),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: context.colors.surfaceContainerHigh,
                          borderRadius: BorderRadius.circular(AppDesign.buttonRadius),
                        ),
                        child: SelectableText(b.smsBody!, style: context.text.bodyMedium),
                      ),
                      if (b.threadId != null)
                        Align(
                          alignment: Alignment.centerRight,
                          child: TextButton.icon(
                            icon: HeroIcon(AppIcons.chats, size: 18, color: context.colors.primary),
                            label: const Text('Open in chat'),
                            onPressed: () => act(
                              () => Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => ChatScreen(threadId: b.threadId!, messageId: b.smsId),
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ],
                ),
              ),
              const Divider(height: 24),
              if (!b.isPaid) ...[
                _tile(context, 'Mark as paid', AppIcons.check, () => act(onMarkPaid)),
                _tile(
                  context,
                  'Snooze',
                  AppIcons.clock,
                  () => act(() {
                    Engine.call('billSnooze', {'id': b.id});
                    showToast(context, 'Snoozed');
                  }),
                ),
              ] else
                _tile(
                  context,
                  'Mark as unpaid',
                  AppIcons.restore,
                  () => act(() => Engine.call('billMarkUnpaid', {'id': b.id})),
                ),
              _tile(context, 'Edit', AppIcons.compose, () => act(() => showBillEditor(context, bill: b))),
              _tile(
                context,
                accountSettingsLabel(b.kind),
                AppIcons.settings,
                () => act(() => showAccountEditorFor(context, b)),
              ),
              _tile(
                context,
                'Delete',
                AppIcons.trash,
                () => act(() async {
                  final ok = await confirmSheet(
                    context,
                    title: 'Delete ${b.displayName}?',
                    body: 'Its reminders stop. Your messages are not affected.',
                    confirm: 'Delete',
                    danger: true,
                  );
                  if (ok) deleteBillAnimated(b.id);
                }),
                danger: true,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _tile(BuildContext context, String label, String icon, VoidCallback onTap, {bool danger = false}) => ListTile(
    contentPadding: const EdgeInsets.symmetric(horizontal: 24),
    leading: HeroIcon(icon, color: danger ? context.danger : context.textSecondary),
    title: Text(label, style: TextStyle(color: danger ? context.danger : null)),
    onTap: onTap,
  );
}

/// Add or edit a bill in a bottom sheet; Save sits bottom-right.
Future<void> showBillEditor(BuildContext context, {Bill? bill}) {
  return showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    builder: (_) => _BillEditor(bill: bill),
  );
}

class _BillEditor extends StatefulWidget {
  const _BillEditor({this.bill});
  final Bill? bill;

  @override
  State<_BillEditor> createState() => _BillEditorState();
}

class _BillEditorState extends State<_BillEditor> {
  late final _name = TextEditingController(text: widget.bill?.biller ?? '');
  late final _amount = TextEditingController(text: _num(widget.bill?.totalDue));
  late final _min = TextEditingController(text: _num(widget.bill?.minDue));
  late DateTime _due = widget.bill?.dueDate ?? DateTime.now().add(const Duration(days: 7));
  late BillRepeat _repeat = widget.bill?.repeat ?? BillRepeat.MONTHLY;

  static String _num(double? v) => v == null ? '' : (v == v.roundToDouble() ? v.toInt().toString() : v.toString());

  /// Digits, commas and one decimal point with up to 2 places.
  static final _amountFormat = [FilteringTextInputFormatter.allow(RegExp(r'^[\d,]*\.?\d{0,2}'))];

  /// Empty is fine (no amount); anything else must be a number.
  static bool _numberOk(String t) => t.trim().isEmpty || double.tryParse(t.replaceAll(',', '').trim()) != null;

  bool get _valid => _name.text.trim().isNotEmpty && _numberOk(_amount.text) && _numberOk(_min.text);

  @override
  void dispose() {
    _name.dispose();
    _amount.dispose();
    _min.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final d = await showDatePicker(
      context: context,
      initialDate: _due,
      firstDate: DateTime.now().subtract(const Duration(days: 365)),
      lastDate: DateTime.now().add(const Duration(days: 365 * 3)),
    );
    if (d != null) setState(() => _due = d);
  }

  Future<void> _save() async {
    final epochDay = DateTime.utc(_due.year, _due.month, _due.day).difference(DateTime.utc(1970)).inDays;
    await Engine.call('billSave', {
      'bill': {
        'id': widget.bill?.id ?? 0,
        'biller': _name.text.trim(),
        'totalDue': double.tryParse(_amount.text.replaceAll(',', '').trim()),
        'minDue': double.tryParse(_min.text.replaceAll(',', '').trim()),
        'dueEpochDay': epochDay,
        'repeat': _repeat.name,
      },
    });
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(widget.bill == null ? 'Add bill' : 'Edit bill', style: context.text.titleLarge),
              const SizedBox(height: 16),
              TextField(
                controller: _name,
                autofocus: widget.bill == null,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(labelText: 'Name (e.g. Rent, LIC premium)'),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _amount,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      inputFormatters: _amountFormat,
                      onChanged: (_) => setState(() {}),
                      decoration: InputDecoration(
                        labelText: 'Amount (₹)',
                        errorText: _numberOk(_amount.text) ? null : 'Enter a number',
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      controller: _min,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      inputFormatters: _amountFormat,
                      onChanged: (_) => setState(() {}),
                      decoration: InputDecoration(
                        labelText: 'Minimum due (₹)',
                        errorText: _numberOk(_min.text) ? null : 'Enter a number',
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              AppCard(
                radius: AppDesign.buttonRadius,
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                onTap: _pickDate,
                child: Row(
                  children: [
                    HeroIcon(AppIcons.calendar, size: 20, color: context.textSecondary),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text('Due date', style: context.text.bodyMedium?.copyWith(color: context.textSecondary)),
                    ),
                    Text(Fmt.fullDate(_due), style: context.text.titleSmall),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              Text('Repeat', style: context.text.labelLarge?.copyWith(color: context.textSecondary)),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final r in BillRepeat.values)
                    ChoiceChip(
                      label: Text(r.label),
                      selected: _repeat == r,
                      onSelected: (_) {
                        HapticFeedback.selectionClick();
                        setState(() => _repeat = r);
                      },
                    ),
                ],
              ),
              const SizedBox(height: 24),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton(onPressed: _valid ? _save : null, child: const Text('Save')),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
