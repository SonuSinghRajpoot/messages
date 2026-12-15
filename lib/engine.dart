import 'dart:convert';
import 'dart:async';

import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

/// Talks to the Kotlin engine (android/app/src/main/kotlin/com/mysms/app/bridge/Bridge.kt).
/// Launch timing mark, logged by Kotlin under the MySmsPerf tag.
void perfMark(String name) => Engine.call('perf', {'name': name}).catchError((_) => null);

class Engine {
  Engine._();
  static const _methods = MethodChannel('mysms/engine');
  static const _events = EventChannel('mysms/events');

  static final Stream<EngineEvent> events = _events.receiveBroadcastStream().map((e) {
    final m = Map<String, Object?>.from(e as Map);
    return EngineEvent(m['type'] as String, m['data']);
  }).asBroadcastStream();

  static Future<T?> call<T>(String method, [Map<String, Object?>? args]) => _methods.invokeMethod<T>(method, args);

  static Future<List<Map<String, Object?>>> list(String method, [Map<String, Object?>? args]) async {
    final r = await _methods.invokeMethod<List<Object?>>(method, args);
    return (r ?? const []).map((e) => Map<String, Object?>.from(e as Map)).toList();
  }

  static Future<Map<String, Object?>?> map(String method, [Map<String, Object?>? args]) async {
    final r = await _methods.invokeMethod<Map<Object?, Object?>>(method, args);
    return r == null ? null : Map<String, Object?>.from(r);
  }
}

class EngineEvent {
  const EngineEvent(this.type, this.data);
  final String type;
  final Object? data;
}

// ---------------- models ----------------

enum Category { PERSONAL, TRANSACTIONS, OTP, BILLS, UPDATES, OFFERS, SPAM }

extension CategoryLabel on Category {
  String get label => switch (this) {
    Category.PERSONAL => 'Personal',
    Category.TRANSACTIONS => 'Transactions',
    Category.OTP => 'OTP',
    Category.BILLS => 'Bills',
    Category.UPDATES => 'Updates',
    Category.OFFERS => 'Offers',
    Category.SPAM => 'Spam',
  };
}

Category categoryOf(Object? name) => Category.values.firstWhere((c) => c.name == name, orElse: () => Category.PERSONAL);

/// Inbox chips, in the engine's default order.
enum InboxChip { ALL, PERSONAL, TRANSACTIONS, OTP, BILLS, UPDATES, OFFERS, SPAM }

extension InboxChipX on InboxChip {
  String get label => this == InboxChip.ALL ? 'All' : category!.label;
  Category? get category => this == InboxChip.ALL ? null : Category.values.byName(name);
}

class Conversation {
  Conversation(Map<String, Object?> m)
    : threadId = m['threadId'] as int,
      address = m['address'] as String? ?? '',
      name = m['name'] as String? ?? '',
      snippet = m['snippet'] as String? ?? '',
      date = m['date'] as int? ?? 0,
      unread = m['unread'] == true,
      pinned = m['pinned'] == true,
      category = categoryOf(m['category']),
      business = m['business'] == true,
      otpDisplay = m['otpDisplay'] as String?,
      otpMerchant = m['otpMerchant'] as String?,
      otpValidMin = m['otpValidMin'] as int?,
      summary = m['summary'] as String?;

  final int threadId;
  final String address, name, snippet;
  final int date;
  final bool unread, pinned, business;
  final Category category;
  final String? otpDisplay, otpMerchant;

  /// Bold one-line gist for messages the app understands ("₹2,194.86 refund · Zepto"), like an
  /// email subject; null for others, which show a two-line preview instead.
  final String? summary;

  /// How long the OTP says it is valid, in minutes (null when the message doesn't say).
  final int? otpValidMin;

  /// When the inbox stops offering to copy the OTP: its stated validity, else 10 minutes,
  /// at most 30. Null when the latest message has no OTP.
  DateTime? get otpExpiresAt => otpDisplay == null
      ? null
      : DateTime.fromMillisecondsSinceEpoch(date).add(Duration(minutes: (otpValidMin ?? 10).clamp(1, 30)));

  /// Same shape the engine sends, for the saved inbox snapshot.
  Map<String, Object?> toMap() => {
    'threadId': threadId,
    'address': address,
    'name': name,
    'snippet': snippet,
    'date': date,
    'unread': unread,
    'pinned': pinned,
    'category': category.name,
    'business': business,
    'otpDisplay': otpDisplay,
    'otpMerchant': otpMerchant,
    'otpValidMin': otpValidMin,
  };
}

class Message {
  Message(Map<String, Object?> m)
    : id = m['id'] as int,
      threadId = m['threadId'] as int? ?? 0,
      address = m['address'] as String? ?? '',
      body = m['body'] as String? ?? '',
      date = m['date'] as int? ?? 0,
      incoming = m['incoming'] == true,
      failed = m['failed'] == true,
      pending = m['pending'] == true,
      delivered = m['delivered'] == true,
      subId = m['subId'] as int? ?? -1,
      otpCode = m['otpCode'] as String?,
      otpDisplay = m['otpDisplay'] as String?,
      utr = m['utr'] as String?,
      txnStatus = m['txnStatus'] as String?,
      scam = m['scam'] == true;

  final int id, threadId, date, subId;
  final String address, body;
  final bool incoming, failed, pending, delivered, scam;
  final String? otpCode, otpDisplay;

  /// UPI reference / UTR of a transaction message, and SUCCESS / FAILED / PENDING.
  final String? utr, txnStatus;
}

class Sim {
  Sim(Map<String, Object?> m)
    : subId = m['subId'] as int,
      label = m['label'] as String? ?? 'SIM',
      carrier = m['carrier'] as String? ?? '',
      name = (m['name'] as String? ?? '').trim();
  final int subId;

  /// "SIM 1"; [name] is the name set in Android's SIM settings; [carrier] the network.
  final String label, carrier, name;

  /// "SIM 1 · Jio", or just "SIM 1" when Android has no name for it.
  String get fullName => name.isEmpty ? label : '$label · $name';

  /// The Android SIM name, else "SIM 1" (short, for message details).
  String get shortName => name.isEmpty ? label : name;

  /// Slot number only, e.g. "1".
  String get number => label.replaceAll(RegExp(r'[^0-9]'), '');
}

enum BillRepeat { NONE, MONTHLY, QUARTERLY, YEARLY }

extension BillRepeatLabel on BillRepeat {
  String get label => switch (this) {
    BillRepeat.NONE => 'Once',
    BillRepeat.MONTHLY => 'Monthly',
    BillRepeat.QUARTERLY => 'Quarterly',
    BillRepeat.YEARLY => 'Yearly',
  };
}

/// "Credit card", "Loan EMI", … for a bill kind.
String billKindLabel(String kind) => switch (kind) {
  'CREDIT_CARD' => 'Credit card',
  'LOAN' => 'Loan EMI',
  'ELECTRICITY' => 'Electricity',
  'MOBILE' => 'Mobile',
  'BROADBAND' => 'Broadband',
  'INSURANCE' => 'Insurance',
  _ => 'Bill',
};

/// Biller without the kind the second line already shows ("HDFC Bank", not "HDFC Bank Credit Card").
String shortBiller(String biller, {bool manual = false}) {
  if (manual) return biller;
  final stripped = biller.replaceFirst(RegExp(r'\s+(credit card|loan emi|insurance)$', caseSensitive: false), '');
  return stripped.trim().isEmpty ? biller : stripped;
}

/// When a card or account's bills remind.
enum AccountReminder {
  DEFAULT('Default'),
  DAYS_3('3 days before'),
  DAY_1('1 day before'),
  DUE_DAY('On the due day'),
  OFF('Off');

  const AccountReminder(this.label);
  final String label;
}

/// A card or account bills come from, with what the user set for it (Settings → Cards & accounts).
class Account {
  Account(Map<String, Object?> m)
    : key = m['key'] as String,
      biller = m['biller'] as String? ?? '',
      kind = m['kind'] as String? ?? 'OTHER',
      manual = m['manual'] == true,
      accountRef = m['accountRef'] as String?,
      lastAmount = (m['lastAmount'] as num?)?.toDouble(),
      nextDueEpochDay = m['nextDueEpochDay'] as int?,
      name = m['name'] as String?,
      autoPay = m['autoPay'] == true,
      reminder = AccountReminder.values.firstWhere(
        (r) => r.name == m['reminder'],
        orElse: () => AccountReminder.DEFAULT,
      ),
      ignored = m['ignored'] == true;

  final String key, biller, kind;
  final bool manual, autoPay, ignored;
  final String? accountRef, name;
  final double? lastAmount;
  final int? nextDueEpochDay;
  final AccountReminder reminder;

  String get bankName => shortBiller(biller, manual: manual);
  String get displayName => name ?? bankName;

  /// Last 4 digits of the card or account, if known.
  String? get last4 {
    final d = accountRef?.replaceAll(RegExp(r'\D'), '') ?? '';
    return d.isEmpty ? null : (d.length > 4 ? d.substring(d.length - 4) : d);
  }

  /// "Credit card ••4821"
  String get kindAndDigits => [billKindLabel(kind), if (last4 != null) '••$last4'].join(' ');

  /// The user's name for the account a message's [bank] and [account] digits point to: the same
  /// last 4 digits and the same bank (first word, so "SBI Card" matches "SBI Card Credit Card").
  static String? nameFor(List<Account> all, String? bank, String? account) {
    final d = account?.replaceAll(RegExp(r'\D'), '') ?? '';
    if (d.length < 4 || bank == null || bank.isEmpty) return null;
    final word = bank.toLowerCase().split(RegExp(r'\s+')).first;
    final hits = all.where(
      (a) =>
          a.name != null &&
          !a.manual &&
          a.last4 != null &&
          a.last4!.length == 4 &&
          d.endsWith(a.last4!) &&
          a.biller.toLowerCase().split(RegExp(r'\s+')).first == word,
    );
    return hits.length == 1 ? hits.first.name : null;
  }
}

class Bill {
  Bill(Map<String, Object?> m)
    : id = m['id'] as int,
      biller = m['biller'] as String? ?? '',
      kind = m['kind'] as String? ?? 'OTHER',
      senderKey = m['senderKey'] as String?,
      accountRef = m['accountRef'] as String?,
      totalDue = (m['totalDue'] as num?)?.toDouble(),
      minDue = (m['minDue'] as num?)?.toDouble(),
      dueEpochDay = m['dueEpochDay'] as int,
      paidAmount = (m['paidAmount'] as num?)?.toDouble() ?? 0,
      paidAt = m['paidAt'] as int?,
      manual = m['manual'] == true,
      smsBody = m['smsBody'] as String?,
      repeat = BillRepeat.values.firstWhere((r) => r.name == m['repeat'], orElse: () => BillRepeat.NONE),
      amountText = m['amountText'] as String? ?? '',
      amountFromEarlier = m['amountFromEarlier'] == true,
      smsId = m['smsId'] as int?,
      threadId = m['threadId'] as int?,
      amountFromDate = m['amountFromDate'] as int?,
      paymentSmsId = m['paymentSmsId'] as int?,
      paymentThreadId = m['paymentThreadId'] as int?,
      paymentDate = m['paymentDate'] as int?,
      accountKey = m['accountKey'] as String? ?? '',
      nickname = m['nickname'] as String?,
      autoPaySet = m['autoPaySet'] == true,
      dueText = m['dueText'] as String? ?? '',
      daysUntil = m['daysUntil'] as int? ?? 0;

  final int id, dueEpochDay, daysUntil;
  final String biller, kind, amountText, dueText;
  final String? senderKey, accountRef, smsBody;
  final double? totalDue, minDue;
  final double paidAmount;
  final int? paidAt;
  final bool manual;

  /// The amount came from an earlier message for the same account ("Last premium ₹…").
  final bool amountFromEarlier;

  /// The SMS the bill was found in, and its chat (null for bills added by hand or once deleted).
  final int? smsId, threadId;

  /// When [amountFromEarlier]: date of the message the amount came from ("Based on Nov bill").
  final int? amountFromDate;

  /// The newest payment SMS matched to this bill ("Payment found 12 Dec").
  final int? paymentSmsId, paymentThreadId, paymentDate;

  /// The amount the bill is for: the total, or the minimum when that is all the SMS gave.
  double? get amount => totalDue ?? minDue;

  /// Still owed after payments seen so far.
  double? get remaining => amount == null ? null : (amount! - paidAmount).clamp(0, amount!).toDouble();

  /// Part paid: some payment seen, not the full amount.
  bool get partlyPaid => !isPaid && paidAmount > 0 && (amount ?? 0) > 0;

  /// Biller without the kind the second line already shows ("HDFC Bank", not "HDFC Bank Credit Card").
  String get displayName => nickname ?? shortBiller(biller, manual: manual);

  /// The card or account this bill belongs to (see Settings → Cards & accounts).
  final String accountKey;

  /// The user's name for the card or account ("SBI Cashback"), used in place of the biller.
  final String? nickname;

  /// The user said this card or account is paid by auto-debit: no "Mark paid" nudge or reminders.
  final bool autoPaySet;

  final BillRepeat repeat;

  bool get isPaid => paidAt != null;
  bool get overdue => !isPaid && daysUntil < 0;
  DateTime get dueDate => DateTime.utc(1970).add(Duration(days: dueEpochDay));
  String get kindLabel => billKindLabel(kind);

  /// What the account number is called for this kind of bill ("Card: 1234").
  String get accountLabel => switch (kind) {
    'CREDIT_CARD' => 'Card',
    'LOAN' => 'Loan',
    'INSURANCE' => 'Policy',
    'ELECTRICITY' => 'Consumer',
    'MOBILE' => 'Mobile',
    _ => 'A/c',
  };

  /// The account's last 4 digits, without the dots.
  String? get last4 {
    final d = accountRef?.replaceAll(RegExp(r'\D'), '') ?? '';
    return d.isEmpty ? null : (d.length > 4 ? d.substring(d.length - 4) : d);
  }

  String get title => last4 == null ? displayName : '$displayName ••$last4';
}

// ---------------- formatting ----------------

class Fmt {
  Fmt._();
  static final _time = DateFormat('h:mm a');
  static final _day = DateFormat('d MMM');
  static final _dayYear = DateFormat('d MMM yyyy');
  static final _weekday = DateFormat('EEE');
  static final _full = DateFormat('EEE, d MMM yyyy');
  static final _rupee = NumberFormat.decimalPatternDigits(locale: 'en_IN', decimalDigits: 0);
  static final _rupee2 = NumberFormat.decimalPatternDigits(locale: 'en_IN', decimalDigits: 2);

  static DateTime of(int ms) => DateTime.fromMillisecondsSinceEpoch(ms);

  /// Inbox time: "4:05 PM", "Mon", "12 Mar", "12 Mar 2024".
  static String listTime(int ms) {
    final d = of(ms);
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    if (!d.isBefore(today)) return _time.format(d);
    if (d.isAfter(today.subtract(const Duration(days: 6)))) return _weekday.format(d);
    if (d.year == now.year) return _day.format(d);
    return _dayYear.format(d);
  }

  static String time(int ms) => _time.format(of(ms));

  static String dayHeader(int ms) {
    final d = of(ms);
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final day = DateTime(d.year, d.month, d.day);
    if (day == today) return 'Today';
    if (day == today.subtract(const Duration(days: 1))) return 'Yesterday';
    return d.year == now.year ? DateFormat('EEEE, d MMM').format(d) : _full.format(d);
  }

  static String date(DateTime d) => d.year == DateTime.now().year ? _day.format(d) : _dayYear.format(d);
  static String fullDate(DateTime d) => _full.format(d);

  /// Whole rupees, rounded: "₹8,462".
  static String rupeesWhole(double v) => '₹${_rupee.format(v.round())}';

  /// "₹1,249", "$20.00", "AED 45.50".
  static String money(double v, [String currency = 'INR']) => switch (currency) {
    'INR' => rupees(v),
    'USD' => '\$${_rupee2.format(v)}',
    'EUR' => '€${_rupee2.format(v)}',
    'GBP' => '£${_rupee2.format(v)}',
    _ => '$currency ${_rupee2.format(v)}',
  };

  static String rupees(double v) => '₹${v == v.roundToDouble() ? _rupee.format(v) : _rupee2.format(v)}';

  static bool sameDay(int a, int b) {
    final x = of(a), y = of(b);
    return x.year == y.year && x.month == y.month && x.day == y.day;
  }

  static String minutes(int m) {
    final h = m ~/ 60, mm = m % 60;
    final hh = h % 12 == 0 ? 12 : h % 12;
    return '$hh:${mm.toString().padLeft(2, '0')} ${h < 12 ? 'AM' : 'PM'}';
  }
}

/// A chip the user made: a saved filter over senders and/or keywords. A conversation shows in it
/// and also stays in its usual category; spam is never shown in it.
class CustomChip {
  CustomChip({
    required this.id,
    required this.name,
    this.senders = const [],
    this.keywords = const [],
    this.excluded = const [],
  });

  CustomChip.fromJson(Map<String, Object?> m)
    : id = m['id'] as String,
      name = m['name'] as String? ?? '',
      senders = ((m['senders'] as List?) ?? const []).cast<String>(),
      keywords = ((m['keywords'] as List?) ?? const []).cast<String>(),
      excluded = [for (final e in (m['excluded'] as List?) ?? const []) (e as num).toInt()];

  final String id, name;

  /// Conversation addresses (as the inbox has them).
  final List<String> senders;

  /// Words or phrases found in any message of a conversation, or in its sender's name.
  final List<String> keywords;

  /// Messages the user removed from this chip (matched by mistake), by message id.
  final List<int> excluded;

  CustomChip copyWith({List<int>? excluded}) =>
      CustomChip(id: id, name: name, senders: senders, keywords: keywords, excluded: excluded ?? this.excluded);

  /// Key used in [ChipPrefs.order], [ChipPrefs.hidden] and [ChipPrefs.defaultChip].
  String get key => 'c:$id';

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'senders': senders,
    'keywords': keywords,
    if (excluded.isNotEmpty) 'excluded': excluded,
  };
}

/// The inbox chip row: order, hidden chips, the chip the inbox opens on, and the user's chips.
/// Built-in chips are keyed by [InboxChip] name, the user's by [CustomChip.key]. "All" always
/// comes first and can't be hidden.
class ChipPrefs {
  const ChipPrefs({required this.order, required this.hidden, required this.defaultChip, required this.custom});

  /// Up to this many chips of the user's own.
  static const maxCustom = 3;

  /// Hidden until shown in Chip order: Bills has its own tab, Spam lives in the ⋮ menu.
  static const defaultHidden = {'BILLS', 'SPAM'};

  factory ChipPrefs.fromJson(String? json, List<InboxChip> legacyOrder) {
    Map<String, Object?>? m;
    try {
      m = json == null ? null : Map<String, Object?>.from(jsonDecode(json) as Map);
    } catch (_) {}
    final custom = [
      for (final c in (m?['custom'] as List?) ?? const []) CustomChip.fromJson(Map<String, Object?>.from(c as Map)),
    ];
    final valid = {for (final c in InboxChip.values) c.name, for (final c in custom) c.key}..remove('ALL');
    final order = <String>[
      ...((m?['order'] as List?)?.cast<String>() ?? [for (final c in legacyOrder) c.name]).where(valid.contains),
    ];
    // Anything missing (a chip added in an update, a new custom chip) goes at the end.
    for (final k in [for (final c in InboxChip.values) c.name, for (final c in custom) c.key]) {
      if (valid.contains(k) && !order.contains(k)) order.add(k);
    }
    final hidden = ((m?['hidden'] as List?)?.cast<String>().toSet() ?? defaultHidden).intersection(valid);
    var def = m?['default'] as String? ?? 'ALL';
    // Spam is never where the inbox opens.
    if (def != 'ALL' && (!valid.contains(def) || hidden.contains(def) || def == 'SPAM')) def = 'ALL';
    return ChipPrefs(order: order.toSet().toList(), hidden: hidden, defaultChip: def, custom: custom);
  }

  /// Built-in names and custom keys, without "All".
  final List<String> order;
  final Set<String> hidden;
  final String defaultChip;
  final List<CustomChip> custom;

  /// The row as shown: "All", then every chip not hidden.
  List<String> get visible => ['ALL', ...order.where((k) => !hidden.contains(k))];

  CustomChip? customOf(String key) => custom.where((c) => c.key == key).firstOrNull;

  String labelOf(String key) =>
      customOf(key)?.name ?? InboxChip.values.where((c) => c.name == key).firstOrNull?.label ?? key;

  ChipPrefs copyWith({List<String>? order, Set<String>? hidden, String? defaultChip, List<CustomChip>? custom}) {
    final h = hidden ?? this.hidden;
    var d = defaultChip ?? this.defaultChip;
    // A hidden chip can't be where the inbox opens.
    if (h.contains(d)) d = 'ALL';
    return ChipPrefs(order: order ?? this.order, hidden: h, defaultChip: d, custom: custom ?? this.custom);
  }

  String toJson() => jsonEncode({
    'order': order,
    'hidden': hidden.toList(),
    'default': defaultChip,
    'custom': [for (final c in custom) c.toJson()],
  });
}
