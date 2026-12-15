import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_model.dart';
import '../engine.dart';
import '../theme/design.dart';
import '../theme/icons.dart';
import '../widgets/common.dart';
import '../widgets/expressive.dart';

/// Settings → Inbox chips: order, which chips show, the chip the inbox opens on, and the
/// user's own chips (saved filters over senders and keywords).
class ChipsScreen extends StatelessWidget {
  const ChipsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final m = AppScope.of(context);
    final p = m.chipPrefs;
    final secondary = context.text.bodySmall?.copyWith(color: context.textSecondary);
    final full = p.custom.length >= ChipPrefs.maxCustom;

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
            title: 'Inbox chips',
            actions: [
              TextButton(
                onPressed: () {
                  HapticFeedback.selectionClick();
                  // Order, visibility and default go back to how they started; your own chips stay.
                  m.setChipPrefs(
                    p.copyWith(
                      order: [
                        for (final c in InboxChip.values)
                          if (c != InboxChip.ALL) c.name,
                        for (final c in p.custom) c.key,
                      ],
                      hidden: ChipPrefs.defaultHidden,
                      defaultChip: 'ALL',
                    ),
                  );
                },
                child: const Text('Reset'),
              ),
            ],
          ),
        ],
        body: ReorderableListView(
          padding: const EdgeInsets.fromLTRB(AppDesign.screenH, 0, AppDesign.screenH, 24),
          header: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 0, 4, 12),
                child: Text(
                  'Drag to reorder. Switch a chip off to hide it: its messages still show in All. '
                  'Tap a chip to open the inbox on it.',
                  style: context.text.bodyMedium?.copyWith(color: context.textSecondary),
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(bottom: GroupedList.gap),
                child: _ChipRow(
                  chipKey: 'ALL',
                  prefs: p,
                  fixed: true,
                  radius: GroupedList.radiusOf(0, p.order.length + 1),
                ),
              ),
            ],
          ),
          footer: Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                OutlinedButton.icon(
                  onPressed: full ? null : () => showCustomChipEditor(context),
                  icon: HeroIcon(AppIcons.plus, size: 18),
                  label: const Text('New chip'),
                ),
                const SizedBox(height: 8),
                Text(
                  full
                      ? 'You have ${ChipPrefs.maxCustom} chips of your own, the most allowed. Delete one to add another.'
                      : 'Your own chip collects messages with words you choose, from any sender, like '
                            '"lounge". You can also add senders. They also stay in their usual chip. Up to ${ChipPrefs.maxCustom}.',
                  style: secondary,
                ),
              ],
            ),
          ),
          onReorderItem: (a, b) {
            HapticFeedback.selectionClick();
            final order = [...p.order];
            order.insert(b, order.removeAt(a));
            m.setChipPrefs(p.copyWith(order: order));
          },
          children: [
            for (final (i, k) in p.order.indexed)
              Padding(
                key: ValueKey(k),
                padding: const EdgeInsets.only(bottom: GroupedList.gap),
                child: _ChipRow(chipKey: k, prefs: p, radius: GroupedList.radiusOf(i + 1, p.order.length + 1)),
              ),
          ],
        ),
      ),
    );
  }
}

class _ChipRow extends StatelessWidget {
  const _ChipRow({required this.chipKey, required this.prefs, required this.radius, this.fixed = false});
  final String chipKey;
  final ChipPrefs prefs;

  /// Its corners in the grouped list.
  final BorderRadius radius;

  /// "All": always shown, always first, not draggable.
  final bool fixed;

  @override
  Widget build(BuildContext context) {
    final m = AppScope.read(context);
    final custom = prefs.customOf(chipKey);
    final shown = !prefs.hidden.contains(chipKey);
    final isDefault = prefs.defaultChip == chipKey;
    final spam = chipKey == InboxChip.SPAM.name;
    final secondary = context.text.bodySmall?.copyWith(color: context.textSecondary);
    final notes = [
      if (custom != null) _rules(custom),
      if (spam) 'Also in the ⋮ menu',
      if (chipKey == InboxChip.BILLS.name && !shown) 'The Bills tab covers these',
    ];

    return Container(
      decoration: BoxDecoration(color: context.card, borderRadius: radius),
      clipBehavior: Clip.antiAlias,
      child: Material(
        type: MaterialType.transparency,
        child: ListTile(
          contentPadding: const EdgeInsetsDirectional.only(start: 16, end: 8),
          onTap: () => _actions(context, m, custom, shown, isDefault, spam),
          title: Row(
            children: [
              Flexible(child: Text(prefs.labelOf(chipKey), maxLines: 1, overflow: TextOverflow.ellipsis)),
              if (isDefault) ...[
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(
                    color: context.colors.primary.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    'Opens first',
                    style: context.text.labelSmall?.copyWith(
                      color: context.colors.primary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ],
          ),
          subtitle: notes.isEmpty ? null : Text(notes.join(' · '), style: secondary, maxLines: 2),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (!fixed)
                AppSwitch(
                  value: shown,
                  onChanged: (v) {
                    HapticFeedback.selectionClick();
                    m.setChipPrefs(
                      prefs.copyWith(hidden: v ? ({...prefs.hidden}..remove(chipKey)) : {...prefs.hidden, chipKey}),
                    );
                  },
                ),
              if (!fixed)
                Padding(
                  padding: const EdgeInsets.only(left: 4),
                  child: HeroIcon(AppIcons.reorder, color: context.textTertiary),
                )
              else
                const SizedBox(width: 24),
            ],
          ),
        ),
      ),
    );
  }

  void _actions(BuildContext context, AppModel m, CustomChip? custom, bool shown, bool isDefault, bool spam) {
    showActionSheet(
      context,
      title: prefs.labelOf(chipKey),
      actions: [
        if (!isDefault && !spam)
          SheetAction('Open the inbox on this chip', AppIcons.check, () {
            // Opening on a chip shows it, if it was hidden.
            m.setChipPrefs(prefs.copyWith(hidden: {...prefs.hidden}..remove(chipKey), defaultChip: chipKey));
          }),
        if (custom != null) ...[
          SheetAction('Edit', AppIcons.compose, () => showCustomChipEditor(context, chip: custom)),
          SheetAction('Delete', AppIcons.trash, () => _delete(context, m, custom), danger: true),
        ],
      ],
    );
  }
}

String _rules(CustomChip c) => [
  if (c.senders.isNotEmpty) '${c.senders.length} ${c.senders.length == 1 ? 'sender' : 'senders'}',
  if (c.keywords.isNotEmpty) c.keywords.map((k) => '"$k"').join(', '),
].join(' · ');

Future<void> _delete(BuildContext context, AppModel m, CustomChip c) async {
  final ok = await confirmSheet(
    context,
    title: 'Delete "${c.name}"?',
    body: 'Only the chip goes. Its conversations stay in All and their usual chips.',
    confirm: 'Delete',
    danger: true,
  );
  if (!ok) return;
  final p = m.chipPrefs;
  await m.setChipPrefs(
    p.copyWith(
      custom: p.custom.where((x) => x.id != c.id).toList(),
      order: p.order.where((k) => k != c.key).toList(),
      hidden: {...p.hidden}..remove(c.key),
      defaultChip: p.defaultChip == c.key ? 'ALL' : null,
    ),
  );
}

/// Create or edit one of the user's own chips. [keyword] pre-fills a new chip (from search).
Future<void> showCustomChipEditor(BuildContext context, {CustomChip? chip, String? keyword}) {
  final m = AppScope.read(context);
  if (chip == null && m.chipPrefs.custom.length >= ChipPrefs.maxCustom) {
    showToast(context, 'You already have ${ChipPrefs.maxCustom} chips of your own');
    return Future.value();
  }
  return showModalBottomSheet(
    sheetAnimationStyle: sheetMotion(context),
    context: context,
    isScrollControlled: true,
    builder: (_) => _ChipEditor(chip: chip, keyword: keyword),
  );
}

class _ChipEditor extends StatefulWidget {
  const _ChipEditor({this.chip, this.keyword});
  final CustomChip? chip;
  final String? keyword;

  @override
  State<_ChipEditor> createState() => _ChipEditorState();
}

class _ChipEditorState extends State<_ChipEditor> {
  late final _name = TextEditingController(text: widget.chip?.name ?? '');
  final _word = TextEditingController();
  late final List<String> _senders = [...?widget.chip?.senders];
  late final List<String> _keywords = [...?widget.chip?.keywords, ?widget.keyword?.trim()];
  int? _matches;

  /// A word typed in the box but not yet added with + still counts (it is added on Save).
  String get _pending => _word.text.trim().length >= 2 ? _word.text.trim() : '';

  bool get _valid =>
      _name.text.trim().isNotEmpty && (_senders.isNotEmpty || _keywords.isNotEmpty || _pending.isNotEmpty);

  @override
  void initState() {
    super.initState();
    _count();
  }

  @override
  void dispose() {
    _name.dispose();
    _word.dispose();
    super.dispose();
  }

  /// How many conversations the rules match now, so the user sees what they'll get.
  Future<void> _count() async {
    // With words, the chip lists messages, so count those.
    if (_keywords.isNotEmpty) {
      try {
        final r = await Engine.call<List<Object?>>('chipMessages', {
          'keywords': _keywords,
          'senders': _senders,
          'exclude': widget.chip?.excluded ?? const <int>[],
          'limit': 1000,
        });
        if (mounted) setState(() => _matches = r?.length ?? 0);
      } catch (_) {}
      return;
    }
    final all = AppScope.read(context).conversations ?? const <Conversation>[];
    final senders = {for (final s in _senders) s.toLowerCase()};
    var threads = <int>{};
    if (_keywords.isNotEmpty) {
      try {
        final ids = await Engine.call<List<Object?>>('chipThreads', {'keywords': _keywords});
        threads = {for (final i in ids ?? const []) (i as num).toInt()};
      } catch (_) {}
    }
    if (!mounted) return;
    setState(() {
      _matches = all
          .where(
            (c) =>
                c.category != Category.SPAM &&
                (senders.contains(c.address.toLowerCase()) || threads.contains(c.threadId)),
          )
          .length;
    });
  }

  void _addWord() {
    final w = _word.text.trim();
    if (w.length < 2 || _keywords.contains(w)) return;
    HapticFeedback.selectionClick();
    setState(() {
      _keywords.add(w);
      _word.clear();
    });
    _count();
  }

  Future<void> _pickSenders() async {
    final picked = await showModalBottomSheet<List<String>>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _SenderPicker(selected: _senders),
    );
    if (picked == null || !mounted) return;
    setState(
      () => _senders
        ..clear()
        ..addAll(picked),
    );
    _count();
  }

  Future<void> _save() async {
    if (_pending.isNotEmpty && !_keywords.contains(_pending)) _keywords.add(_pending);
    final m = AppScope.read(context);
    final p = m.chipPrefs;
    final c = CustomChip(
      id: widget.chip?.id ?? DateTime.now().millisecondsSinceEpoch.toRadixString(36),
      name: _name.text.trim(),
      senders: _senders,
      keywords: _keywords,
      excluded: widget.chip?.excluded ?? const [],
    );
    final exists = widget.chip != null;
    await m.setChipPrefs(
      p.copyWith(
        custom: exists ? [for (final x in p.custom) x.id == c.id ? c : x] : [...p.custom, c],
        // A new chip goes right after "All", where it is easy to find.
        order: exists ? null : [c.key, ...p.order],
      ),
    );
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final names = {for (final c in AppScope.read(context).conversations ?? const <Conversation>[]) c.address: c.name};
    final secondary = context.text.bodySmall?.copyWith(color: context.textSecondary);
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(widget.chip == null ? 'New chip' : 'Edit chip', style: context.text.titleLarge),
              const SizedBox(height: 16),
              TextField(
                controller: _name,
                autofocus: widget.chip == null,
                maxLength: 20,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(labelText: 'Name (e.g. Lounge, Stocks)'),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 8),
              Text('Words in the message', style: context.text.labelLarge?.copyWith(color: context.textSecondary)),
              const SizedBox(height: 6),
              if (_keywords.isNotEmpty) ...[
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final k in _keywords)
                      InputChip(
                        label: Text(k),
                        onDeleted: () {
                          setState(() => _keywords.remove(k));
                          _count();
                        },
                      ),
                  ],
                ),
                const SizedBox(height: 8),
              ],
              TextField(
                controller: _word,
                textInputAction: TextInputAction.done,
                decoration: InputDecoration(
                  hintText: 'e.g. lounge, dividend',
                  suffixIcon: IconButton(tooltip: 'Add', icon: HeroIcon(AppIcons.plus, size: 20), onPressed: _addWord),
                ),
                onChanged: (_) => setState(() {}),
                onSubmitted: (_) => _addWord(),
              ),
              const SizedBox(height: 16),
              Text(
                'From these senders (optional)',
                style: context.text.labelLarge?.copyWith(color: context.textSecondary),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final s in _senders)
                    InputChip(
                      label: Text(names[s]?.isNotEmpty == true ? names[s]! : s),
                      onDeleted: () {
                        setState(() => _senders.remove(s));
                        _count();
                      },
                    ),
                  ActionChip(
                    avatar: HeroIcon(AppIcons.plus, size: 16),
                    label: Text(_senders.isEmpty ? 'Pick senders' : 'Change'),
                    onPressed: _pickSenders,
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                _matches == null
                    ? 'Shows each message with any of these words, from any sender. Add senders only to include '
                          'everything they send.'
                    : '${_matches! >= 1000 ? '1000+' : _matches} ${_keywords.isNotEmpty ? (_matches == 1 ? 'message matches' : 'messages match') : (_matches == 1 ? 'conversation matches' : 'conversations match')} now. '
                          'They also stay in their usual chip. Spam never shows here.',
                style: secondary,
              ),
              const SizedBox(height: 20),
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

/// Pick senders from the inbox's conversations (spam left out), newest first, with a filter box.
class _SenderPicker extends StatefulWidget {
  const _SenderPicker({required this.selected});
  final List<String> selected;

  @override
  State<_SenderPicker> createState() => _SenderPickerState();
}

class _SenderPickerState extends State<_SenderPicker> {
  late final Set<String> _picked = {...widget.selected};
  String _filter = '';

  @override
  Widget build(BuildContext context) {
    final all = (AppScope.of(context).conversations ?? const <Conversation>[])
        .where((c) => c.category != Category.SPAM)
        .toList();
    // One row per sender, newest first.
    final seen = <String>{};
    final rows = [
      for (final c in all)
        if (seen.add(c.address) &&
            (_filter.isEmpty || c.name.toLowerCase().contains(_filter) || c.address.toLowerCase().contains(_filter)))
          c,
    ];
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.8,
      maxChildSize: 0.95,
      builder: (context, scroll) => SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 16, 8),
              child: Row(
                children: [
                  Expanded(child: Text('Pick senders', style: context.text.titleLarge)),
                  FilledButton(
                    onPressed: () => Navigator.pop(context, _picked.toList()),
                    child: Text('Done (${_picked.length})'),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: TextField(
                decoration: InputDecoration(hintText: 'Filter', prefixIcon: HeroIcon(AppIcons.search, size: 20)),
                onChanged: (v) => setState(() => _filter = v.trim().toLowerCase()),
              ),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: ListView.builder(
                controller: scroll,
                itemCount: rows.length,
                itemBuilder: (_, i) {
                  final c = rows[i];
                  return CheckboxListTile(
                    value: _picked.contains(c.address),
                    onChanged: (v) => setState(() => v == true ? _picked.add(c.address) : _picked.remove(c.address)),
                    title: Text(c.name.isEmpty ? c.address : c.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                    subtitle: c.name.isEmpty || c.name == c.address ? null : Text(c.address),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
