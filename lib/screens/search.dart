import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_model.dart';
import '../engine.dart';
import '../theme/design.dart';
import '../theme/icons.dart';
import '../theme/motion.dart';
import '../widgets/common.dart';
import 'bills.dart';
import 'chat.dart';
import 'chips.dart';
import '../widgets/expressive.dart';

/// Search (SPEC §12): messages, contacts, senders, bills and amounts, with filters at the bottom.
class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key});

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

enum _DateFilter { any, d7, d30, m6, custom }

/// The "All" / "Both" choice in a filter sheet (null is reserved for "dismissed").
const _all = '__all__';

class _SearchScreenState extends State<SearchScreen> {
  final _q = TextEditingController();
  Timer? _debounce;
  Map<String, Object?>? _results;
  bool _loading = false;
  int _seq = 0;

  Category? _category;
  _DateFilter _date = _DateFilter.any;
  DateTimeRange? _range;
  int? _subId;
  String? _direction;
  String? _rail;
  List<Sim> _sims = const [];

  bool get _hasFilters =>
      _category != null || _date != _DateFilter.any || _subId != null || _direction != null || _rail != null;

  @override
  void initState() {
    super.initState();
    Engine.list('sims')
        .then((s) {
          if (mounted) setState(() => _sims = s.map(Sim.new).toList());
        })
        .catchError((_) {});
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _q.dispose();
    super.dispose();
  }

  void _changed() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 250), _run);
    setState(() {});
  }

  Future<void> _run() async {
    final text = _q.text.trim();
    if (text.length < 2 && !_hasFilters) {
      setState(() => _results = null);
      return;
    }
    final seq = ++_seq;
    setState(() => _loading = true);
    final now = DateTime.now();
    int? from;
    int? fromDay, toDay;
    switch (_date) {
      case _DateFilter.d7:
        from = now.subtract(const Duration(days: 7)).millisecondsSinceEpoch;
      case _DateFilter.d30:
        from = now.subtract(const Duration(days: 30)).millisecondsSinceEpoch;
      case _DateFilter.m6:
        from = DateTime(now.year, now.month - 6, now.day).millisecondsSinceEpoch;
      case _DateFilter.custom:
        if (_range != null) {
          int day(DateTime d) => DateTime.utc(d.year, d.month, d.day).difference(DateTime.utc(1970)).inDays;
          fromDay = day(_range!.start);
          toDay = day(_range!.end);
        }
      case _DateFilter.any:
    }
    try {
      final r = await Engine.map('search', {
        'text': text,
        'category': _category?.name,
        'subId': _subId,
        'direction': _direction,
        'rail': _rail,
        'from': from,
        'fromDay': fromDay,
        'toDay': toDay,
      });
      if (mounted && seq == _seq) setState(() => _results = r);
    } finally {
      if (mounted && seq == _seq) setState(() => _loading = false);
    }
  }

  void _remember() {
    final t = _q.text.trim();
    if (t.length >= 2) Engine.call('addRecentSearch', {'q': t});
  }

  void _openMessage(Map<String, Object?> m) {
    _remember();
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ChatScreen(
          threadId: m['threadId'] as int,
          messageId: m['id'] as int,
          find: _q.text.trim().length >= 2 ? _q.text.trim() : null,
        ),
      ),
    );
  }

  Future<void> _pickCategory() async {
    // "All" has its own value: null from the sheet means it was dismissed, which changes nothing.
    final v = await pickSheet<Object>(
      context,
      title: 'Category',
      selected: _category ?? _all,
      options: [(_all, 'All (except spam)'), for (final c in Category.values) (c, c.label)],
    );
    if (v == null || !mounted) return;
    setState(() => _category = v == _all ? null : v as Category);
    _run();
  }

  Future<void> _pickDate() async {
    final v = await pickSheet<_DateFilter>(
      context,
      title: 'Date',
      selected: _date,
      options: const [
        (_DateFilter.any, 'Any time'),
        (_DateFilter.d7, 'Last 7 days'),
        (_DateFilter.d30, 'Last 30 days'),
        (_DateFilter.m6, 'Last 6 months'),
        (_DateFilter.custom, 'Custom range…'),
      ],
    );
    if (v == null || !mounted) return;
    if (v == _DateFilter.custom) {
      final r = await showDateRangePicker(
        context: context,
        firstDate: DateTime(2010),
        lastDate: DateTime.now(),
        initialDateRange: _range,
      );
      if (r == null) return;
      _range = r;
    }
    setState(() => _date = v);
    _run();
  }

  Future<void> _pickSim() async {
    final v = await pickSheet<Object>(
      context,
      title: 'SIM',
      selected: _subId ?? _all,
      options: [(_all, 'Both SIMs'), for (final s in _sims) (s.subId, s.fullName)],
    );
    if (v == null || !mounted) return;
    setState(() => _subId = v == _all ? null : v as int);
    _run();
  }

  Future<void> _pickDirection() async {
    final v = await pickSheet<Object>(
      context,
      title: 'Transaction type',
      selected: _direction ?? _all,
      options: const [
        (_all, 'Any'),
        ('DEBIT', 'Debit (money out)'),
        ('CREDIT', 'Credit (money in)'),
        ('REFUND', 'Refund or reversal'),
        ('FAILED', 'Failed or declined'),
      ],
    );
    if (v == null || !mounted) return;
    setState(() => _direction = v == _all ? null : v as String);
    _run();
  }

  Future<void> _pickRail() async {
    final v = await pickSheet<Object>(
      context,
      title: 'Paid by',
      selected: _rail ?? _all,
      options: const [
        (_all, 'Any method'),
        ('UPI', 'UPI'),
        ('CARD', 'Card'),
        ('BANK_TRANSFER', 'Bank transfer (NEFT, IMPS, BBPS)'),
        ('ATM', 'ATM'),
        ('WALLET', 'Wallet'),
      ],
    );
    if (v == null || !mounted) return;
    setState(() => _rail = v == _all ? null : v as String);
    _run();
  }

  static const _typeLabels = {'DEBIT': 'Debit', 'CREDIT': 'Credit', 'REFUND': 'Refund', 'FAILED': 'Failed'};
  static const _railLabels = {
    'UPI': 'UPI',
    'CARD': 'Card',
    'BANK_TRANSFER': 'Bank transfer',
    'ATM': 'ATM',
    'WALLET': 'Wallet',
  };

  String get _dateLabel => switch (_date) {
    _DateFilter.any => 'Date',
    _DateFilter.d7 => 'Last 7 days',
    _DateFilter.d30 => 'Last 30 days',
    _DateFilter.m6 => 'Last 6 months',
    _DateFilter.custom => _range == null ? 'Custom' : '${Fmt.date(_range!.start)} – ${Fmt.date(_range!.end)}',
  };

  @override
  Widget build(BuildContext context) {
    final m = AppScope.of(context);
    final recent = ((m.settings['recentSearches'] as List?) ?? const []).cast<String>();
    final r = _results;
    final terms = _q.text.trim().split(RegExp(r'\s+'));
    return Scaffold(
      backgroundColor: context.groupedPage,
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(AppDesign.screenH, 8, AppDesign.screenH, 4),
              child: Hero(
                tag: 'search',
                child: Material(
                  color: context.colors.surfaceContainerHigh,
                  borderRadius: BorderRadius.circular(AppDesign.pillRadius),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 52),
                    child: Row(
                      children: [
                        IconButton(
                          tooltip: 'Back',
                          icon: HeroIcon(AppIcons.back),
                          onPressed: () => Navigator.maybePop(context),
                        ),
                        Expanded(
                          child: TextField(
                            controller: _q,
                            autofocus: true,
                            textInputAction: TextInputAction.search,
                            decoration: const InputDecoration(
                              hintText: 'Search messages, bills, amounts',
                              filled: false,
                              border: InputBorder.none,
                              enabledBorder: InputBorder.none,
                              focusedBorder: InputBorder.none,
                              contentPadding: EdgeInsets.zero,
                            ),
                            onChanged: (_) => _changed(),
                            onSubmitted: (_) => _remember(),
                          ),
                        ),
                        // Keep this search as an inbox chip.
                        if (_q.text.trim().length >= 2)
                          IconButton(
                            tooltip: 'Save as chip',
                            icon: HeroIcon(AppIcons.bookmark, size: 20),
                            onPressed: () => showCustomChipEditor(context, keyword: _q.text.trim()),
                          ),
                        if (_q.text.isNotEmpty)
                          IconButton(
                            tooltip: 'Clear',
                            icon: HeroIcon(AppIcons.close, size: 20),
                            onPressed: () {
                              _q.clear();
                              _changed();
                            },
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            AnimatedOpacity(
              opacity: _loading ? 1 : 0,
              duration: Motion.fast,
              child: const Padding(
                padding: EdgeInsets.symmetric(horizontal: AppDesign.screenH),
                child: WavyProgress(thickness: 3),
              ),
            ),
            Expanded(
              child: r == null
                  ? _Recent(
                      hint: _q.text.trim().length == 1 && !_hasFilters ? 'Type at least 2 characters to search' : null,
                      recent: recent,
                      onTap: (q) {
                        _q.text = q;
                        _q.selection = TextSelection.collapsed(offset: q.length);
                        _changed();
                      },
                    )
                  : _Results(results: r, terms: terms, onMessage: _openMessage, onRemember: _remember),
            ),
            // Filters sit at the bottom, in thumb reach.
            SafeArea(
              top: false,
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: AppDesign.screenH, vertical: 10),
                child: Row(
                  children: [
                    // First, so it never scrolls out of reach.
                    if (_hasFilters)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ActionChip(
                          avatar: HeroIcon(AppIcons.close, size: 16, color: context.textSecondary),
                          label: const Text('Clear'),
                          onPressed: () {
                            HapticFeedback.selectionClick();
                            setState(() {
                              _category = null;
                              _date = _DateFilter.any;
                              _subId = null;
                              _direction = null;
                              _rail = null;
                            });
                            _run();
                          },
                        ),
                      ),
                    _FilterChip(label: _category?.label ?? 'Category', active: _category != null, onTap: _pickCategory),
                    _FilterChip(label: _dateLabel, active: _date != _DateFilter.any, onTap: _pickDate),
                    _FilterChip(
                      label: _typeLabels[_direction] ?? 'Type',
                      active: _direction != null,
                      onTap: _pickDirection,
                    ),
                    _FilterChip(label: _railLabels[_rail] ?? 'Paid by', active: _rail != null, onTap: _pickRail),
                    if (_sims.length > 1)
                      _FilterChip(
                        label: _subId == null ? 'SIM' : _sims.firstWhere((s) => s.subId == _subId).shortName,
                        active: _subId != null,
                        onTap: _pickSim,
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _FilterChip extends StatelessWidget {
  const _FilterChip({required this.label, required this.active, required this.onTap});
  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(right: 8),
    child: FilterChip(
      label: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(label),
          const SizedBox(width: 4),
          HeroIcon(
            AppIcons.chevronDown,
            size: 14,
            color: active ? context.colors.onPrimaryContainer : context.textSecondary,
          ),
        ],
      ),
      selected: active,
      onSelected: (_) {
        HapticFeedback.selectionClick();
        onTap();
      },
    ),
  );
}

class _Recent extends StatelessWidget {
  const _Recent({required this.recent, required this.onTap, this.hint});
  final List<String> recent;
  final ValueChanged<String> onTap;
  final String? hint;

  @override
  Widget build(BuildContext context) {
    final h = hint;
    if (h != null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(AppDesign.screenH + 4, 16, AppDesign.screenH, 0),
            child: Text(h, style: context.text.bodyMedium?.copyWith(color: context.textSecondary)),
          ),
          Expanded(
            child: _Recent(recent: recent, onTap: onTap),
          ),
        ],
      );
    }
    if (recent.isEmpty) {
      return EmptyState(
        icon: AppIcons.search,
        title: 'Search messages',
        body: 'Search messages, contacts, senders, bills and amounts.\nTry "hdfc", "swiggy" or "₹1,499".',
      );
    }
    return ListView(
      children: [
        SectionLabel(
          'Recent searches',
          trailing: TextButton(onPressed: () => Engine.call('clearRecentSearches'), child: const Text('Clear')),
        ),
        GroupedList(
          children: [
            for (final q in recent)
              ListTile(
                leading: HeroIcon(AppIcons.clock, size: 20),
                title: Text(q),
                trailing: IconButton(
                  tooltip: 'Remove',
                  icon: HeroIcon(AppIcons.close, size: 18),
                  onPressed: () => Engine.call('removeRecentSearch', {'q': q}),
                ),
                onTap: () => onTap(q),
              ),
          ],
        ),
      ],
    );
  }
}

class _Results extends StatelessWidget {
  const _Results({required this.results, required this.terms, required this.onMessage, required this.onRemember});
  final Map<String, Object?> results;
  final List<String> terms;
  final void Function(Map<String, Object?>) onMessage;
  final VoidCallback onRemember;

  List<Map<String, Object?>> _l(String k) =>
      ((results[k] as List?) ?? const []).map((e) => Map<String, Object?>.from(e as Map)).toList();

  @override
  Widget build(BuildContext context) {
    final contacts = _l('contacts');
    final bills = _l('bills').map(Bill.new).toList();
    final txns = _l('transactions');
    final msgs = _l('messages');
    if (contacts.isEmpty && bills.isEmpty && txns.isEmpty && msgs.isEmpty) {
      return EmptyState(icon: AppIcons.search, title: 'No results', body: 'Try fewer words or another filter.');
    }
    Widget hit(Map<String, Object?> m) => ListTile(
      leading: Avatar(
        name: m['name'] as String? ?? '',
        address: m['address'] as String? ?? '',
        business: m['business'] == true,
        size: 40,
      ),
      title: Row(
        children: [
          Expanded(
            child: Highlighted(m['name'] as String? ?? '', terms: terms, maxLines: 1, style: context.text.titleSmall),
          ),
          Text(Fmt.listTime(m['date'] as int), style: context.text.bodySmall),
        ],
      ),
      subtitle: Highlighted(
        m['body'] as String? ?? '',
        terms: terms,
        maxLines: 2,
        style: context.text.bodyMedium?.copyWith(color: context.textSecondary),
      ),
      onTap: () => onMessage(m),
    );
    return ListView(
      padding: const EdgeInsets.only(bottom: 16),
      children: [
        if (contacts.isNotEmpty) ...[
          const SectionLabel('Contacts'),
          GroupedList(
            children: [
              for (final c in contacts)
                ListTile(
                  leading: Avatar(name: c['name'] as String, address: c['number'] as String, size: 40),
                  title: Highlighted(c['name'] as String, terms: terms, maxLines: 1),
                  subtitle: Text(c['number'] as String),
                  onTap: () {
                    onRemember();
                    Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => ChatScreen(address: c['number'] as String)),
                    );
                  },
                ),
            ],
          ),
        ],
        if (bills.isNotEmpty) ...[
          const SectionLabel('Bills'),
          GroupedList(
            children: [
              for (final b in bills)
                ListTile(
                  leading: HeroIcon(billIcon(b)),
                  title: Highlighted(b.title, terms: terms, maxLines: 1),
                  subtitle: Text('${b.amountText} · ${b.isPaid ? 'Paid' : b.dueText}'),
                  onTap: () {
                    onRemember();
                    showBillDetails(context, b);
                  },
                ),
            ],
          ),
        ],
        if (txns.isNotEmpty) ...[
          SectionLabel('Transactions · ${txns.length}'),
          GroupedList(children: [for (final m in txns.take(50)) hit(m)]),
        ],
        if (msgs.isNotEmpty) ...[
          SectionLabel('Messages · ${msgs.length}'),
          GroupedList(children: [for (final m in msgs.take(150)) hit(m)]),
        ],
        // Say so when the lists above were cut short.
        if (txns.length > 50 || msgs.length > 150)
          Padding(
            padding: const EdgeInsets.fromLTRB(AppDesign.screenH + 4, 12, AppDesign.screenH, 0),
            child: Text(
              'Showing the ${[if (txns.length > 50) 'top 50 transactions', if (msgs.length > 150) 'top 150 messages'].join(' and ')}. '
              'Add words or a filter to narrow it down.',
              style: context.text.bodySmall?.copyWith(color: context.textSecondary),
            ),
          ),
      ],
    );
  }
}
