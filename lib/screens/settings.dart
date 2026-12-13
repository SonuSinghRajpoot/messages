import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_model.dart';
import '../engine.dart';
import '../theme/design.dart';
import '../theme/icons.dart';
import '../widgets/common.dart';
import 'home.dart';
import 'accounts.dart';
import 'chips.dart';
import 'update.dart';
import 'recycle_bin.dart';

const _otpDeleteOptions = [0, 1, 3, 7, 14, 30];

/// 0 = never: every auto-delete rule offers it.
const _never = 'Never';
const _snoozeOptions = [15, 30, 60, 180];
const _binDayOptions = [0, 1, 3, 7, 14, 30];
const _remindDayOptions = [14, 7, 5, 3, 2, 1];

String _days(int d) => d == 1 ? '1 day' : '$d days';

/// Recycle bin: "Never delete" for 0, else the number of days.
String _binLabel(int d) => d == 0 ? 'Never delete' : _days(d);
String _snooze(int m) => m < 60 ? '$m minutes' : (m == 60 ? '1 hour' : '${m ~/ 60} hours');

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  @override
  void initState() {
    super.initState();
    AppScope.read(context).refreshState();
  }

  @override
  Widget build(BuildContext context) {
    final m = AppScope.of(context);
    final s = m.settings;
    final st = m.state;
    final channels = Map<String, Object?>.from((st['channels'] as Map?) ?? const {});
    final binDays = Map<String, Object?>.from((s['binDays'] as Map?) ?? const {});
    final remindDays = ((s['remindDaysBefore'] as List?) ?? const []).cast<int>();
    final remindTimes = ((s['remindTimes'] as List?) ?? const []).cast<int>();
    final otpDays = s['otpAutoDeleteDays'] as int? ?? 0;
    final missedDays = s['missedCallDeleteDays'] as int? ?? 7;

    return CustomScrollView(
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
                  child: Text('Settings', style: context.text.headlineMedium),
                ),
              ),
            ),
          ),
        ),
        SliverList.list(
          children: [
            _Group('Appearance', [
              _Row(
                icon: AppIcons.sparkles,
                title: 'Theme',
                value: switch (m.themeMode) {
                  'LIGHT' => 'Light',
                  'DARK' => 'Dark',
                  _ => 'Follow system',
                },
                onTap: () async {
                  final v = await pickSheet<String>(
                    context,
                    title: 'Theme',
                    selected: m.themeMode,
                    options: const [('SYSTEM', 'Follow system'), ('LIGHT', 'Light'), ('DARK', 'Dark')],
                  );
                  if (v != null) m.set('themeMode', v);
                },
              ),
              _Row(
                icon: AppIcons.swatch,
                title: 'Colors',
                value: m.wallpaperColors ? 'Wallpaper (Material You)' : 'App theme (Expenza blue)',
                onTap: () async {
                  final v = await pickSheet<String>(
                    context,
                    title: 'Colors',
                    selected: s['colorSource'] as String? ?? 'APP',
                    options: const [('APP', 'App theme (Expenza blue)'), ('WALLPAPER', 'Wallpaper (Material You)')],
                  );
                  if (v != null) m.set('colorSource', v);
                },
              ),
              _Row(
                icon: AppIcons.textSize,
                title: 'Text size',
                value: _fontLabel(m.fontStep),
                onTap: () => _showFontSheet(context),
              ),
              _Row(
                icon: AppIcons.reorder,
                title: 'Inbox chips',
                value: 'Manage Categorization Chips',
                onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ChipsScreen())),
              ),
            ]),
            _Group('Notifications', [
              for (final (id, label) in const [
                ('personal', 'Personal'),
                ('transactions', 'Transactions'),
                ('otp', 'OTP'),
                ('bills', 'Bill reminders'),
                ('updates', 'Updates'),
                ('offers', 'Offers'),
                ('spam', 'Spam'),
              ])
                _Row(
                  icon: AppIcons.bell,
                  title: label,
                  value: channels[id] as String? ?? '',
                  inline: true,
                  warn: channels[id] == 'Off',
                  onTap: () => Engine.call('openChannel', {'id': id}),
                ),
              _Switch(
                icon: AppIcons.lock,
                title: 'Hide OTP on lock screen',
                subtitle: 'Shows "OTP received" until you unlock',
                value: s['hideOtpOnLockScreen'] == true,
                onChanged: (v) => m.set('hideOtpOnLockScreen', v),
              ),
            ]),
            _Group('Bills & reminders', [
              _Row(
                icon: AppIcons.calendarDays,
                title: 'Manage bills',
                value: 'See, add, edit and delete bills',
                onTap: () => HomeScreen.selectTab(HomeTab.bills),
              ),
              _Row(
                icon: AppIcons.trash,
                title: 'Keep paid bills',
                value: _keepLabel(m.keepPaidMonths),
                onTap: () => _keepPaidSheet(context, m),
              ),
              _Row(
                icon: AppIcons.card,
                title: 'Cards & accounts',
                value: m.accounts.isEmpty
                    ? 'Names and settings for the cards and accounts your bills come from'
                    : '${m.accounts.length} found · names, auto-pay, reminders',
                onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const AccountsScreen())),
              ),
              _Row(
                icon: AppIcons.calendar,
                title: 'Remind before due date',
                value: remindDays.isEmpty
                    ? 'Only on the due date'
                    : '${remindDays.join(', ')} ${remindDays.length == 1 && remindDays.first == 1 ? 'day' : 'days'} before',
                onTap: () => _remindDaysSheet(context, m, remindDays),
              ),
              _Row(
                icon: AppIcons.clock,
                title: 'Reminder times',
                value: remindTimes.map(Fmt.minutes).join(', '),
                onTap: () => _remindTimesSheet(context, m, remindTimes),
              ),
              _Row(
                icon: AppIcons.warning,
                title: 'Overdue reminders',
                value: s['overdueAllTimes'] == false
                    ? 'Once a day until paid'
                    : 'Every reminder time, each day until paid',
                onTap: () async {
                  final v = await pickSheet<bool>(
                    context,
                    title: 'Overdue reminders',
                    selected: s['overdueAllTimes'] != false,
                    options: const [
                      (true, 'Every reminder time, each day until paid'),
                      (false, 'Once a day until paid'),
                    ],
                  );
                  if (v != null) m.set('overdueAllTimes', v);
                },
              ),
              _Row(
                icon: AppIcons.clock,
                title: 'Snooze for',
                value: _snooze(s['snoozeMinutes'] as int? ?? 60),
                onTap: () async {
                  final v = await pickSheet<int>(
                    context,
                    title: 'Snooze for',
                    selected: s['snoozeMinutes'] as int?,
                    options: [for (final o in _snoozeOptions) (o, _snooze(o))],
                  );
                  if (v != null) m.set('snoozeMinutes', v);
                },
              ),
              _Row(
                icon: AppIcons.bell,
                title: 'Exact alarm permission',
                value: st['exactAlarm'] == true
                    ? 'Allowed — reminders arrive on time'
                    : 'Not allowed — reminders may be late. Tap to fix',
                warn: st['exactAlarm'] != true,
                onTap: () => Engine.call('openExactAlarm'),
              ),
            ]),
            _Group('Privacy & security', [
              _Switch(
                icon: AppIcons.lock,
                title: 'App lock',
                subtitle: st['canUseAppLock'] == true
                    ? 'Fingerprint, face or screen lock when opening Messages'
                    : 'Set up a screen lock on your phone first',
                value: m.appLock,
                onChanged: st['canUseAppLock'] == true
                    ? (v) async {
                        final ok =
                            await Engine.call<bool>('authenticate', {
                              'title': v ? 'Turn on app lock' : 'Turn off app lock',
                            }) ??
                            false;
                        if (ok) m.set('appLock', v);
                      }
                    : null,
              ),
              _Switch(
                icon: AppIcons.shield,
                title: 'Scam warnings',
                subtitle: 'Warn about phishing messages and disable their links',
                value: s['scamWarnings'] != false,
                onChanged: (v) => m.set('scamWarnings', v),
              ),
              _Row(
                icon: AppIcons.block,
                title: 'Blocked numbers',
                value: 'Messages from blocked numbers never arrive',
                onTap: () => Engine.call('openBlocked'),
              ),
            ]),
            _Group('Auto-delete', [
              _Row(
                icon: AppIcons.trash,
                title: 'Auto-delete OTP messages',
                value: otpDays == 0 ? _never : 'After ${_days(otpDays)} (permanent)',
                onTap: () async {
                  final v = await pickSheet<int>(
                    context,
                    title: 'Auto-delete OTP messages',
                    subtitle: 'OTPs are deleted permanently, without the recycle bin. Only OTPs received from now on.',
                    selected: otpDays,
                    options: [for (final o in _otpDeleteOptions) (o, o == 0 ? _never : 'After ${_days(o)}')],
                  );
                  if (v != null) m.set('otpAutoDeleteDays', v);
                },
              ),
              if (otpDays > 0)
                _Row(
                  icon: AppIcons.trash,
                  title: 'Delete older OTPs now',
                  value: 'OTPs from before auto-delete was turned on',
                  onTap: () => _deleteOldOtps(context),
                ),
              _Row(
                icon: AppIcons.phone,
                title: 'Clear missed-call alerts',
                value: missedDays == 0 ? _never : 'After ${_days(missedDays)}, to the Recycle Bin',
                onTap: () async {
                  final v = await pickSheet<int>(
                    context,
                    title: 'Clear missed-call alerts',
                    subtitle:
                        'Carrier alerts like "You have a missed call from…" and "…is now available to take calls" '
                        'move to the Recycle Bin. Only those alerts; your chats and other messages stay.',
                    selected: missedDays,
                    options: [for (final o in _otpDeleteOptions) (o, o == 0 ? _never : 'After ${_days(o)}')],
                  );
                  if (v != null) m.set('missedCallDeleteDays', v);
                },
              ),
              _Row(
                icon: AppIcons.shield,
                title: 'Never auto-delete',
                value: m.keepSenders.isEmpty
                    ? 'Choose it in a chat\'s ⋮ menu to keep its messages from every rule above'
                    : '${m.keepSenders.length} ${m.keepSenders.length == 1 ? 'chat' : 'chats'} kept from every rule above',
                onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const _KeptScreen())),
              ),
            ]),
            _Group('Recycle bin & storage', [
              for (final (g, label) in const [
                ('PERSONAL', 'Keep deleted personal messages'),
                ('OTP', 'Keep deleted OTP messages'),
                ('OTHER', 'Keep deleted other messages'),
              ])
                _Row(
                  icon: AppIcons.clock,
                  title: label,
                  value: _binLabel(binDays[g] as int? ?? 7),
                  onTap: () async {
                    final v = await pickSheet<int>(
                      context,
                      title: label,
                      selected: binDays[g] as int?,
                      options: [for (final o in _binDayOptions) (o, _binLabel(o))],
                    );
                    if (v != null) m.set('binDays', {g: v});
                  },
                ),
              _Row(
                icon: AppIcons.restore,
                title: 'Open recycle bin',
                value: 'Restore or permanently delete messages',
                onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const RecycleBinScreen())),
              ),
            ]),
            _Group('Updates', [
              _Row(
                icon: AppIcons.restore,
                title: 'Check for updates',
                value: m.appVersion.isEmpty ? 'Download and install the latest version' : 'Version ${m.appVersion}',
                onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const UpdateScreen())),
              ),
            ]),
            _Group('About & permissions', [
              _Row(
                icon: AppIcons.chats,
                title: 'Default SMS app',
                value: m.isDefault ? 'Messages is your default SMS app' : 'Not default — tap to set',
                warn: !m.isDefault,
                onTap: m.isDefault
                    ? null
                    : () async {
                        await Engine.call('requestDefaultSms');
                        await m.refreshState();
                        if (m.isDefault) Engine.call('startScan');
                      },
              ),
              _permRow(context, m, 'notifications', 'Notifications', AppIcons.bell),
              _permRow(context, m, 'contacts', 'Contacts', AppIcons.user),
              _permRow(context, m, 'phone', 'SIM access', AppIcons.sim),
              _Row(icon: AppIcons.info, title: 'Version', value: '${st['version'] ?? ''} · Flutter UI'),
              _Row(
                icon: AppIcons.info,
                title: 'Open-source licences',
                value: 'Libraries Messages is built with',
                onTap: () => showLicensePage(
                  context: context,
                  applicationName: 'Messages',
                  applicationVersion: '${st['version'] ?? ''}',
                ),
              ),
            ]),
            const SizedBox(height: 32),
          ],
        ),
      ],
    );
  }

  Widget _permRow(BuildContext context, AppModel m, String name, String title, String icon) {
    final ok = m.state[name] == true;
    return _Row(
      icon: icon,
      title: title,
      value: ok ? 'Allowed' : 'Not allowed — tap to change',
      warn: !ok,
      onTap: () async {
        final granted = await Engine.call<bool>('requestPermission', {'name': name}) ?? false;
        if (!granted) await Engine.call('openAppSettings');
        m.refreshState();
      },
    );
  }

  Future<void> _deleteOldOtps(BuildContext context) async {
    final ids = (await Engine.call<List<Object?>>('oldOtps'))?.cast<int>() ?? const [];
    if (!context.mounted) return;
    if (ids.isEmpty) {
      showToast(context, 'No older OTP messages', kind: ToastKind.info);
      return;
    }
    final ok = await confirmSheet(
      context,
      title: 'Delete ${ids.length} older OTPs?',
      body: "They are deleted permanently, without the recycle bin. This can't be undone.",
      confirm: 'Delete',
      danger: true,
    );
    if (!ok) return;
    await Engine.call('deleteOldOtps', {'ids': ids});
    if (context.mounted) showToast(context, '${ids.length} OTP messages deleted');
  }

  Future<void> _remindDaysSheet(BuildContext context, AppModel m, List<int> current) async {
    final sel = {...current};
    final ok = await showModalBottomSheet<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Remind before due date', style: ctx.text.titleLarge),
                const SizedBox(height: 4),
                Text(
                  'You are also reminded on the due date.',
                  style: ctx.text.bodyMedium?.copyWith(color: ctx.textSecondary),
                ),
                const SizedBox(height: 16),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final d in _remindDayOptions)
                      FilterChip(
                        label: Text(_days(d)),
                        selected: sel.contains(d),
                        onSelected: (v) {
                          HapticFeedback.selectionClick();
                          set(() => v ? sel.add(d) : sel.remove(d));
                        },
                      ),
                  ],
                ),
                const SizedBox(height: 24),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Save')),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (ok == true) m.set('remindDaysBefore', sel.toList()..sort((a, b) => b.compareTo(a)));
  }

  Future<void> _remindTimesSheet(BuildContext context, AppModel m, List<int> current) async {
    final times = [...current];
    final ok = await showModalBottomSheet<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('Reminder times', style: ctx.text.titleLarge),
                const SizedBox(height: 12),
                for (final t in times)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: HeroIcon(AppIcons.clock, size: 20),
                    title: Text(Fmt.minutes(t)),
                    trailing: times.length > 1
                        ? IconButton(
                            tooltip: 'Remove',
                            icon: HeroIcon(AppIcons.close, size: 18),
                            onPressed: () => set(() => times.remove(t)),
                          )
                        : null,
                  ),
                if (times.length < 5)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      icon: HeroIcon(AppIcons.plus, size: 18, color: ctx.colors.primary),
                      label: const Text('Add time'),
                      onPressed: () async {
                        final p = await showTimePicker(context: ctx, initialTime: const TimeOfDay(hour: 18, minute: 0));
                        if (p != null) {
                          final v = p.hour * 60 + p.minute;
                          if (!times.contains(v)) {
                            set(
                              () => times
                                ..add(v)
                                ..sort(),
                            );
                          }
                        }
                      },
                    ),
                  ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Save')),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (ok == true) m.set('remindTimes', times);
  }
}

class _Group extends StatelessWidget {
  const _Group(this.title, this.children);
  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      SectionLabel(title),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: AppDesign.screenH),
        child: Container(
          decoration: context.cardDecoration(),
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              for (var i = 0; i < children.length; i++) ...[
                if (i > 0) Divider(indent: 56, height: 1, color: context.border),
                children[i],
              ],
            ],
          ),
        ),
      ),
    ],
  );
}

class _Row extends StatelessWidget {
  const _Row({
    required this.icon,
    required this.title,
    required this.value,
    this.onTap,
    this.warn = false,
    this.inline = false,
  });
  final String icon, title, value;
  final VoidCallback? onTap;
  final bool warn;

  /// One line, value on the right (short values such as channel status).
  final bool inline;

  @override
  Widget build(BuildContext context) {
    final valueStyle = context.text.bodySmall?.copyWith(color: warn ? context.danger : context.textSecondary);
    final chevron = onTap != null ? HeroIcon(AppIcons.chevronRight, size: 18, color: context.textTertiary) : null;
    return Material(
      color: Colors.transparent,
      child: ListTile(
        visualDensity: VisualDensity.compact,
        leading: HeroIcon(icon, size: 22, color: warn ? context.danger : context.textSecondary),
        title: Text(title),
        subtitle: inline || value.isEmpty ? null : Text(value, style: valueStyle),
        trailing: inline
            ? Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(value, style: valueStyle),
                  if (chevron != null) ...[const SizedBox(width: 8), chevron],
                ],
              )
            : chevron,
        onTap: onTap,
      ),
    );
  }
}

class _Switch extends StatelessWidget {
  const _Switch({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });
  final String icon, title, subtitle;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) => Material(
    color: Colors.transparent,
    child: AppSwitchTile(
      dense: true,
      leading: HeroIcon(icon, size: 22, color: context.textSecondary),
      title: Text(title),
      subtitle: Text(subtitle, style: context.text.bodySmall),
      value: value,
      onChanged: onChanged == null
          ? null
          : (v) {
              HapticFeedback.selectionClick();
              onChanged!(v);
            },
    ),
  );
}

/// Chats set to "Never auto-delete", with a way to undo each.
class _KeptScreen extends StatelessWidget {
  const _KeptScreen();

  @override
  Widget build(BuildContext context) {
    final m = AppScope.of(context);
    final kept = m.keepSenders;
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          tooltip: 'Back',
          icon: HeroIcon(AppIcons.back),
          onPressed: () => Navigator.maybePop(context),
        ),
        title: const Text('Never auto-delete'),
      ),
      body: kept.isEmpty
          ? EmptyState(
              icon: AppIcons.shield,
              title: 'No chats kept',
              body:
                  'Open a chat, tap ⋮ and choose Never auto-delete. Its messages are then skipped by '
                  'OTP auto-delete and missed-call clean-up.',
            )
          : ListView(
              padding: const EdgeInsets.all(AppDesign.screenH),
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 0, 4, 12),
                  child: Text(
                    'Messages from these senders are never deleted automatically, even when an '
                    'auto-delete rule matches them. You can still delete them yourself.',
                    style: context.text.bodyMedium?.copyWith(color: context.textSecondary),
                  ),
                ),
                Container(
                  decoration: context.cardDecoration(),
                  clipBehavior: Clip.antiAlias,
                  child: Column(
                    children: [
                      for (final (i, k) in kept.indexed) ...[
                        if (i > 0) Divider(height: 1, indent: 16, color: context.border),
                        ListTile(
                          title: Text(k['name'] as String? ?? '', maxLines: 1, overflow: TextOverflow.ellipsis),
                          trailing: TextButton(
                            onPressed: () {
                              HapticFeedback.selectionClick();
                              m.setKeep(key: k['key'] as String, keep: false);
                            },
                            child: const Text('Remove'),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
    );
  }
}

String _keepLabel(int months) => switch (months) {
  0 => 'Never delete',
  3 => '3 months after paying',
  6 => '6 months after paying',
  12 => '1 year after paying',
  36 => '3 years after paying',
  _ => '$months months after paying',
};

/// How long paid bills are kept. Shortening it says how many will go, and asks first.
Future<void> _keepPaidSheet(BuildContext context, AppModel m) async {
  final v = await pickSheet<int>(
    context,
    title: 'Keep paid bills',
    subtitle: 'Unpaid and overdue bills are never deleted automatically.',
    selected: m.keepPaidMonths,
    options: [
      for (final n in const [0, 3, 6, 12, 36])
        (n, n == 0 ? 'Never delete' : _keepLabel(n).replaceFirst(' after paying', '')),
    ],
  );
  if (v == null || v == m.keepPaidMonths || !context.mounted) return;
  if (v != 0) {
    final now = DateTime.now();
    final cutoff = DateTime(now.year, now.month - v, now.day).millisecondsSinceEpoch;
    final going = m.bills.where((b) => b.paidAt != null && b.paidAt! < cutoff).length;
    if (going > 0) {
      final ok = await confirmSheet(
        context,
        title: 'Delete $going paid ${going == 1 ? 'bill' : 'bills'}?',
        body:
            '${going == 1 ? 'It was' : 'They were'} paid more than ${_keepLabel(v).replaceFirst(' after paying', '')} ago. '
            'This can\'t be undone. Your messages are not affected.',
        confirm: 'Delete',
        danger: true,
      );
      if (!ok) return;
    }
  }
  await m.set('keepPaidMonths', v);
}

String _fontLabel(int step) => switch (step) {
  0 => 'Default',
  < 0 => 'Smaller ($step)',
  _ => 'Larger (+$step)',
};

void _showFontSheet(BuildContext context) {
  final m = AppScope.read(context);
  final start = m.fontStep;
  showModalBottomSheet<void>(
    context: context,
    builder: (ctx) => SafeArea(child: _FontSheet(initial: start)),
  ).then((_) {
    // Save once when the sheet closes; the slider only previewed until now.
    if (m.fontStep != start) m.set('fontStep', m.fontStep);
  });
}

class _FontSheet extends StatelessWidget {
  const _FontSheet({required this.initial});
  final int initial;

  @override
  Widget build(BuildContext context) {
    final m = AppScope.of(context);
    final step = m.fontStep;
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Text size', style: context.text.titleLarge),
          const SizedBox(height: 4),
          Text(_fontLabel(step), style: context.text.bodyMedium?.copyWith(color: context.textSecondary)),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: context.cardDecoration(),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('HDFC Bank', style: context.text.titleMedium),
                const SizedBox(height: 3),
                Text(
                  'Rs 1,499.00 debited from A/c XX1234 on 11-Dec. Avl bal Rs 24,310.50',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: context.text.bodyMedium?.copyWith(color: context.textSecondary, fontWeight: FontWeight.w400),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Text(
                'A',
                style: TextStyle(fontFamily: AppDesign.font, fontSize: 13, color: context.textSecondary),
              ),
              Expanded(
                child: Slider(
                  // Latest Material 3 slider look.
                  // ignore: deprecated_member_use
                  year2023: false,
                  value: step.toDouble(),
                  min: -3,
                  max: 3,
                  divisions: 6,
                  label: _fontLabel(step),
                  onChanged: (v) {
                    if (v.round() != step) {
                      HapticFeedback.selectionClick();
                      m.previewFontStep(v.round());
                    }
                  },
                ),
              ),
              Text(
                'A',
                style: TextStyle(fontFamily: AppDesign.font, fontSize: 22, color: context.textSecondary),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              TextButton(onPressed: step == 0 ? null : () => m.previewFontStep(0), child: const Text('Reset')),
              const Spacer(),
              FilledButton(onPressed: () => Navigator.pop(context), child: const Text('Done')),
            ],
          ),
        ],
      ),
    );
  }
}
