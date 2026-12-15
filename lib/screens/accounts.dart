import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_model.dart';
import '../engine.dart';
import '../theme/design.dart';
import '../theme/icons.dart';
import '../widgets/common.dart';
import '../widgets/expressive.dart';

/// "Card settings" for cards, "Account settings" for everything else.
String accountSettingsLabel(String kind) => kind == 'CREDIT_CARD' ? 'Card settings' : 'Account settings';

/// Settings → Cards & accounts: every card or account bills came from, with the user's name
/// and settings for it. Each applies to the account's bills now and in future.
class AccountsScreen extends StatelessWidget {
  const AccountsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final all = AppScope.of(context).accounts;
    final tracked = all.where((a) => !a.ignored).toList();
    final ignored = all.where((a) => a.ignored).toList();
    return Scaffold(
      backgroundColor: context.groupedPage,

      body: NestedScrollView(
        headerSliverBuilder: (context, _) => [
          CollapsingTitleBar(
            leading: IconButton(
              tooltip: 'Back',
              icon: HeroIcon(AppIcons.back),
              onPressed: () => Navigator.maybePop(context),
            ),
            title: 'Cards & accounts',
          ),
        ],
        body: all.isEmpty
            ? EmptyState(
                icon: AppIcons.card,
                title: 'No cards or accounts yet',
                body: 'They appear here once a bill is found in your messages or added by hand.',
              )
            : ListView(
                padding: const EdgeInsets.only(bottom: 24),
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 4, 20, 4),
                    child: Text(
                      'Name a card and its bills use that name from now on. Changes apply to future bills too.',
                      style: context.text.bodySmall?.copyWith(color: context.textSecondary),
                    ),
                  ),
                  if (tracked.isNotEmpty) _Section('Tracking', tracked),
                  if (ignored.isNotEmpty) _Section('Not tracked', ignored),
                ],
              ),
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section(this.title, this.items);
  final String title;
  final List<Account> items;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      SectionLabel(title),
      GroupedList(children: [for (final a in items) _AccountRow(a)]),
    ],
  );
}

class _AccountRow extends StatelessWidget {
  const _AccountRow(this.a);
  final Account a;

  @override
  Widget build(BuildContext context) {
    final secondary = context.text.bodySmall?.copyWith(color: context.textSecondary);
    final facts = [
      if (a.name != null) a.bankName,
      a.kindAndDigits,
      if (a.autoPay) 'Auto-pay',
      if (!a.autoPay && a.reminder != AccountReminder.DEFAULT) 'Reminders: ${a.reminder.label.toLowerCase()}',
    ].join(' · ');
    final next = a.nextDueEpochDay == null
        ? null
        : 'Next due ${Fmt.date(DateTime.utc(1970).add(Duration(days: a.nextDueEpochDay!)))}';
    return Semantics(
      button: true,
      label: '${a.displayName}, $facts${next == null ? '' : ', $next'}',
      excludeSemantics: true,
      child: InkWell(
        onTap: () => showAccountEditor(context, a),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: context.colors.surfaceContainerHigh,
                  borderRadius: BorderRadius.circular(12),
                ),
                alignment: Alignment.center,
                child: HeroIcon(_iconOf(a.kind), size: 20, color: context.textSecondary),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      a.displayName,
                      style: context.text.bodyLarge?.copyWith(
                        fontWeight: FontWeight.w600,
                        color: a.ignored ? context.textSecondary : null,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(facts, style: secondary, maxLines: 2, overflow: TextOverflow.ellipsis),
                    if (next != null && !a.ignored) Text(next, style: secondary),
                  ],
                ),
              ),
              if (a.lastAmount != null && !a.ignored) ...[
                const SizedBox(width: 10),
                Text(
                  Fmt.rupeesWhole(a.lastAmount!),
                  style: context.text.titleSmall?.copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
                ),
              ],
              const SizedBox(width: 2),
              HeroIcon(AppIcons.chevronRight, size: 16, color: context.textTertiary),
            ],
          ),
        ),
      ),
    );
  }
}

String _iconOf(String kind) => switch (kind) {
  'CREDIT_CARD' => AppIcons.card,
  'LOAN' => AppIcons.banknotes,
  'INSURANCE' => AppIcons.shield,
  'ELECTRICITY' => AppIcons.bolt,
  'MOBILE' => AppIcons.phone,
  'BROADBAND' => AppIcons.wifi,
  _ => AppIcons.calendarDays,
};

/// Opens the settings of the card or account [b] belongs to.
Future<void> showAccountEditorFor(BuildContext context, Bill b) async {
  final model = AppScope.read(context);
  final a =
      model.accounts.where((a) => a.key == b.accountKey).firstOrNull ??
      Account({
        'key': b.accountKey,
        'biller': b.biller,
        'kind': b.kind,
        'manual': b.manual,
        'accountRef': b.accountRef,
        'name': b.nickname,
        'autoPay': b.autoPaySet,
      });
  return showAccountEditor(context, a);
}

Future<void> showAccountEditor(BuildContext context, Account a) => showModalBottomSheet(
  sheetAnimationStyle: sheetMotion(context),
  context: context,
  isScrollControlled: true,
  builder: (_) => _AccountEditor(a),
);

class _AccountEditor extends StatefulWidget {
  const _AccountEditor(this.a);
  final Account a;

  @override
  State<_AccountEditor> createState() => _AccountEditorState();
}

class _AccountEditorState extends State<_AccountEditor> {
  late final _name = TextEditingController(text: widget.a.name ?? '');
  late bool _autoPay = widget.a.autoPay;
  late AccountReminder _reminder = widget.a.reminder;
  late bool _ignored = widget.a.ignored;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    HapticFeedback.selectionClick();
    await Engine.call('accountSave', {
      'key': widget.a.key,
      'name': _name.text.trim(),
      'autoPay': _autoPay,
      'reminder': _reminder.name,
      'ignored': _ignored,
    });
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final a = widget.a;
    final secondary = context.text.bodySmall?.copyWith(color: context.textSecondary);
    final remindersOff = _autoPay || _ignored;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(accountSettingsLabel(a.kind), style: context.text.titleLarge),
              const SizedBox(height: 2),
              Text('${a.bankName} · ${a.kindAndDigits}', style: secondary),
              const SizedBox(height: 16),
              TextField(
                controller: _name,
                textCapitalization: TextCapitalization.words,
                maxLength: 30,
                decoration: InputDecoration(
                  labelText: 'Name',
                  hintText: a.bankName,
                  helperText:
                      'Shown for this ${a.kind == 'CREDIT_CARD' ? 'card' : 'account'}\'s bills, now and in future',
                ),
              ),
              const SizedBox(height: 4),
              AppSwitchTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Paid by auto-pay'),
                subtitle: Text(
                  'No "Mark paid" or reminders. The bill is marked paid when the debit SMS arrives.',
                  style: secondary,
                ),
                value: _autoPay,
                onChanged: (v) => setState(() => _autoPay = v),
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                enabled: !remindersOff,
                title: const Text('Reminders'),
                subtitle: Text(
                  remindersOff
                      ? 'Off while ${_ignored ? 'not tracked' : 'paid by auto-pay'}'
                      : _reminder == AccountReminder.DEFAULT
                      ? 'Default (as in Settings)'
                      : _reminder.label,
                  style: secondary,
                ),
                trailing: HeroIcon(AppIcons.chevronRight, size: 18, color: context.textTertiary),
                onTap: () async {
                  final v = await pickSheet<AccountReminder>(
                    context,
                    title: 'Reminders',
                    selected: _reminder,
                    options: [
                      for (final r in AccountReminder.values)
                        (r, r == AccountReminder.DEFAULT ? 'Default (as in Settings)' : r.label),
                    ],
                  );
                  if (v != null) setState(() => _reminder = v);
                },
              ),
              AppSwitchTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Stop tracking'),
                subtitle: Text(
                  'Hides its bills, for a closed card or someone else\'s. Undo here any time.',
                  style: secondary,
                ),
                value: _ignored,
                onChanged: (v) => setState(() => _ignored = v),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton(onPressed: _save, child: const Text('Save')),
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
