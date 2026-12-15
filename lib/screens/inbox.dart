import 'dart:async';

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
import 'chat.dart';
import 'chip_messages.dart';
import 'home.dart';
import 'new_chat.dart';
import 'recycle_bin.dart';
import 'money.dart';
import 'search.dart';
import '../widgets/expressive.dart';

class InboxScreen extends StatefulWidget {
  const InboxScreen({super.key});

  @override
  State<InboxScreen> createState() => _InboxScreenState();
}

class _InboxScreenState extends State<InboxScreen> {
  /// The selected chip: a built-in chip's name or a custom chip's key. Starts on the default
  /// chip (Settings → Chip order) each time the app opens.
  static String? _key;

  /// The selected chip's own rules (Spam's summary, Transactions' header) apply only to built-ins.
  InboxChip get _chip => InboxChip.values.where((c) => c.name == _key).firstOrNull ?? InboxChip.ALL;

  /// The selected key, falling back to "All" when that chip was deleted.
  String _current(ChipPrefs p) {
    final k = _key ??= p.defaultChip;
    if (k.startsWith('c:') && p.customOf(k) == null) return _key = 'ALL';
    return k;
  }

  bool _fabExtended = true;
  Map<String, Object?>? _spam;

  /// Latest balances / card limits, shown in the Transactions chip.
  List<Map<String, Object?>> _balances = const [];
  int _balancesVersion = -1;

  void _loadBalances() {
    final v = AppScope.read(context).smsVersion;
    if (v == _balancesVersion) return;
    _balancesVersion = v;
    Engine.list('balances')
        .then((b) {
          if (mounted) setState(() => _balances = b);
        })
        .catchError((_) {});
  }

  static bool _firstRowsLogged = false;

  Future<void> _loadSpam() async {
    final s = await Engine.map('spamSummary');
    if (mounted) setState(() => _spam = s);
  }

  void _select(String c) {
    if (c == _key) return;
    _selected.clear();
    HapticFeedback.selectionClick();
    // A shorter list may not scroll, so nothing would expand the button again.
    setState(() {
      _key = c;
      _fabExtended = true;
    });
    if (c == InboxChip.SPAM.name) _loadSpam();
    if (c == InboxChip.TRANSACTIONS.name) _loadBalances();
  }

  void _open(Conversation c) {
    Navigator.push(context, MaterialPageRoute(builder: (_) => ChatScreen(threadId: c.threadId)));
  }

  @override
  void dispose() {
    HomeScreen.selectionBar.value = null;
    super.dispose();
  }

  /// Long-press selects; then taps add or remove rows (as in Google Messages).
  final Set<int> _selected = {};

  void _toggleSelect(Conversation c) {
    HapticFeedback.selectionClick();
    setState(() => _selected.contains(c.threadId) ? _selected.remove(c.threadId) : _selected.add(c.threadId));
  }

  void _clearSelection() => setState(_selected.clear);

  List<Conversation> _selectedIn(List<Conversation> all) => all.where((c) => _selected.contains(c.threadId)).toList();

  Future<void> _bulkPin(List<Conversation> sel) async {
    final pin = sel.any((c) => !c.pinned);
    for (final c in sel.where((c) => c.pinned != pin)) {
      await Engine.call('togglePin', {'threadId': c.threadId});
    }
    _clearSelection();
  }

  Future<void> _bulkRead(List<Conversation> sel) async {
    if (sel.any((c) => c.unread)) {
      await Engine.call('markAllRead', {'threadIds': sel.where((c) => c.unread).map((c) => c.threadId).toList()});
    } else {
      for (final c in sel) {
        await Engine.call('markThreadUnread', {'threadId': c.threadId});
      }
    }
    _clearSelection();
  }

  Future<void> _bulkSpam(List<Conversation> sel) async {
    final spam = _chip != InboxChip.SPAM;
    for (final address in sel.map((c) => c.address).toSet()) {
      await Engine.call('setSpam', {'address': address, 'spam': spam});
    }
    if (!mounted) return;
    _clearSelection();
    if (_chip == InboxChip.SPAM) _loadSpam();
    showToast(context, spam ? 'Moved to spam' : 'Moved out of spam');
  }

  /// Rows animate out, then one delete and one Undo for all of them.

  Future<void> _bulkDelete(List<Conversation> sel) async {
    final m = AppScope.read(context);
    HapticFeedback.lightImpact();
    setState(() {
      for (final c in sel) {
        _removing.add(c.threadId);
      }
      _selected.clear();
    });
    await Future.delayed(Motion.pick(context, RowTransition.duration));
    if (!mounted) return;
    final ids = <int>[];
    for (final c in sel) {
      ids.addAll((await Engine.call<List<Object?>>('deleteThread', {'threadId': c.threadId}))?.cast<int>() ?? const []);
    }
    if (!mounted) return;
    showToast(
      context,
      sel.length == 1 ? 'Conversation deleted' : '${sel.length} conversations deleted',
      subtitle: m.binNote(AppModel.binGroupOf(sel.first.category)),
      action: 'Undo',
      onAction: () async {
        setState(() => _appearing.addAll(sel.map((c) => c.address)));
        await Engine.call('restore', {'ids': ids});
        await m.refreshConversations();
        if (!mounted) return;
        final d = Motion.pick(context, RowTransition.duration);
        if (d == Duration.zero) {
          _appearing.removeAll(sel.map((c) => c.address));
        } else {
          Future.delayed(d, () => _appearing.removeAll(sel.map((c) => c.address)));
        }
      },
    );
  }

  /// Rows playing their exit animation, and rows coming back after Undo.
  final Set<int> _removing = {};
  final Set<String> _appearing = {}; // by address: Undo can recreate the thread with a new id

  /// Exit animation done: drop the row now; _bulkDelete deletes and offers Undo.
  void _removed(Conversation c) {
    AppScope.read(context).removeLocally(c.threadId);
    _removing.remove(c.threadId);
  }

  @override
  Widget build(BuildContext context) {
    final m = AppScope.of(context);
    final all = m.conversations;
    final prefs = m.chipPrefs;
    final key = _current(prefs);
    // A hidden chip opened from the ⋮ menu (Spam) shows in the row while it is selected.
    final chips = [...prefs.visible, if (!prefs.visible.contains(key)) key];
    final list = all == null ? null : m.inChipKey(all, key);
    // A custom chip with words lists the matching messages, not their conversations.
    final wordChip = prefs.customOf(key)?.keywords.isNotEmpty == true ? prefs.customOf(key) : null;
    final spamCount = all == null ? 0 : AppModel.inChip(all, InboxChip.SPAM).length;
    if (all != null && all.isNotEmpty && !_firstRowsLogged) {
      _firstRowsLogged = true;
      WidgetsBinding.instance.addPostFrameCallback((_) => perfMark('first rows on screen'));
    }
    final due = m.billsDueSoon;
    // Threads that left the list (deleted, moved) drop out of the selection.
    if (_selected.isNotEmpty && list != null) _selected.retainAll(list.map((c) => c.threadId));
    final selecting = _selected.isNotEmpty;
    final sel = selecting && list != null ? _selectedIn(list) : const <Conversation>[];
    // The actions go in a bar at the bottom, in place of the tabs, where the thumb is.
    final bar = selecting
        ? _SelectionActions(
            key: const ValueKey('selection'),
            actions: [
              (sel.any((c) => !c.pinned) ? 'Pin' : 'Unpin', AppIcons.pin, () => _bulkPin(sel), false),
              (
                sel.any((c) => c.unread) ? 'Read' : 'Unread',
                sel.any((c) => c.unread) ? AppIcons.mailOpen : AppIcons.mail,
                () => _bulkRead(sel),
                false,
              ),
              (
                _chip == InboxChip.SPAM ? 'Not spam' : 'Spam',
                _chip == InboxChip.SPAM ? AppIcons.shield : AppIcons.block,
                () => _bulkSpam(sel),
                false,
              ),
              ('Delete', AppIcons.trash, () => _bulkDelete(sel), true),
            ],
          )
        : null;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) HomeScreen.selectionBar.value = bar;
    });

    return PopScope(
      canPop: !selecting,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _clearSelection();
      },
      child: Scaffold(
        backgroundColor: context.isDark ? context.colors.surface : context.colors.surfaceContainer,
        floatingActionButton: selecting
            ? null
            : FloatingActionButton.extended(
                heroTag: 'fab-inbox',
                // Tonal, as Material 3 now prefers: easy to find, not the loudest thing on screen.
                backgroundColor: context.colors.primaryContainer,
                foregroundColor: context.colors.onPrimaryContainer,
                onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const NewChatScreen())),
                // Shrinks to an icon button on scroll; the label resizes smoothly (Flutter's own toggle snaps).
                extendedPadding: const EdgeInsets.symmetric(horizontal: 16),
                extendedIconLabelSpacing: 0,
                icon: HeroIcon(AppIcons.compose, color: context.colors.onPrimaryContainer),
                label: AnimatedSize(
                  duration: Motion.pick(context, Motion.medium),
                  curve: Motion.emphasized,
                  child: _fabExtended
                      ? const Padding(
                          padding: EdgeInsetsDirectional.only(start: 12, end: 4),
                          child: Text('New chat', maxLines: 1, softWrap: false),
                        )
                      : const SizedBox.shrink(),
                ),
              ),
        body: Stack(
          children: [
            NotificationListener<UserScrollNotification>(
              onNotification: (n) {
                final ext = n.direction != ScrollDirection.reverse;
                if (n.direction != ScrollDirection.idle && ext != _fabExtended) setState(() => _fabExtended = ext);
                return false;
              },
              child: CustomScrollView(
                slivers: [
                  largeTitleBar(
                    context,
                    'Messages',
                    actions: [
                      const _SearchButton(),
                      ExpressiveMenu(
                        groups: [
                          [
                            MenuEntry(
                              'Mark all as read',
                              () => Engine.call('markAllRead', {
                                'threadIds': (list ?? []).where((c) => c.unread).map((c) => c.threadId).toList(),
                              }),
                            ),
                          ],
                          [
                            MenuEntry(spamCount > 0 ? 'Spam ($spamCount)' : 'Spam', () => _select(InboxChip.SPAM.name)),
                            MenuEntry(
                              'Recycle bin',
                              () =>
                                  Navigator.push(context, MaterialPageRoute(builder: (_) => const RecycleBinScreen())),
                            ),
                          ],
                        ],
                      ),
                    ],
                  ),
                  if (m.loaded && !m.isDefault) SliverToBoxAdapter(child: _DefaultBanner()),
                  SliverToBoxAdapter(
                    // Grows with large text so the chips aren't clipped.
                    child: SizedBox(
                      height: MediaQuery.textScalerOf(context).scale(52).clamp(52.0, 104.0),
                      child: ListView(
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.symmetric(horizontal: AppDesign.screenH, vertical: 8),
                        children: [
                          for (final c in chips)
                            Padding(
                              padding: const EdgeInsets.only(right: 8),
                              child: _CategoryChip(
                                label: prefs.labelOf(c),
                                selected: c == key,
                                // Spam's count would only invite opening it.
                                unread: c == InboxChip.SPAM.name ? 0 : m.unreadInKey(c),
                                onTap: () => _select(c),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                  // Below the chips: it hides on Spam, so the chips above never move.
                  SliverToBoxAdapter(
                    child: AnimatedSize(
                      duration: Motion.pick(context, Motion.medium),
                      curve: Motion.emphasized,
                      child: due.isEmpty || _chip == InboxChip.SPAM
                          ? const SizedBox(width: double.infinity)
                          : _BillsDueCard(due),
                    ),
                  ),
                  if (_chip == InboxChip.SPAM && _spam != null) SliverToBoxAdapter(child: _SpamSummary(_spam!)),
                  if (_chip == InboxChip.TRANSACTIONS)
                    SliverToBoxAdapter(
                      child: Builder(
                        builder: (context) {
                          // Refresh balances as messages arrive, while this chip is open.
                          WidgetsBinding.instance.addPostFrameCallback((_) {
                            if (mounted) _loadBalances();
                          });
                          return MoneyHeader(
                            balances: _balances,
                            list: m.txnList,
                            onView: (l) => m.set('txnView', l ? 'LIST' : 'CHATS'),
                          );
                        },
                      ),
                    ),
                  if (wordChip != null)
                    SliverFadeIn(
                      key: ValueKey('chip-msgs-$key'),
                      sliver: SliverToBoxAdapter(child: ChipMessages(chip: wordChip)),
                    )
                  else if (_chip == InboxChip.TRANSACTIONS && m.txnList)
                    const SliverFadeIn(
                      key: ValueKey('txn-list'),
                      sliver: SliverToBoxAdapter(child: TransactionList()),
                    )
                  else if (list == null)
                    // First launch only (later launches show the saved inbox at once).
                    const SliverToBoxAdapter(
                      child: Padding(
                        padding: EdgeInsets.symmetric(horizontal: AppDesign.screenH, vertical: 48),
                        child: Center(child: LoadingIndicator()),
                      ),
                    )
                  else if (list.isEmpty)
                    SliverFillRemaining(
                      hasScrollBody: false,
                      child: !m.isDefault && m.state['sms'] != true
                          ? EmptyState(
                              icon: AppIcons.mailOpen,
                              title: 'Look around first?',
                              body: 'Allow Messages to read your messages to try it without switching. Sending and alerts start once it is your default SMS app.',
                              action: FilledButton(
                                onPressed: () async {
                                  await Engine.call('requestPermission', {'name': 'sms'});
                                  await m.refreshState();
                                  Engine.call('syncSearch');
                                  m.refreshConversations();
                                },
                                child: const Text('Allow reading'),
                              ),
                            )
                          : EmptyState(
                              icon: _chip == InboxChip.SPAM ? AppIcons.shield : AppIcons.chats,
                              title: _chip == InboxChip.SPAM ? 'No spam' : 'No messages yet',
                              body: key == 'ALL' ? null : 'Nothing in ${prefs.labelOf(key)} right now.',
                            ),
                    )
                  else
                    SliverFadeIn(
                      key: ValueKey('list-$key'),
                      sliver: SliverList.builder(
                        itemCount: list.length,
                        // Lets rows keep their state when they move (e.g. up after a delete), so they don't
                        // rebuild and replay the entrance fade.
                        findChildIndexCallback: (key) {
                          final id = int.tryParse((key as ValueKey<String>).value.split('-').last);
                          final i = list.indexWhere((c) => c.threadId == id);
                          return i < 0 ? null : i;
                        },
                        itemBuilder: (context, i) => KeyedSubtree(
                          key: ValueKey('$key-${list[i].threadId}'),
                          child: RowTransition(
                            removing: _removing.contains(list[i].threadId),
                            appearing: _appearing.contains(list[i].address),
                            onRemoved: () => _removed(list[i]),
                            child: _ConversationRow(
                              conv: list[i],
                              first: i == 0,
                              last: i == list.length - 1,
                              selected: _selected.contains(list[i].threadId),
                              onTap: () => selecting ? _toggleSelect(list[i]) : _open(list[i]),
                              onLongPress: () => _toggleSelect(list[i]),
                              onAvatarTap: () => _toggleSelect(list[i]),
                            ),
                          ),
                        ),
                      ),
                    ),
                  const SliverToBoxAdapter(child: SizedBox(height: 96)),
                ],
              ),
            ),
            // Overlaid contextual bar so entering selection never shifts the list down.
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: IgnorePointer(
                ignoring: !selecting,
                child: AnimatedOpacity(
                  opacity: selecting ? 1 : 0,
                  duration: Motion.pick(context, Motion.fast),
                  child: Material(
                    color: context.colors.surface,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        border: Border(bottom: BorderSide(color: context.border)),
                      ),
                      child: SafeArea(
                        bottom: false,
                        child: SizedBox(
                          height: kToolbarHeight,
                          child: Row(
                            children: [
                              const SizedBox(width: 4),
                              IconButton(
                                tooltip: 'Clear selection',
                                icon: HeroIcon(AppIcons.close),
                                onPressed: _clearSelection,
                              ),
                              const SizedBox(width: 4),
                              Expanded(
                                child: Text(
                                  '${_selected.length} selected',
                                  style: context.text.titleLarge,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              const SizedBox(width: 16),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Bottom bar of selection actions, the same height as the tab bar it replaces.
class _SelectionActions extends StatelessWidget {
  const _SelectionActions({super.key, required this.actions});

  /// (label, icon, onTap, danger)
  final List<(String, String, VoidCallback, bool)> actions;

  @override
  Widget build(BuildContext context) {
    final nav = NavigationBarTheme.of(context);
    return Material(
      color: nav.backgroundColor ?? context.colors.surfaceContainer,
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: nav.height ?? 64,
          child: Row(
            children: [
              for (final (label, icon, onTap, danger) in actions)
                Expanded(
                  child: InkWell(
                    onTap: () {
                      HapticFeedback.selectionClick();
                      onTap();
                    },
                    child: Semantics(
                      button: true,
                      label: label,
                      excludeSemantics: true,
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          HeroIcon(icon, size: 24, color: danger ? context.danger : context.colors.onSurface),
                          const SizedBox(height: 4),
                          Text(
                            label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: context.text.labelMedium?.copyWith(
                              color: danger ? context.danger : context.colors.onSurface,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Search in the title bar. Opens the search screen, whose field grows out of this icon.
class _SearchButton extends StatelessWidget {
  const _SearchButton();

  @override
  Widget build(BuildContext context) => Hero(
    tag: 'search',
    // In flight, a plain pill with the icon (the real field only appears once it has room).
    flightShuttleBuilder: (_, anim, _, _, _) => Material(
      color: context.colors.surfaceContainerHigh,
      borderRadius: BorderRadius.circular(AppDesign.pillRadius),
      clipBehavior: Clip.antiAlias,
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        child: Padding(
          padding: const EdgeInsetsDirectional.only(start: 13),
          child: HeroIcon(AppIcons.search, size: 22, color: context.textSecondary),
        ),
      ),
    ),
    child: Material(
      type: MaterialType.transparency,
      child: IconButton(
        tooltip: 'Search',
        icon: HeroIcon(AppIcons.search),
        onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const SearchScreen())),
      ),
    ),
  );
}

class _DefaultBanner extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(AppDesign.screenH, 8, AppDesign.screenH, 0),
    child: AppCard(
      radius: AppDesign.itemRadius,
      padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: context.warning.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(12),
            ),
            alignment: Alignment.center,
            child: HeroIcon(AppIcons.warning, size: 22, color: context.warning),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text("Not your default SMS app", style: context.text.titleSmall),
                Text("New messages won't arrive here until it is.", style: context.text.bodySmall),
              ],
            ),
          ),
          const SizedBox(width: 8),
          FilledButton.tonal(
            style: FilledButton.styleFrom(minimumSize: const Size(64, 40)),
            onPressed: () async {
              final m = AppScope.read(context);
              await Engine.call('requestDefaultSms');
              await m.refreshState();
              if (m.isDefault) {
                Engine.call('startScan');
                Engine.call('syncSearch');
                m.refreshConversations();
              }
            },
            child: const Text('Set'),
          ),
        ],
      ),
    ),
  );
}

class _BillsDueCard extends StatelessWidget {
  const _BillsDueCard(this.due);
  final List<Bill> due;

  @override
  Widget build(BuildContext context) {
    final overdue = due.where((b) => b.overdue).length;
    final first = due.first;
    final accent = overdue > 0 ? context.danger : context.warning;
    return Padding(
      // Lined up with the message cards, with a gap below so it reads as an alert, not a message.
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
      child: AppCard(
        radius: 20,
        // A light wash of the alert colour (amber, or red when overdue).
        color: Color.alphaBlend(accent.withValues(alpha: context.isDark ? 0.12 : 0.07), context.card),
        border: accent.withValues(alpha: 0.35),
        onTap: () => HomeScreen.selectTab(HomeTab.bills),
        child: Row(
          children: [
            // The (earliest) due date itself, "23 / DEC", instead of a calendar icon.
            ExcludeSemantics(
              child: MediaQuery.withClampedTextScaling(
                // A small date badge: its text grows only to 1.3x (the date is also in the text beside it).
                maxScaleFactor: 1.3,
                child: Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        '${first.dueDate.day}',
                        style: context.text.titleMedium?.copyWith(
                          height: 1.05,
                          fontWeight: FontWeight.w700,
                          color: accent,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      Text(
                        DateFormat('MMM').format(first.dueDate).toUpperCase(),
                        style: context.text.labelSmall?.copyWith(
                          height: 1.1,
                          fontSize: 9.5,
                          letterSpacing: 0.6,
                          fontWeight: FontWeight.w600,
                          color: accent,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    due.length == 1 ? '${first.displayName} ${first.dueText}' : '${due.length} bills due this week',
                    style: context.text.titleSmall,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    overdue > 0
                        ? '$overdue overdue · ${first.amountText}'
                        : '${first.displayName} · ${first.amountText}',
                    style: context.text.bodySmall,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            HeroIcon(AppIcons.chevronRight, size: 20, color: context.textTertiary),
          ],
        ),
      ),
    );
  }
}

class _CategoryChip extends StatelessWidget {
  const _CategoryChip({required this.label, required this.selected, required this.unread, required this.onTap});
  final String label;
  final bool selected;
  final int unread;
  final VoidCallback onTap;

  /// Material 3 choice chip (its own selection animation and ripple) with a standard count [Badge].
  @override
  Widget build(BuildContext context) => SpringOnSelect(active: selected, child: _chip(context));

  Widget _chip(BuildContext context) => ChoiceChip(
    selected: selected,
    onSelected: (_) => onTap(),
    label: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(label),
        if (unread > 0) ...[
          const SizedBox(width: 6),
          // "99+" keeps the chips narrow.
          Badge.count(
            count: unread,
            maxCount: 99,
            backgroundColor: context.colors.primary,
            textColor: context.colors.onPrimary,
          ),
        ],
      ],
    ),
  );
}

class _SpamSummary extends StatelessWidget {
  const _SpamSummary(this.s);
  final Map<String, Object?> s;

  @override
  Widget build(BuildContext context) {
    final since = Fmt.date(Fmt.of(s['since'] as int));
    return Padding(
      padding: const EdgeInsets.fromLTRB(AppDesign.screenH, 0, AppDesign.screenH, 8),
      child: AppCard(
        radius: AppDesign.itemRadius,
        child: Row(
          children: [
            HeroIcon(AppIcons.shield, color: context.success),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('${s['total']} spam messages caught since $since', style: context.text.titleSmall),
                  const SizedBox(height: 2),
                  Text(
                    '${s['thisWeek']} this week · from ${s['senders']} senders. Long-press a chat and choose Not spam to move it back.',
                    style: context.text.bodySmall,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ConversationRow extends StatelessWidget {
  const _ConversationRow({
    required this.conv,
    required this.onTap,
    required this.onLongPress,
    required this.onAvatarTap,
    this.selected = false,
    this.first = false,
    this.last = false,
  });
  final Conversation conv;
  final VoidCallback onTap, onLongPress, onAvatarTap;
  final bool selected;

  /// Ends of the list: rounder outer corners, so the cards read as one group.
  final bool first, last;

  static const _outer = Radius.circular(20);
  static const _inner = Radius.circular(6);

  @override
  Widget build(BuildContext context) {
    final c = conv;
    final bold = c.unread;
    final summary = c.summary;
    return Padding(
      padding: EdgeInsets.fromLTRB(12, 0, 12, last ? 0 : 3),
      child: Semantics(
        selected: selected,
        child: Material(
          color: selected
              ? Color.alphaBlend(context.colors.primaryContainer.withValues(alpha: 0.7), context.card)
              : context.card,
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.vertical(top: first ? _outer : _inner, bottom: last ? _outer : _inner),
          ),
          child: InkWell(
            onTap: onTap,
            onLongPress: onLongPress,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Tapping the picture selects, as in Google Messages.
                  Semantics(
                    button: true,
                    label: selected ? 'Deselect' : 'Select',
                    excludeSemantics: true,
                    onTap: onAvatarTap,
                    child: GestureDetector(
                      onTap: onAvatarTap,
                      child: AnimatedSwitcher(
                        duration: Motion.pick(context, Motion.fast),
                        transitionBuilder: (child, a) => ScaleTransition(scale: a, child: child),
                        child: selected
                            ? Container(
                                key: const ValueKey('check'),
                                width: 44,
                                height: 44,
                                decoration: BoxDecoration(color: context.colors.primary, shape: BoxShape.circle),
                                alignment: Alignment.center,
                                child: HeroIcon(AppIcons.check, size: 22, color: context.colors.onPrimary),
                              )
                            : KeyedSubtree(
                                key: const ValueKey('avatar'),
                                child: Avatar(name: c.name, address: c.address, business: c.business, size: 44),
                              ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                c.name,
                                // Unread is only bold and a dot on screen: say it for TalkBack.
                                semanticsLabel: bold ? 'Unread, ${c.name}' : null,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: context.text.titleMedium?.copyWith(
                                  fontWeight: bold ? FontWeight.w700 : FontWeight.w600,
                                ),
                              ),
                            ),
                            if (c.pinned) ...[
                              HeroIcon(AppIcons.pin, size: 14, color: context.textTertiary),
                              const SizedBox(width: 6),
                            ],
                            Text(
                              Fmt.listTime(c.date),
                              style: context.text.bodySmall?.copyWith(
                                color: bold ? context.colors.primary : context.textTertiary,
                                fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 5),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: summary == null
                                  ? Text(
                                      c.snippet,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: context.text.bodyMedium?.copyWith(
                                        color: bold ? context.colors.onSurface : context.textSecondary,
                                        fontWeight: bold ? FontWeight.w600 : FontWeight.w400,
                                        height: 1.42,
                                      ),
                                    )
                                  // Like an email subject: the gist in one strong line, the message under it.
                                  : Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          summary,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: context.text.bodyMedium?.copyWith(
                                            color: context.colors.onSurface,
                                            fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
                                            height: 1.42,
                                            fontFeatures: const [FontFeature.tabularFigures()],
                                          ),
                                        ),
                                        Text(
                                          c.snippet,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: context.text.bodyMedium?.copyWith(
                                            color: context.textSecondary,
                                            height: 1.42,
                                          ),
                                        ),
                                      ],
                                    ),
                            ),
                            // A fresh OTP gets a copy button here; otherwise the unread dot.
                            _OtpOrDot(conv: c, unread: bold),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Right end of a row's preview line: "⧉ 521 598" while the OTP is still valid (it removes
/// itself when the time is up), else the unread dot. The row keeps its height either way.
class _OtpOrDot extends StatefulWidget {
  const _OtpOrDot({required this.conv, required this.unread});
  final Conversation conv;
  final bool unread;

  @override
  State<_OtpOrDot> createState() => _OtpOrDotState();
}

class _OtpOrDotState extends State<_OtpOrDot> {
  Timer? _expiry;
  bool _copied = false;

  bool get _fresh {
    final at = widget.conv.otpExpiresAt;
    return at != null && DateTime.now().isBefore(at);
  }

  @override
  void initState() {
    super.initState();
    _schedule();
  }

  @override
  void didUpdateWidget(_OtpOrDot old) {
    super.didUpdateWidget(old);
    if (old.conv.otpExpiresAt != widget.conv.otpExpiresAt) _schedule();
  }

  /// Rebuild once when the code expires, so the button goes away on its own.
  void _schedule() {
    _expiry?.cancel();
    final at = widget.conv.otpExpiresAt;
    if (at == null) return;
    final left = at.difference(DateTime.now());
    if (left.isNegative) return;
    _expiry = Timer(left + const Duration(milliseconds: 50), () {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _expiry?.cancel();
    super.dispose();
  }

  Future<void> _copy() async {
    HapticFeedback.mediumImpact();
    // Marked sensitive, so Android hides the code in clipboard previews.
    await Engine.call('copy', {'text': widget.conv.otpDisplay!.replaceAll(' ', ''), 'sensitive': true});
    if (!mounted) return;
    setState(() => _copied = true);
    await Future.delayed(const Duration(milliseconds: 1400));
    if (mounted) setState(() => _copied = false);
  }

  @override
  Widget build(BuildContext context) {
    if (!_fresh) {
      return widget.unread
          ? ExcludeSemantics(
              child: Container(
                margin: const EdgeInsets.only(left: 8, top: 6),
                width: 10,
                height: 10,
                decoration: BoxDecoration(color: context.colors.primary, shape: BoxShape.circle),
              ),
            )
          : const SizedBox.shrink();
    }
    final display = widget.conv.otpDisplay!;
    final fg = _copied ? context.success : context.colors.onSecondaryContainer;
    return Padding(
      padding: const EdgeInsets.only(left: 10),
      child: Semantics(
        button: true,
        label: _copied ? 'Copied' : 'Copy OTP ${display.replaceAll(' ', '').split('').join(' ')}',
        excludeSemantics: true,
        child: Material(
          color: _copied ? context.success.withValues(alpha: 0.15) : context.colors.secondaryContainer,
          borderRadius: BorderRadius.circular(20),
          child: InkWell(
            borderRadius: BorderRadius.circular(20),
            onTap: _copy,
            // 40 dp tall: about the height of the two preview lines, so the row doesn't grow.
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 40),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    HeroIcon(_copied ? AppIcons.check : AppIcons.copy, size: 16, color: fg),
                    const SizedBox(width: 6),
                    AnimatedSwitcher(
                      duration: Motion.pick(context, Motion.fast),
                      child: Text(
                        _copied ? 'Copied' : display,
                        key: ValueKey(_copied),
                        style: context.text.labelLarge?.copyWith(
                          color: fg,
                          fontWeight: FontWeight.w700,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// "Copy OTP 482 913" — pops and shows a tick with "Copied" for a moment.
class OtpChip extends StatefulWidget {
  const OtpChip({super.key, required this.display, required this.code, this.label = 'Copy OTP', this.sensitive = true});
  final String display, code;

  /// "Copy OTP" or "Copy UTR"; OTPs are marked sensitive so the clipboard preview hides them.
  final String label;
  final bool sensitive;

  @override
  State<OtpChip> createState() => _OtpChipState();
}

class _OtpChipState extends State<OtpChip> {
  bool _copied = false;

  Future<void> _copy() async {
    HapticFeedback.mediumImpact();
    await Engine.call('copy', {'text': widget.code, 'sensitive': widget.sensitive});
    setState(() {
      _copied = true;
    });
    await Future.delayed(const Duration(milliseconds: 1600));
    if (mounted) setState(() => _copied = false);
  }

  @override
  Widget build(BuildContext context) => Material(
    color: _copied ? context.success.withValues(alpha: 0.15) : context.colors.secondaryContainer,
    shape: const StadiumBorder(),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: _copy,
      // At least 40dp tall, so it stays easy to hit at the smallest text size.
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 40),
        child: Center(
          widthFactor: 1,
          heightFactor: 1,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: AnimatedSwitcher(
              duration: Motion.pick(context, Motion.fast),
              child: Row(
                key: ValueKey(_copied),
                mainAxisSize: MainAxisSize.min,
                children: [
                  HeroIcon(
                    _copied ? AppIcons.check : AppIcons.copy,
                    size: 18,
                    color: _copied ? context.success : context.colors.onSecondaryContainer,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    _copied ? 'Copied' : '${widget.label}  ${widget.display}',
                    style: context.text.labelLarge?.copyWith(
                      color: _copied ? context.success : context.colors.onSecondaryContainer,
                      fontFeatures: const [FontFeature.tabularFigures()],
                      letterSpacing: _copied ? 0 : 0.5,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
