import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_model.dart';
import '../engine.dart';
import '../theme/design.dart';
import '../theme/icons.dart';
import '../widgets/common.dart';
import 'chat.dart';

/// A transaction read from an SMS (see TransactionParser on the Android side).
class Txn {
  Txn(Map<String, Object?> m)
    : id = m['id'] as int,
      threadId = m['threadId'] as int,
      date = m['date'] as int,
      bank = m['bank'] as String? ?? '',
      amount = (m['amount'] as num).toDouble(),
      currency = m['currency'] as String? ?? 'INR',
      kind = m['kind'] as String? ?? 'DEBIT',
      status = m['status'] as String? ?? 'SUCCESS',
      rail = m['rail'] as String?,
      merchant = m['merchant'] as String?,
      vpa = m['vpa'] as String?,
      utr = m['utr'] as String?,
      account = m['account'] as String?,
      isCard = m['isCard'] == true,
      balance = (m['balance'] as num?)?.toDouble();

  final int id, threadId, date;
  final String bank, currency, kind, status;
  final String? rail, merchant, vpa, utr, account;
  final double amount;
  final double? balance;
  final bool isCard;

  bool get failed => status == 'FAILED';
  bool get moneyIn => kind == 'CREDIT' || kind == 'REFUND';

  String get railLabel => switch (rail) {
    'UPI' => 'UPI',
    'CARD' => 'Card',
    'BANK_TRANSFER' => 'Bank transfer',
    'ATM' => 'ATM',
    'WALLET' => 'Wallet',
    _ => '',
  };

  String get accountLabel => account == null ? bank : '$bank ••$account';
}

/// "Chats" or "Transactions" inside the Transactions chip, plus balance cards.
class MoneyHeader extends StatelessWidget {
  const MoneyHeader({super.key, required this.balances, required this.list, required this.onView});
  final List<Map<String, Object?>> balances;
  final bool list;
  final ValueChanged<bool> onView;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (balances.isNotEmpty)
          SizedBox(
            height: MediaQuery.textScalerOf(context).scale(96).clamp(96.0, 150.0),
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(AppDesign.screenH, 4, AppDesign.screenH, 8),
              itemCount: balances.length,
              separatorBuilder: (_, _) => const SizedBox(width: 10),
              itemBuilder: (context, i) => _BalanceCard(balances[i]),
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(AppDesign.screenH, 0, AppDesign.screenH, 4),
          child: SegmentedButton<bool>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(value: false, label: Text('Chats')),
              ButtonSegment(value: true, label: Text('Transactions')),
            ],
            selected: {list},
            onSelectionChanged: (s) {
              HapticFeedback.selectionClick();
              onView(s.first);
            },
          ),
        ),
      ],
    );
  }
}

/// Latest balance (bank account) or available limit (card), as the bank last reported it.
class _BalanceCard extends StatelessWidget {
  const _BalanceCard(this.b);
  final Map<String, Object?> b;

  @override
  Widget build(BuildContext context) {
    final card = b['isCard'] == true;
    final limit = (b['availableLimit'] as num?)?.toDouble();
    final balance = (b['balance'] as num?)?.toDouble();
    final value = card ? (limit ?? balance) : (balance ?? limit);
    final account = b['account'] as String?;
    return SizedBox(
      width: 172,
      child: AppCard(
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => ChatScreen(threadId: b['threadId'] as int, messageId: b['smsId'] as int),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              AppScope.read(context).accountName(b['bank'] as String?, account) ??
                  '${b['bank']}${account == null ? '' : ' ••$account'}',
              style: context.text.labelMedium?.copyWith(color: context.textSecondary),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 2),
            Text(
              value == null ? '—' : Fmt.rupeesWhole(value),
              style: context.text.titleMedium?.copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
              maxLines: 1,
            ),
            Text(
              '${card ? 'Available limit' : 'Balance'} · ${Fmt.date(Fmt.of(b['date'] as int))}',
              style: context.text.bodySmall?.copyWith(color: context.textSecondary),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
  }
}

/// Every transaction in date order (newest first), loaded a page at a time.
class TransactionList extends StatefulWidget {
  const TransactionList({super.key});

  @override
  State<TransactionList> createState() => _TransactionListState();
}

class _TransactionListState extends State<TransactionList> {
  final List<Txn> _items = [];
  int? _next;
  bool _loading = false;
  bool _done = false;
  int _version = -1;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final v = AppScope.of(context).smsVersion;
    if (v != _version) {
      _version = v;
      _load(reset: true);
    }
  }

  Future<void> _load({bool reset = false}) async {
    if (_loading) return;
    setState(() => _loading = true);
    try {
      final r = await Engine.map('transactions', {'before': reset ? null : _next});
      final items = ((r?['items'] as List?) ?? const []).map((e) => Txn(Map<String, Object?>.from(e as Map))).toList();
      if (!mounted) return;
      setState(() {
        if (reset) _items.clear();
        _items.addAll(items);
        _next = r?['next'] as int?;
        _done = _next == null || items.isEmpty;
      });
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_items.isEmpty) {
      return _loading
          ? const Padding(padding: EdgeInsets.only(top: 12), child: DelayedProgress())
          : Padding(
              padding: const EdgeInsets.only(top: 40),
              child: EmptyState(icon: AppIcons.debit, title: 'No transactions yet'),
            );
    }
    final rows = <Widget>[
      Align(
        alignment: Alignment.centerRight,
        child: Padding(
          padding: const EdgeInsets.only(right: 8),
          child: TextButton.icon(
            onPressed: () => exportTransactions(context),
            icon: HeroIcon(AppIcons.share, size: 18, color: context.colors.primary),
            label: const Text('Export CSV'),
          ),
        ),
      ),
    ];
    String? day;
    for (final t in _items) {
      final d = Fmt.dayHeader(t.date);
      if (d != day) {
        day = d;
        rows.add(SectionLabel(d, padding: const EdgeInsets.fromLTRB(20, 16, 20, 6)));
      }
      rows.add(_TxnRow(t));
    }
    if (!_done) {
      rows.add(
        Padding(
          padding: const EdgeInsets.all(16),
          child: Center(
            child: _loading
                ? const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2))
                : OutlinedButton(onPressed: _load, child: const Text('Show older')),
          ),
        ),
      );
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: rows);
  }
}

/// Asks for a period, builds a CSV on the phone and opens the share sheet.
Future<void> exportTransactions(BuildContext context) async {
  final now = DateTime.now();
  final v = await pickSheet<int>(
    context,
    title: 'Export transactions',
    selected: -1,
    options: [
      (DateTime(now.year, now.month).millisecondsSinceEpoch, 'This month'),
      (DateTime(now.year, now.month - 2).millisecondsSinceEpoch, 'Last 3 months'),
      (DateTime(now.year - 1, now.month, now.day).millisecondsSinceEpoch, 'Last 12 months'),
      (0, 'Everything'),
    ],
  );
  if (v == null || !context.mounted) return;
  showToast(context, 'Preparing CSV…');
  final rows = await Engine.call<int>('exportTransactions', {'since': v}) ?? 0;
  if (rows == 0 && context.mounted) showToast(context, 'No transactions in that period');
}

class _TxnRow extends StatelessWidget {
  const _TxnRow(this.t);
  final Txn t;

  @override
  Widget build(BuildContext context) {
    final color = t.failed
        ? context.danger
        : t.moneyIn
        ? context.success
        : context.textSecondary;
    final sign = t.failed ? '' : (t.moneyIn ? '+' : '−');
    final meta = [
      if (t.failed) 'Failed',
      if (t.kind == 'REFUND') t.status == 'PENDING' ? 'Refund on the way' : 'Refund',
      if (t.railLabel.isNotEmpty) t.railLabel,
      t.accountLabel,
      Fmt.time(t.date),
    ].join(' · ');
    return InkWell(
      onTap: () => Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => ChatScreen(threadId: t.threadId, messageId: t.id),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(AppDesign.screenH, 10, AppDesign.screenH, 10),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(color: color.withValues(alpha: 0.12), shape: BoxShape.circle),
              alignment: Alignment.center,
              child: HeroIcon(
                t.failed ? AppIcons.close : (t.moneyIn ? AppIcons.credit : AppIcons.debit),
                size: 18,
                color: color,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    t.merchant ?? t.vpa ?? t.bank,
                    style: context.text.bodyLarge?.copyWith(fontWeight: FontWeight.w500),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    meta,
                    style: context.text.bodySmall?.copyWith(color: context.textSecondary),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Text(
              '$sign${Fmt.money(t.amount, t.currency)}',
              style: context.text.bodyLarge?.copyWith(
                fontWeight: FontWeight.w500,
                color: t.failed ? context.textSecondary : (t.moneyIn ? context.success : null),
                decoration: t.failed ? TextDecoration.lineThrough : null,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
