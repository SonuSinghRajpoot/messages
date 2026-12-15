import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../app_model.dart';
import '../engine.dart';
import '../theme/design.dart';
import '../theme/icons.dart';
import '../theme/motion.dart';
import '../widgets/common.dart';

/// One message matched by a custom chip.
class ChipMessage {
  ChipMessage(Map<String, Object?> m)
    : id = (m['id'] as num).toInt(),
      threadId = (m['threadId'] as num).toInt(),
      address = m['address'] as String? ?? '',
      name = m['name'] as String? ?? '',
      body = m['body'] as String? ?? '',
      date = (m['date'] as num).toInt(),
      card = m['card'] as String?,
      business = m['business'] == true;

  final int id, threadId, date;
  final String address, name, body;

  /// Last 4 digits of the card or account the message mentions, if any.
  final String? card;
  final bool business;

  String get sender => name.isNotEmpty ? name : address;
}

/// A custom chip with words shows the matching messages themselves, not whole conversations,
/// grouped by month or by sender (and card), like the paid bills list.
class ChipMessages extends StatefulWidget {
  const ChipMessages({super.key, required this.chip});
  final CustomChip chip;

  /// Most messages listed; older ones are reached through search.
  static const limit = 300;

  @override
  State<ChipMessages> createState() => _ChipMessagesState();
}

class _ChipMessagesState extends State<ChipMessages> {
  List<ChipMessage>? _items;
  int _version = -1;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final v = AppScope.of(context).smsVersion;
    if (v != _version) {
      _version = v;
      _load();
    }
  }

  @override
  void didUpdateWidget(ChipMessages old) {
    super.didUpdateWidget(old);
    if (old.chip.keywords.join('|') != widget.chip.keywords.join('|') ||
        old.chip.senders.join('|') != widget.chip.senders.join('|') ||
        old.chip.excluded.length != widget.chip.excluded.length) {
      _load();
    }
  }

  Future<void> _load() async {
    try {
      final r = await Engine.call<List<Object?>>('chipMessages', {
        'keywords': widget.chip.keywords,
        'senders': widget.chip.senders,
        'exclude': widget.chip.excluded,
        'limit': ChipMessages.limit,
      });
      if (!mounted) return;
      setState(() => _items = [for (final e in r ?? const []) ChipMessage(Map<String, Object?>.from(e as Map))]);
    } catch (_) {
      if (mounted) setState(() => _items = const []);
    }
  }

  @override
  Widget build(BuildContext context) {
    final items = _items;
    if (items == null) return const Padding(padding: EdgeInsets.only(top: 12), child: DelayedProgress());
    if (items.isEmpty) {
      return Padding(
        padding: const EdgeInsets.only(top: 40),
        child: EmptyState(
          icon: AppIcons.search,
          title: 'No matching messages',
          body: 'Messages with ${widget.chip.keywords.map((k) => '"$k"').join(' or ')} show here.',
        ),
      );
    }
    final m = AppScope.of(context);
    final bySender = m.settings['chipView'] == 'SENDER';
    final now = DateTime.now();
    // Messages arrive newest first, so groups come out newest first too.
    final groups = <String, List<ChipMessage>>{};
    for (final x in items) {
      final String key;
      if (bySender) {
        key = x.card == null ? x.sender : '${x.sender} ••${x.card}';
      } else {
        final d = Fmt.of(x.date);
        key = DateFormat(d.year == now.year ? 'MMMM' : 'MMMM yyyy').format(d);
      }
      groups.putIfAbsent(key, () => []).add(x);
    }
    final secondary = context.text.labelLarge?.copyWith(color: context.textSecondary);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(AppDesign.screenH, 4, AppDesign.screenH, 4),
          child: SegmentedButton<bool>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(value: false, label: Text('By month')),
              ButtonSegment(value: true, label: Text('By sender')),
            ],
            selected: {bySender},
            onSelectionChanged: (s) {
              HapticFeedback.selectionClick();
              m.set('chipView', s.first ? 'SENDER' : 'MONTH');
            },
          ),
        ),
        AnimatedSwitcher(
          duration: Motion.pick(context, Motion.fast),
          child: Column(
            key: ValueKey(bySender),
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
                      Text('${entry.value.length}', style: secondary),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(AppDesign.screenH, 0, AppDesign.screenH, 12),
                  child: AppCard(
                    padding: EdgeInsets.zero,
                    child: Column(
                      children: [
                        for (final (i, x) in entry.value.indexed) ...[
                          if (i > 0) Divider(height: 1, indent: 64, color: context.border),
                          _MessageRow(message: x, chip: widget.chip),
                        ],
                      ],
                    ),
                  ),
                ),
              ],
              if (items.length >= ChipMessages.limit)
                Padding(
                  padding: const EdgeInsets.all(8),
                  child: Text(
                    'Showing the newest ${ChipMessages.limit}. Search to find older ones.',
                    textAlign: TextAlign.center,
                    style: context.text.bodySmall?.copyWith(color: context.textSecondary),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _MessageRow extends StatelessWidget {
  const _MessageRow({required this.message, required this.chip});
  final ChipMessage message;
  final CustomChip chip;

  List<String> get keywords => chip.keywords;

  @override
  Widget build(BuildContext context) {
    final x = message;
    return InkWell(
      onTap: () => _showPreview(context, x, chip),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Avatar(name: x.name, address: x.address, business: x.business, size: 36),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          x.card == null ? x.sender : '${x.sender} ••${x.card}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: context.text.titleSmall,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(Fmt.listTime(x.date), style: context.text.bodySmall?.copyWith(color: context.textSecondary)),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Highlighted(
                    x.body,
                    terms: keywords,
                    maxLines: 2,
                    style: context.text.bodyMedium?.copyWith(color: context.textSecondary),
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

/// The whole message in a sheet, with Copy and "Remove from chip" for a wrong match.
Future<void> _showPreview(BuildContext context, ChipMessage x, CustomChip chip) {
  final m = AppScope.read(context);
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.8),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Avatar(name: x.name, address: x.address, business: x.business, size: 40),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          x.card == null ? x.sender : '${x.sender} ••${x.card}',
                          style: ctx.text.titleMedium,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        Text(
                          '${Fmt.date(Fmt.of(x.date))}, ${Fmt.time(x.date)}',
                          style: ctx.text.bodySmall?.copyWith(color: ctx.textSecondary),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Flexible(
                child: SingleChildScrollView(
                  child: SelectionArea(
                    child: Highlighted(x.body, terms: chip.keywords, style: ctx.text.bodyLarge),
                  ),
                ),
              ),
              const SizedBox(height: 20),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () {
                        Clipboard.setData(ClipboardData(text: x.body));
                        Navigator.pop(ctx);
                        showToast(context, 'Message copied');
                      },
                      icon: HeroIcon(AppIcons.copy, size: 18),
                      label: const Text('Copy'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () {
                        Navigator.pop(ctx);
                        _setExcluded(m, chip, x.id, true);
                        showToast(
                          context,
                          'Removed from ${chip.name}',
                          action: 'Undo',
                          onAction: () => _setExcluded(m, chip, x.id, false),
                        );
                      },
                      icon: HeroIcon(AppIcons.close, size: 18),
                      label: Text('Remove from ${chip.name}', maxLines: 1, overflow: TextOverflow.ellipsis),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// Adds or takes back one message from the chip's removed list (read fresh, so Undo is safe).
Future<void> _setExcluded(AppModel m, CustomChip chip, int id, bool remove) {
  final p = m.chipPrefs;
  final current = p.customOf(chip.key);
  if (current == null) return Future.value();
  final ids = {...current.excluded};
  remove ? ids.add(id) : ids.remove(id);
  return m.setChipPrefs(
    p.copyWith(custom: [for (final c in p.custom) c.id == chip.id ? c.copyWith(excluded: ids.toList()) : c]),
  );
}
