import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';

import 'engine.dart';

/// App-wide state mirrored from the engine. Screens listen with [AppScope.of].
class AppModel extends ChangeNotifier {
  Map<String, Object?> state = const {};
  Map<String, Object?> settings = const {};
  List<Conversation>? conversations;

  /// False while [conversations] holds the saved snapshot or only the newest page.
  bool conversationsComplete = false;
  Map<String, int> _snapshotUnread = const {};

  static const _snapshotRows = 60;
  static const _firstPage = 40;

  /// Conversations shown under [chip]. All hides spam.
  static List<Conversation> inChip(List<Conversation> all, InboxChip chip) => switch (chip.category) {
    null => all.where((c) => c.category != Category.SPAM).toList(),
    final cat => all.where((c) => c.category == cat).toList(),
  };

  /// Conversations under a chip key: a built-in chip's name or a custom chip's key.
  List<Conversation> inChipKey(List<Conversation> all, String key) {
    final custom = chipPrefs.customOf(key);
    if (custom == null) {
      return inChip(all, InboxChip.values.firstWhere((c) => c.name == key, orElse: () => InboxChip.ALL));
    }
    final senders = {for (final s in custom.senders) s.toLowerCase()};
    final threads = _customThreads[custom.id] ?? const <int>{};
    return all
        .where(
          (c) =>
              c.category != Category.SPAM &&
              (senders.contains(c.address.toLowerCase()) || threads.contains(c.threadId)),
        )
        .toList();
  }

  /// Unread count for a chip key (built-in or custom).
  int unreadInKey(String key) {
    final builtIn = InboxChip.values.where((c) => c.name == key).firstOrNull;
    if (builtIn != null) return unreadIn(builtIn);
    final all = conversations;
    return all == null ? 0 : inChipKey(all, key).where((c) => c.unread).length;
  }

  /// Threads whose messages match each custom chip's keywords (by chip id), from the search index.
  Map<String, Set<int>> _customThreads = const {};

  Future<void> refreshCustomThreads() async {
    final next = <String, Set<int>>{};
    for (final c in chipPrefs.custom) {
      if (c.keywords.isEmpty) continue;
      try {
        final ids = await Engine.call<List<Object?>>('chipThreads', {'keywords': c.keywords});
        next[c.id] = {for (final i in ids ?? const []) (i as num).toInt()};
      } catch (_) {}
    }
    _customThreads = next;
    notifyListeners();
  }

  ChipPrefs get chipPrefs => ChipPrefs.fromJson(settings['chipPrefs'] as String?, chipOrder);

  Future<void> setChipPrefs(ChipPrefs p) async {
    await set('chipPrefs', p.toJson());
    await refreshCustomThreads();
  }

  /// Senders whose messages are never auto-deleted ({key, name}).
  List<Map<String, Object?>> get keepSenders =>
      ((settings['keepSenders'] as List?) ?? const []).map((e) => Map<String, Object?>.from(e as Map)).toList();

  /// Sets "Never auto-delete" for a chat's sender ([address]) or a saved sender ([key]).
  Future<void> setKeep({String? address, String? key, String name = '', required bool keep}) async {
    settings = await Engine.map('setKeep', {'address': address, 'key': key, 'name': name, 'keep': keep}) ?? settings;
    notifyListeners();
  }

  /// This app's version ("1.0.0"), read once at launch.
  String appVersion = '';

  /// Months paid bills are kept; 0 = forever.
  int get keepPaidMonths => (settings['keepPaidMonths'] as num?)?.toInt() ?? 0;

  /// Unread count for a chip; from the snapshot until the full list has loaded.
  int unreadIn(InboxChip chip) {
    final all = conversations;
    if (all == null) return 0;
    if (!conversationsComplete) return _snapshotUnread[chip.name] ?? 0;
    return inChip(all, chip).where((c) => c.unread).length;
  }

  List<Bill> bills = const [];

  /// Cards and accounts bills come from, with their saved names and settings.
  List<Account> accounts = const [];

  /// The user's name for a card or account seen in a message (auto-debits, balances), if any.
  String? accountName(String? bank, String? account) => Account.nameFor(accounts, bank, account);
  double? scanProgress;
  bool loaded = false;
  int _version = 0;

  /// Bumps on every SMS database change; open screens reload when it changes.
  int get smsVersion => _version;

  final _nav = StreamController<Map<String, Object?>>.broadcast();
  Stream<Map<String, Object?>> get navRequests => _nav.stream;
  StreamSubscription<EngineEvent>? _sub;

  bool get isDefault => state['isDefault'] == true;
  bool get onboardingDone => settings['onboardingDone'] == true;
  bool get appLock => settings['appLock'] == true;
  String get themeMode => settings['themeMode'] as String? ?? 'SYSTEM';
  int get fontStep => (settings['fontStep'] as num?)?.toInt() ?? 0;

  /// How the paid bills list is grouped: 'MONTH' or 'CARD' (remembered).
  String get paidView => settings['paidView'] as String? ?? 'MONTH';

  /// Transactions chip shows every transaction in date order (remembered).
  bool get txnList => settings['txnView'] == 'LIST';

  /// Text scale for each font step, -3..+3. Step 0 is the app's normal size.
  static const fontScales = {-3: 0.85, -2: 0.9, -1: 0.95, 0: 1.0, 1: 1.1, 2: 1.2, 3: 1.3};
  double get fontScale => fontScales[fontStep] ?? 1.0;

  /// Shows a size immediately while the slider moves, before it is saved.
  void previewFontStep(int step) {
    settings = {...settings, 'fontStep': step};
    notifyListeners();
  }

  bool get wallpaperColors => settings['colorSource'] == 'WALLPAPER';
  int? get wallpaperSeed => state['wallpaperSeed'] as int?;

  /// Android's colour roles for "light" and "dark" (see AppTheme.wallpaperScheme).
  Map<String, Object?> systemColors(String mode) =>
      Map<String, Object?>.from(((state['systemColors'] as Map?)?[mode] as Map?) ?? const {});

  /// Samsung's Colour palette is off, so Android's colours aren't from the wallpaper.
  bool get paletteOff => state['paletteOff'] == true;

  /// The wallpaper's own main colour, read directly.
  int? get wallpaperColor => state['wallpaperColor'] as int?;

  /// Android's Colour contrast setting: 0 standard, 0.5 medium, 1 high.
  double get contrast => (state['contrast'] as num?)?.toDouble() ?? 0;

  List<InboxChip> get chipOrder {
    final names = (settings['chipOrder'] as List?)?.cast<String>();
    if (names == null || names.isEmpty) return InboxChip.values;
    return names
        .map((n) => InboxChip.values.firstWhere((c) => c.name == n, orElse: () => InboxChip.ALL))
        .toSet()
        .toList();
  }

  List<Bill> get unpaidBills => bills.where((b) => !b.isPaid).toList();

  /// Bills overdue or due within 7 days (inbox card and tab badge).
  // Bills the user marked as paid by auto-pay need no nudge.
  List<Bill> get billsDueSoon =>
      bills.where((b) => !b.isPaid && !b.autoPaySet && b.daysUntil <= 7).toList()
        ..sort((a, b) => a.dueEpochDay.compareTo(b.dueEpochDay));

  /// Launch order: saved snapshot (no SMS query) → newest page → full list → background work.
  Future<void> start({VoidCallback? onReady}) async {
    _sub = Engine.events.listen(_onEvent);
    final snapshot = Engine.call<String>('snapshot').catchError((_) => null);
    try {
      // Bills too, so the "due soon" card is there on the first frame and doesn't push the list down.
      await Future.wait([refreshState(), refreshSettings(), refreshBills()]).timeout(const Duration(seconds: 2));
      _applySnapshot(await snapshot);
    } catch (_) {
      // Draw anyway with defaults rather than keep the launch screen up.
    }
    loaded = true;
    perfMark('state + settings + bills ready');
    unawaited(refreshCustomThreads());
    unawaited(
      Engine.call<String>('appVersion')
          .then((v) {
            appVersion = v ?? '';
            notifyListeners();
          })
          .catchError((_) {}),
    );
    notifyListeners();
    onReady?.call();
    final nav = await Engine.map('consumeNav');
    if (nav != null) _nav.add(nav);
    if (conversations == null) await refreshConversations(limit: _firstPage);
    await refreshConversations();
    scanProgress = await Engine.call<double>('scanState');
    notifyListeners();
    // Search index catch-up last, so it never competes with the first screen.
    Future.delayed(const Duration(seconds: 1), () => Engine.call('syncSearch'));
  }

  void _applySnapshot(String? json) {
    if (json == null || json.isEmpty) return;
    // Only show saved messages if the app can still read SMS; otherwise drop them.
    if (state['sms'] != true || !onboardingDone) {
      Engine.call('clearSnapshot');
      return;
    }
    try {
      final data = jsonDecode(json) as Map<String, Object?>;
      if (data['v'] != 1) return;
      conversations = (data['rows'] as List).map((r) => Conversation(Map<String, Object?>.from(r as Map))).toList();
      _snapshotUnread = Map<String, int>.from(data['unread'] as Map);
      perfMark('snapshot applied (${conversations!.length})');
    } catch (_) {
      conversations = null;
    }
  }

  void _saveSnapshot() {
    final all = conversations;
    if (all == null || !conversationsComplete) return;
    final json = jsonEncode({
      'v': 1,
      'rows': [for (final c in all.take(_snapshotRows)) c.toMap()],
      'unread': {for (final chip in InboxChip.values) chip.name: unreadIn(chip)},
    });
    Engine.call('saveSnapshot', {'json': json});
  }

  void _onEvent(EngineEvent e) {
    switch (e.type) {
      case 'sms':
        _version++;
        refreshConversations();
        if (chipPrefs.custom.isNotEmpty) refreshCustomThreads();
      case 'bills':
        refreshBills();
      case 'settings':
        refreshSettings();
      case 'scan':
        scanProgress = (e.data as num?)?.toDouble();
        notifyListeners();
      case 'nav':
        _nav.add(Map<String, Object?>.from(e.data as Map));
    }
  }

  Future<void> refreshState() async {
    state = await Engine.map('state') ?? const {};
    notifyListeners();
  }

  Future<void> refreshSettings() async {
    settings = await Engine.map('settings') ?? const {};
    notifyListeners();
  }

  Future<void> refreshConversations({int? limit}) async {
    try {
      final rows = (await Engine.list(
        'conversations',
        limit == null ? null : {'limit': limit},
      )).map(Conversation.new).toList();
      // A first page never replaces a list that is already complete.
      if (limit != null && conversationsComplete) return;
      conversations = rows;
      if (limit == null) conversationsComplete = true;
      perfMark('conversations received (${rows.length}${limit != null ? ', first page' : ''})');
    } catch (_) {
      conversations ??= const [];
    }
    notifyListeners();
    if (limit == null) _saveSnapshot();
  }

  /// Removes a conversation from the list right away (the engine's refresh follows).
  void removeLocally(int threadId) {
    final all = conversations;
    if (all == null) return;
    conversations = all.where((c) => c.threadId != threadId).toList();
    notifyListeners();
  }

  /// "In recycle bin for N days" for something deleted from [group] (PERSONAL, OTP or OTHER).
  String binNote(String group) {
    final days = ((settings['binDays'] as Map?)?[group] as num?)?.toInt() ?? (group == 'OTP' ? 1 : 7);
    return 'In recycle bin for $days ${days == 1 ? 'day' : 'days'}';
  }

  static String binGroupOf(Category c) => switch (c) {
    Category.PERSONAL => 'PERSONAL',
    Category.OTP => 'OTP',
    _ => 'OTHER',
  };

  Future<void> refreshBills() async {
    try {
      final r = await Future.wait([Engine.list('bills'), Engine.list('accounts')]);
      bills = r[0].map(Bill.new).toList();
      accounts = r[1].map(Account.new).toList();
    } catch (_) {}
    notifyListeners();
  }

  Future<void> set(String key, Object? value) async {
    settings = await Engine.map('setSetting', {'key': key, 'value': value}) ?? settings;
    notifyListeners();
  }

  @override
  void dispose() {
    _sub?.cancel();
    _nav.close();
    super.dispose();
  }
}

class AppScope extends InheritedNotifier<AppModel> {
  const AppScope({super.key, required AppModel model, required super.child}) : super(notifier: model);

  static AppModel of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<AppScope>()!.notifier!;

  /// Read without subscribing to changes.
  static AppModel read(BuildContext context) => context.getInheritedWidgetOfExactType<AppScope>()!.notifier!;
}
