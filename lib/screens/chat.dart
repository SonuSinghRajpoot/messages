import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_model.dart';
import '../engine.dart';
import '../theme/design.dart';
import '../theme/icons.dart';
import '../theme/motion.dart';
import '../widgets/common.dart';
import '../widgets/link_text.dart';
import '../widgets/keyboard_resync.dart';
import 'home.dart';
import 'inbox.dart';
import 'new_chat.dart';
import '../widgets/expressive.dart';

/// One conversation. Open by [threadId], or by [address] for a new chat.
/// [messageId] + [find] jump to a search hit and highlight it.
class ChatScreen extends StatefulWidget {
  const ChatScreen({super.key, this.threadId = -1, this.address = '', this.draft = '', this.messageId, this.find});
  final int threadId;
  final String address, draft;
  final int? messageId;
  final String? find;

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  Map<String, Object?>? _info;
  List<Message>? _messages;
  List<Sim> _sims = const [];
  int? _subId;
  bool _userPickedSim = false;
  bool _autoMarkRead = true;
  late final TextEditingController _draft = TextEditingController(text: widget.draft);
  final _inputFocus = FocusNode();

  /// Reopens the keyboard on return if you were typing when you left the app.
  bool _wasTyping = false;
  AppLifecycleState? _lastState;
  late final AppLifecycleListener _life = AppLifecycleListener(
    onStateChange: (state) {
      if (_lastState == AppLifecycleState.resumed && state == AppLifecycleState.inactive) {
        _wasTyping = _inputFocus.hasFocus;
      } else if (state == AppLifecycleState.resumed && _wasTyping) {
        _wasTyping = false;
        if (ModalRoute.of(context)?.isCurrent == true) {
          KeyboardResync.expectKeyboard();
          if (!_inputFocus.hasFocus) _inputFocus.requestFocus();
          // Android shows it once the window has focus back (see MainActivity.showKeyboard).
          Engine.call('showKeyboard');
        }
      }
      _lastState = state;
    },
  );
  final _scroll = ScrollController();
  bool _showLatest = false;

  /// Messages playing their exit animation before they are deleted.
  final Set<int> _removing = {};

  /// Messages that arrived (or were sent) while the chat is open: they grow in at the bottom.
  /// Not on first load or when older messages load, so long threads don't animate.
  final Set<int> _arriving = {};
  int _smsVersion = -1;
  bool _sending = false;

  // Find in chat
  bool _finding = false;

  /// Bubbles inside a group whose own time the user tapped to show.
  final Set<int> _timeShown = {};
  final _findCtl = TextEditingController();
  List<int> _hits = const [];
  int _hitIndex = 0;
  final Map<int, GlobalKey> _keys = {};

  int get _threadId => _info?['threadId'] as int? ?? -1;
  String get _address => _info?['address'] as String? ?? widget.address;
  bool get _canReply => _info?['canReply'] == true;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      final show = _scroll.hasClients && _scroll.offset > 400;
      if (show != _showLatest) setState(() => _showLatest = show);
    });
    if (widget.find != null && widget.find!.isNotEmpty) {
      _finding = true;
      _findCtl.text = widget.find!;
    }
    _lastState = WidgetsBinding.instance.lifecycleState;
    _life; // start listening
    _loadInfo();
  }

  Future<void> _loadInfo() async {
    final info = await Engine.map('thread', {'threadId': widget.threadId, 'address': widget.address});
    if (!mounted || info == null) return;
    setState(() {
      _info = info;
      _sims = ((info['sims'] as List?) ?? []).map((e) => Sim(Map<String, Object?>.from(e as Map))).toList();
      _subId ??= info['preferredSubId'] as int?;
    });
    Engine.call('setActiveThread', {'threadId': _threadId});
    await _loadMessages();
  }

  Future<void> _loadMessages() async {
    if (_threadId < 0) return;
    final list = (await Engine.list('messages', {'threadId': _threadId})).map(Message.new).toList();
    if (!mounted) return;
    final first = _messages == null;
    final known = _messages?.map((m) => m.id).toSet();
    final newest = _messages?.isNotEmpty == true ? _messages!.last.date : 0;
    final arrived = known == null
        ? const <int>[]
        : [
            for (final m in list)
              if (!known.contains(m.id) && m.date >= newest) m.id,
          ];
    setState(() {
      _arriving.addAll(arrived);
      _messages = list;
      if (!_userPickedSim && list.isNotEmpty && _sims.any((s) => s.subId == list.last.subId)) {
        _subId = list.last.subId;
      }
    });
    if (arrived.isNotEmpty) {
      Future.delayed(RowTransition.duration, () => _arriving.removeAll(arrived));
    }
    if (_autoMarkRead && list.any((m) => m.incoming)) {
      Engine.call('markThreadRead', {'threadId': _threadId});
    }
    if (first) {
      if (_finding) {
        _runFind(jumpTo: widget.messageId);
      }
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final v = AppScope.of(context).smsVersion;
    if (v != _smsVersion) {
      final had = _smsVersion >= 0;
      _smsVersion = v;
      if (had) _loadMessages();
    }
  }

  @override
  void dispose() {
    Engine.call('setActiveThread', {'threadId': null});
    _life.dispose();
    _inputFocus.dispose();
    _draft.dispose();
    _findCtl.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final text = _draft.text.trim();
    if (text.isEmpty || !_canReply || _sending) return;
    HapticFeedback.lightImpact();
    _sending = true;
    _draft.clear();
    setState(() {});
    try {
      await Engine.call('send', {'address': _address, 'body': text, 'subId': _subId ?? -1});
    } catch (e) {
      if (mounted) {
        // Give the text back so nothing typed is lost (unless a new draft was started).
        if (_draft.text.isEmpty) {
          _draft.text = text;
          _draft.selection = TextSelection.collapsed(offset: text.length);
        }
        showToast(context, "Couldn't send", subtitle: '$e', kind: ToastKind.error);
      }
    }
    _sending = false;
    if (mounted && _scroll.hasClients) {
      final d = Motion.pick(context, Motion.medium);
      if (d == Duration.zero) {
        _scroll.jumpTo(0);
      } else {
        _scroll.animateTo(0, duration: d, curve: Motion.emphasized);
      }
    }
  }

  /// Moves to the next SIM (with two SIMs, a toggle).
  void _switchSim() {
    if (_sims.length < 2) return;
    HapticFeedback.selectionClick();
    final i = _sims.indexWhere((s) => s.subId == _subId);
    setState(() {
      _userPickedSim = true;
      _subId = _sims[(i + 1) % _sims.length].subId;
    });
  }

  /// Plays the row's exit animation first; [_removed] then deletes it, as in the inbox.
  void _delete(Message m) {
    HapticFeedback.lightImpact();
    setState(() => _removing.add(m.id));
  }

  Future<void> _removed(Message m) async {
    setState(() {
      _removing.remove(m.id);
      _messages = _messages?.where((x) => x.id != m.id).toList();
    });
    final ids =
        (await Engine.call<List<Object?>>('deleteMessages', {
          'ids': [m.id],
        }))?.cast<int>() ??
        [];
    if (!mounted) return;
    final group = m.otpCode != null
        ? 'OTP'
        : RegExp('[A-Za-z]').hasMatch(m.address)
        ? 'OTHER'
        : 'PERSONAL';
    showToast(
      context,
      'Message deleted',
      subtitle: AppScope.read(context).binNote(group),
      action: 'Undo',
      onAction: () => Engine.call('restore', {'ids': ids}),
    );
  }

  void _messageActions(Message m) {
    showActionSheet(
      context,
      actions: [
        SheetAction('Select text', AppIcons.textSize, () => _selectText(m)),
        SheetAction('Copy', AppIcons.copy, () {
          Engine.call('copy', {'text': m.body, 'sensitive': m.otpCode != null});
          showToast(context, 'Copied');
        }),
        SheetAction('Forward', AppIcons.forward, () {
          Navigator.push(context, MaterialPageRoute(builder: (_) => NewChatScreen(draft: m.body)));
        }),
        if (m.failed) SheetAction('Retry', AppIcons.restore, () => Engine.call('retry', {'id': m.id, 'subId': _subId})),
        SheetAction('Delete', AppIcons.trash, () => _delete(m), danger: true),
      ],
    );
  }

  /// The whole message in a sheet, selectable, for copying part of it.
  void _selectText(Message m) {
    showModalBottomSheet<void>(
      sheetAnimationStyle: sheetMotion(context),
      context: context,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.75),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Select text', style: ctx.text.titleLarge),
                const SizedBox(height: 4),
                Text(
                  'Press and hold a word, then drag the handles.',
                  style: ctx.text.bodyMedium?.copyWith(color: ctx.textSecondary),
                ),
                const SizedBox(height: 16),
                SelectableText(m.body, style: ctx.text.bodyLarge),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ---------- find in chat ----------

  void _runFind({int? jumpTo}) {
    final q = _findCtl.text.trim().toLowerCase();
    final msgs = _messages ?? const [];
    final hits = q.length < 2
        ? <int>[]
        : [
            for (final m in msgs.reversed)
              if (m.body.toLowerCase().contains(q)) m.id,
          ];
    var idx = 0;
    if (jumpTo != null) {
      final j = hits.indexOf(jumpTo);
      if (j >= 0) idx = j;
    }
    setState(() {
      _hits = hits;
      _hitIndex = idx;
    });
    if (hits.isNotEmpty) _scrollToHit();
  }

  void _scrollToHit() {
    final id = _hits[_hitIndex];
    final msgs = _messages!;
    final pos = msgs.length - 1 - msgs.indexWhere((m) => m.id == id);
    // Rough jump first (the list is lazy), then align exactly once the row is built.
    if (_scroll.hasClients) {
      _scroll.jumpTo((pos * 90.0).clamp(0, _scroll.position.maxScrollExtent));
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = _keys[id]?.currentContext;
      if (ctx != null) {
        Scrollable.ensureVisible(
          ctx,
          alignment: 0.4,
          duration: Motion.pick(context, Motion.medium),
          curve: Motion.emphasized,
        );
      }
    });
  }

  void _stepHit(int d) {
    if (_hits.isEmpty) return;
    HapticFeedback.selectionClick();
    setState(() => _hitIndex = (_hitIndex + d).clamp(0, _hits.length - 1));
    _scrollToHit();
  }

  // ---------- UI ----------

  @override
  Widget build(BuildContext context) {
    final info = _info;
    final name = info?['name'] as String? ?? widget.address;
    final business = info?['business'] == true;
    final pinned = info?['pinned'] == true;
    final msgs = _messages;
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        leading: IconButton(
          tooltip: 'Back',
          icon: HeroIcon(AppIcons.back),
          onPressed: () => Navigator.maybePop(context),
        ),
        title: _finding
            ? TextField(
                controller: _findCtl,
                autofocus: widget.find == null,
                decoration: const InputDecoration(
                  hintText: 'Search in chat',
                  filled: false,
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                ),
                onChanged: (_) => _runFind(),
              )
            : Row(
                children: [
                  Avatar(name: name, address: _address, business: business, size: 38),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.text.titleMedium),
                        if (name != _address && _address.isNotEmpty)
                          Text(_address, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.text.bodySmall),
                      ],
                    ),
                  ),
                ],
              ),
        actions: _finding
            ? [
                // Only once there is something to count (the find bar says "No matches").
                if (_findCtl.text.trim().length >= 2 && _hits.isNotEmpty)
                  Center(child: Text('${_hitIndex + 1}/${_hits.length}', style: context.text.bodySmall)),
                IconButton(
                  tooltip: 'Close search',
                  icon: HeroIcon(AppIcons.close),
                  onPressed: () => setState(() {
                    _finding = false;
                    _hits = const [];
                    _findCtl.clear();
                  }),
                ),
              ]
            : [
                if (!business && _address.isNotEmpty && !(info?['isGroup'] == true))
                  IconButton(
                    tooltip: 'Call',
                    icon: HeroIcon(AppIcons.phone),
                    onPressed: () => Engine.call('dial', {'number': _address}),
                  ),
                ExpressiveMenu(
                  tooltip: 'Chat actions',
                  groups: [
                    [MenuEntry('Search in chat', () => setState(() => _finding = true))],
                    [
                      MenuEntry(
                        pinned ? 'Unpin' : 'Pin',
                        () => Engine.call('togglePin', {'threadId': _threadId}).then((_) => _loadInfo()),
                      ),
                      MenuEntry('Mark as unread', () {
                        _autoMarkRead = false;
                        Engine.call('setActiveThread', {'threadId': null});
                        Engine.call('markThreadUnread', {'threadId': _threadId});
                        Navigator.maybePop(context);
                      }),
                      MenuEntry(business ? 'Copy sender ID' : 'Copy number', () {
                        Engine.call('copy', {'text': _address});
                        showToast(context, 'Copied');
                      }),
                    ],
                    // Overrides OTP auto-delete and missed-call clean-up for this sender.
                    if (!(info?['isGroup'] == true) && _address.isNotEmpty)
                      [
                        MenuEntry('Never auto-delete', checked: info?['kept'] == true, () {
                          final keep = info?['kept'] != true;
                          AppScope.read(context)
                              .setKeep(address: _address, name: name, keep: keep)
                              .then((_) => _loadInfo());
                          showToast(context, keep ? 'Never auto-deleted' : 'Auto-delete applies again');
                        }),
                      ],
                  ],
                ),
              ],
      ),
      body: Column(
        children: [
          Expanded(
            child: Stack(
              children: [
                Positioned.fill(
                  child: msgs == null
                      ? (info != null && _threadId < 0
                            ? EmptyState(icon: AppIcons.chats, title: 'No messages yet', body: 'Say hello to $name.')
                            : const DelayedProgress())
                      : msgs.isEmpty
                      ? EmptyState(icon: AppIcons.chats, title: 'No messages yet', body: 'Say hello to $name.')
                      : ListView.builder(
                          controller: _scroll,
                          reverse: true,
                          padding: const EdgeInsets.fromLTRB(AppDesign.screenH, 8, AppDesign.screenH, 8),
                          itemCount: msgs.length,
                          itemBuilder: (context, i) {
                            final idx = msgs.length - 1 - i;
                            final m = msgs[idx];
                            final prev = idx > 0 ? msgs[idx - 1] : null;
                            final showDay = prev == null || !Fmt.sameDay(prev.date, m.date);
                            final next = idx < msgs.length - 1 ? msgs[idx + 1] : null;
                            final joinTop = !showDay && _sameGroup(prev, m);
                            final joinBottom = next != null && Fmt.sameDay(m.date, next.date) && _sameGroup(m, next);
                            final key = _keys.putIfAbsent(m.id, GlobalKey.new);
                            return Column(
                              key: key,
                              children: [
                                if (showDay)
                                  Padding(
                                    padding: const EdgeInsets.symmetric(vertical: 14),
                                    child: Text(
                                      Fmt.dayHeader(m.date),
                                      style: context.text.labelMedium?.copyWith(color: context.textSecondary),
                                    ),
                                  ),
                                RowTransition(
                                  removing: _removing.contains(m.id),
                                  appearing: _arriving.contains(m.id),
                                  onRemoved: () => _removed(m),
                                  child: _Bubble(
                                    message: m,
                                    sims: _sims,
                                    find: _finding ? _findCtl.text : null,
                                    current: _hits.isNotEmpty && _hits[_hitIndex] == m.id,
                                    joinTop: joinTop,
                                    joinBottom: joinBottom,
                                    showTime: !joinBottom || _timeShown.contains(m.id),
                                    onTap: () => setState(
                                      () => _timeShown.contains(m.id) ? _timeShown.remove(m.id) : _timeShown.add(m.id),
                                    ),
                                    onLongPress: () => _messageActions(m),
                                    onRetry: () => Engine.call('retry', {'id': m.id, 'subId': _subId}),
                                  ),
                                ),
                              ],
                            );
                          },
                        ),
                ),
                // Back to the newest message after scrolling up or jumping to an older search hit.
                Positioned(
                  right: AppDesign.screenH,
                  bottom: 12,
                  child: AnimatedScale(
                    scale: _showLatest ? 1 : 0,
                    duration: Motion.pick(context, Motion.fast),
                    curve: Motion.emphasized,
                    child: FloatingActionButton.small(
                      heroTag: null,
                      tooltip: 'Latest messages',
                      elevation: 2,
                      onPressed: () {
                        final d = Motion.pick(context, Motion.medium);
                        if (d == Duration.zero) {
                          _scroll.jumpTo(0);
                        } else {
                          _scroll.animateTo(0, duration: d, curve: Motion.emphasized);
                        }
                      },
                      child: HeroIcon(AppIcons.chevronDown, size: 20),
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (_finding)
            _FindBar(
              count: _hits.length,
              onOlder: _hitIndex < _hits.length - 1 ? () => _stepHit(1) : null,
              onNewer: _hitIndex > 0 ? () => _stepHit(-1) : null,
            )
          else if (info == null)
            const SizedBox(height: 72)
          else if (_canReply)
            _Composer(
              controller: _draft,
              focusNode: _inputFocus,
              sim: _sims.length > 1 ? _sims.firstWhere((s) => s.subId == _subId, orElse: () => _sims.first) : null,
              onSwitchSim: _switchSim,
              onSend: _send,
            )
          else
            _NoReplyBar(group: info['isGroup'] == true, unpaidBills: info['unpaidBills'] as int? ?? 0),
        ],
      ),
    );
  }
}

/// Messages from the same side within 5 minutes form a group: tight spacing, joined corners,
/// one time line under the last. A failed or sending message always stands alone.
bool _sameGroup(Message? a, Message b) =>
    a != null &&
    a.incoming == b.incoming &&
    (b.date - a.date).abs() < 5 * 60 * 1000 &&
    !a.failed &&
    !b.failed &&
    !a.pending &&
    !b.pending &&
    !a.scam &&
    !b.scam;

class _Bubble extends StatelessWidget {
  const _Bubble({
    required this.message,
    required this.sims,
    required this.onLongPress,
    required this.onRetry,
    required this.onTap,
    this.find,
    this.current = false,
    this.joinTop = false,
    this.joinBottom = false,
    this.showTime = true,
  });
  final Message message;
  final List<Sim> sims;
  final VoidCallback onLongPress, onRetry, onTap;
  final String? find;
  final bool current;

  /// Part of a group with the message above / below: the corners facing it are small.
  final bool joinTop, joinBottom;

  /// The time line under the bubble: the last of a group, or one the user tapped.
  final bool showTime;

  static const _big = Radius.circular(20);
  static const _small = Radius.circular(6);

  @override
  Widget build(BuildContext context) {
    final m = message;
    final mine = !m.incoming;
    // Tonal bubbles, as in Google Messages: pale blue for yours, soft grey for theirs, no borders.
    final bg = m.scam
        ? context.colors.errorContainer
        : mine
        ? context.colors.primaryContainer
        : receivedBubble(context);
    final fg = m.scam
        ? context.colors.onErrorContainer
        : mine
        ? context.colors.onPrimaryContainer
        : context.colors.onSurface;
    // Corners on the sender's side tighten where the bubble meets its group neighbour.
    final top = joinTop ? _small : _big;
    final bottom = joinBottom ? _small : _big;
    final status = mine
        ? m.failed
              ? 'Not sent · Tap to retry'
              : m.pending
              ? 'Sending…'
              : m.delivered
              ? 'Delivered'
              : 'Sent'
        : null;
    final sim = sims.length > 1 ? sims.where((s) => s.subId == m.subId).firstOrNull : null;
    final style = context.text.bodyLarge?.copyWith(color: fg, height: 1.4, fontWeight: FontWeight.w400);

    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.8),
        child: Padding(
          padding: EdgeInsets.only(top: joinTop ? 1 : 4, bottom: joinBottom ? 1 : 4),
          child: Column(
            crossAxisAlignment: mine ? CrossAxisAlignment.end : CrossAxisAlignment.start,
            children: [
              Semantics(
                button: m.failed,
                onTapHint: m.failed ? 'Retry sending message' : null,
                onLongPressHint: 'Message actions',
                child: GestureDetector(
                  onLongPress: onLongPress,
                  onTap: m.failed ? onRetry : onTap,
                  child: _bubbleBox(
                    context,
                    decoration: BoxDecoration(
                      color: bg,
                      borderRadius: BorderRadius.only(
                        topLeft: mine ? _big : top,
                        bottomLeft: mine ? _big : bottom,
                        topRight: mine ? top : _big,
                        bottomRight: mine ? bottom : _big,
                      ),
                      // Only the search hit being shown gets an outline.
                      border: current ? Border.all(color: context.colors.primary, width: 2) : null,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (m.scam) ...[
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              HeroIcon(AppIcons.warning, size: 18, color: fg),
                              const SizedBox(width: 6),
                              Text('This looks like a scam', style: context.text.labelLarge?.copyWith(color: fg)),
                            ],
                          ),
                          const SizedBox(height: 6),
                        ],
                        // Plain text, so a long-press anywhere opens the actions (with "Select text").
                        if (find != null && find!.trim().length >= 2)
                          Highlighted(m.body, terms: [find!], style: style)
                        else
                        // Scam messages keep links off (SPEC §11); others are tappable.
                        if (m.scam)
                          Text(m.body, style: style)
                        else
                          LinkText(m.body, style: style, linkColor: mine ? fg : context.colors.primary),
                      ],
                    ),
                  ),
                ),
              ),
              if (m.otpCode != null)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: OtpChip(display: m.otpDisplay ?? m.otpCode!, code: m.otpCode!),
                ),
              // The reference banks and merchants ask for in a dispute or refund.
              if (m.utr != null)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: OtpChip(label: 'Copy UTR', display: m.utr!, code: m.utr!, sensitive: false),
                ),
              if (showTime)
                Padding(
                  padding: const EdgeInsets.fromLTRB(6, 4, 6, 2),
                  child: Text(
                    [Fmt.time(m.date), ?sim?.shortName, ?status].join(' · '),
                    style: context.text.bodySmall?.copyWith(
                      color: m.failed ? context.danger : context.textTertiary,
                      fontSize: 11,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// Avoids allocating an implicit animation controller per bubble during normal chat scrolling;
  /// only animates border transitions when stepping through find-in-chat hits.
  Widget _bubbleBox(BuildContext context, {required BoxDecoration decoration, required Widget child}) {
    const padding = EdgeInsets.fromLTRB(14, 10, 14, 10);
    if (find == null) return Container(padding: padding, decoration: decoration, child: child);
    return AnimatedContainer(
      duration: Motion.pick(context, Motion.medium),
      padding: padding,
      decoration: decoration,
      child: child,
    );
  }
}

class _Composer extends StatefulWidget {
  const _Composer({
    required this.controller,
    required this.focusNode,
    required this.sim,
    required this.onSwitchSim,
    required this.onSend,
  });
  final TextEditingController controller;
  final FocusNode focusNode;

  /// The SIM this message will go from; null with a single SIM.
  final Sim? sim;
  final VoidCallback onSwitchSim, onSend;

  @override
  State<_Composer> createState() => _ComposerState();
}

class _ComposerState extends State<_Composer> {
  int _switches = 0;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_changed);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_changed);
    super.dispose();
  }

  void _changed() => setState(() {});

  @override
  Widget build(BuildContext context) {
    final has = widget.controller.text.trim().isNotEmpty;
    final sim = widget.sim;
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(AppDesign.screenH, 6, AppDesign.screenH, 10),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Which SIM sends. The whole pill is one button: tap to switch to the other SIM.
            if (sim != null)
              Padding(
                padding: const EdgeInsets.only(left: 4, bottom: 6),
                child: Semantics(
                  button: true,
                  label: 'Sending from ${sim.fullName}. Double-tap to switch SIM',
                  excludeSemantics: true,
                  child: Material(
                    color: context.colors.primary.withValues(alpha: context.isDark ? 0.16 : 0.08),
                    borderRadius: BorderRadius.circular(AppDesign.buttonRadius),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(AppDesign.buttonRadius),
                      onTap: () {
                        setState(() => _switches++);
                        widget.onSwitchSim();
                      },
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(10, 6, 10, 6),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            HeroIcon(AppIcons.sim, size: 16, color: context.colors.primary),
                            const SizedBox(width: 6),
                            // The pill resizes smoothly to the new name and cross-fades it.
                            AnimatedSize(
                              duration: Motion.pick(context, Motion.medium),
                              curve: Motion.emphasized,
                              alignment: Alignment.centerLeft,
                              child: AnimatedSwitcher(
                                duration: Motion.pick(context, Motion.fast),
                                child: Text(
                                  sim.fullName,
                                  key: ValueKey(sim.subId),
                                  style: context.text.labelLarge?.copyWith(color: context.colors.primary),
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            // The arrows turn half a circle with each switch.
                            AnimatedRotation(
                              turns: _switches / 2,
                              duration: Motion.pick(context, Motion.medium),
                              curve: Motion.emphasized,
                              child: HeroIcon(AppIcons.swap, size: 14, color: context.colors.primary),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: TextField(
                    controller: widget.controller,
                    focusNode: widget.focusNode,
                    minLines: 1,
                    maxLines: 6,
                    textCapitalization: TextCapitalization.sentences,
                    keyboardType: TextInputType.multiline,
                    style: context.text.bodyLarge?.copyWith(fontWeight: FontWeight.w400),
                    decoration: InputDecoration(
                      hintText: 'Message',
                      // Filled pill with no outline, in the received-bubble grey.
                      filled: true,
                      fillColor: receivedBubble(context),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(AppDesign.pillRadius),
                        borderSide: BorderSide.none,
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(AppDesign.pillRadius),
                        borderSide: BorderSide.none,
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(AppDesign.pillRadius),
                        borderSide: BorderSide.none,
                      ),
                      contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                // Standard filled icon button: its enabled/disabled colours animate on their own.
                IconButton.filled(
                  onPressed: has ? widget.onSend : null,
                  iconSize: 22,
                  style: IconButton.styleFrom(minimumSize: const Size(52, 52)),
                  tooltip: 'Send',
                  icon: HeroIcon(AppIcons.send, size: 22, color: has ? context.colors.onPrimary : context.textTertiary),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _NoReplyBar extends StatelessWidget {
  const _NoReplyBar({required this.group, required this.unpaidBills});
  final bool group;
  final int unpaidBills;

  /// A plain note in the composer's place (not a card: there is nothing to do here), with a
  /// "Bills (n) ›" link when this sender has unpaid bills.
  @override
  Widget build(BuildContext context) {
    final note = group ? "Group messages can't be sent here" : "This sender can't receive replies";
    final muted = context.text.bodySmall?.copyWith(color: context.textSecondary);
    return SafeArea(
      top: false,
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(top: BorderSide(color: context.border)),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppDesign.screenH, vertical: 4),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Wrap(
              alignment: WrapAlignment.center,
              runAlignment: WrapAlignment.center, // centred in the 48 dp bar
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 4,
              children: [
                HeroIcon(AppIcons.info, size: 16, color: context.textSecondary),
                Text(note, style: muted, textAlign: TextAlign.center),
                if (unpaidBills > 0) ...[
                  Text('·', style: muted),
                  Semantics(
                    button: true,
                    label: 'Open Bills, $unpaidBills unpaid',
                    excludeSemantics: true,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(8),
                      onTap: () {
                        Navigator.popUntil(context, (r) => r.isFirst);
                        HomeScreen.selectTab(HomeTab.bills);
                      },
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 48),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                'Bills ($unpaidBills)',
                                style: context.text.labelLarge?.copyWith(color: context.colors.primary),
                              ),
                              HeroIcon(AppIcons.chevronRight, size: 14, color: context.colors.primary),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _FindBar extends StatelessWidget {
  const _FindBar({required this.count, this.onOlder, this.onNewer});
  final int count;
  final VoidCallback? onOlder, onNewer;

  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(AppDesign.screenH, 6, AppDesign.screenH, 10),
      child: Row(
        children: [
          Text(count == 0 ? 'No matches' : '$count matches', style: context.text.bodyMedium),
          const Spacer(),
          IconButton.filledTonal(tooltip: 'Older match', onPressed: onOlder, icon: HeroIcon(AppIcons.chevronUp)),
          const SizedBox(width: 8),
          IconButton.filledTonal(tooltip: 'Newer match', onPressed: onNewer, icon: HeroIcon(AppIcons.chevronDown)),
        ],
      ),
    ),
  );
}

/// Soft grey for received bubbles and the message box: a faint tint of the text colour over the
/// page, so it works in light, dark and wallpaper colours.
Color receivedBubble(BuildContext context) =>
    Color.alphaBlend(context.colors.onSurface.withValues(alpha: context.isDark ? 0.10 : 0.06), context.colors.surface);
