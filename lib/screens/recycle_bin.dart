import 'package:flutter/material.dart';

import '../engine.dart';
import '../theme/design.dart';
import '../theme/icons.dart';
import '../theme/motion.dart';
import '../widgets/common.dart';
import '../widgets/expressive.dart';

/// Recycle bin (SPEC §13): restore or delete forever. Each entry shows when it goes for good.
class RecycleBinScreen extends StatefulWidget {
  const RecycleBinScreen({super.key});

  @override
  State<RecycleBinScreen> createState() => _RecycleBinScreenState();
}

class _RecycleBinScreenState extends State<RecycleBinScreen> {
  List<Map<String, Object?>>? _entries;
  final Set<int> _selected = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final e = await Engine.list('bin');
    if (mounted) {
      setState(() {
        _entries = e;
        _selected.removeWhere((id) => !e.any((x) => x['id'] == id));
      });
    }
  }

  /// Rows playing their exit animation after Restore or Delete forever.
  final Set<int> _leaving = {};

  Future<void> _animateOut(List<int> ids) async {
    setState(() => _leaving.addAll(ids));
    await Future.delayed(Motion.pick(context, RowTransition.duration));
    _leaving.removeAll(ids);
  }

  List<int> get _targets =>
      _selected.isNotEmpty ? _selected.toList() : [for (final e in _entries ?? []) e['id'] as int];

  Future<void> _restore([List<int>? only]) async {
    final ids = only ?? _targets;
    await Engine.call('binRestore', {'ids': ids});
    if (!mounted) return;
    _selected.clear();
    await _animateOut(ids);
    if (!mounted) return;
    showToast(context, ids.length == 1 ? 'Restored' : '${ids.length} messages restored');
    _load();
  }

  Future<void> _deleteForever([List<int>? only]) async {
    final ids = only ?? _targets;
    final ok = await confirmSheet(
      context,
      title: ids.length == 1 ? 'Delete permanently?' : 'Delete ${ids.length} messages permanently?',
      body: "This can't be undone.",
      confirm: 'Delete',
      danger: true,
    );
    if (!ok) return;
    await Engine.call('binDelete', {'ids': ids});
    if (!mounted) return;
    _selected.clear();
    await _animateOut(ids);
    if (mounted) _load();
  }

  /// The whole deleted message, to read before deciding.
  void _open(Map<String, Object?> x) {
    final id = x['id'] as int;
    final date = x['date'] as int?;
    showModalBottomSheet<void>(
      sheetAnimationStyle: sheetMotion(context),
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
                Text(
                  x['name'] as String? ?? '',
                  style: ctx.text.titleLarge,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 4),
                Text(
                  [
                    if (date != null) '${Fmt.date(Fmt.of(date))}, ${Fmt.time(date)}',
                    _expiry(x['expiresAt'] as int?),
                  ].join(' · '),
                  style: ctx.text.bodySmall?.copyWith(color: ctx.textSecondary),
                ),
                const SizedBox(height: 16),
                Flexible(
                  child: SingleChildScrollView(
                    child: SelectableText(x['body'] as String? ?? '', style: ctx.text.bodyLarge),
                  ),
                ),
                const SizedBox(height: 20),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        style: OutlinedButton.styleFrom(foregroundColor: ctx.danger),
                        onPressed: () {
                          Navigator.pop(ctx);
                          _deleteForever([id]);
                        },
                        child: const Text('Delete forever'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: FilledButton(
                        onPressed: () {
                          Navigator.pop(ctx);
                          _restore([id]);
                        },
                        child: const Text('Restore'),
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

  String _expiry(int? at) {
    if (at == null) return 'Kept until you delete it';
    final days = (DateTime.fromMillisecondsSinceEpoch(at).difference(DateTime.now()).inHours / 24).ceil();
    if (days <= 0) return 'Deletes today';
    if (days == 1) return 'Deletes tomorrow';
    return 'Deletes in $days days';
  }

  @override
  Widget build(BuildContext context) {
    final e = _entries;
    final selecting = _selected.isNotEmpty;
    return Scaffold(
      backgroundColor: context.groupedPage,

      body: NestedScrollView(
        headerSliverBuilder: (context, _) => [
          CollapsingTitleBar(
            leading: IconButton(
              tooltip: selecting ? 'Clear selection' : 'Back',
              icon: HeroIcon(selecting ? AppIcons.close : AppIcons.back),
              onPressed: () => selecting ? setState(_selected.clear) : Navigator.maybePop(context),
            ),
            title: selecting ? '${_selected.length} selected' : 'Recycle bin',
          ),
        ],
        body: e == null
            ? const DelayedProgress()
            : e.isEmpty
            ? EmptyState(
                icon: AppIcons.trash,
                title: 'Recycle bin is empty',
                body: 'Deleted messages stay here for a while before they go for good.',
              )
            : ListView.builder(
                padding: const EdgeInsets.only(top: 8, bottom: 120),
                itemCount: e.length,
                itemBuilder: (context, i) {
                  final x = e[i];
                  final id = x['id'] as int;
                  final sel = _selected.contains(id);
                  return RowTransition(
                    key: ValueKey(id),
                    removing: _leaving.contains(id),
                    child: GroupedTile(
                      index: i,
                      count: e.length,
                      child: ListTile(
                        selected: sel,
                        selectedTileColor: context.colors.primaryContainer.withValues(alpha: 0.5),
                        leading: sel
                            ? CircleAvatar(
                                radius: 24,
                                backgroundColor: context.colors.primary,
                                child: HeroIcon(AppIcons.check, color: context.colors.onPrimary),
                              )
                            : Avatar(name: x['name'] as String? ?? '', address: x['address'] as String? ?? ''),
                        title: Text(x['name'] as String? ?? '', maxLines: 1, overflow: TextOverflow.ellipsis),
                        subtitle: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(x['body'] as String? ?? '', maxLines: 2, overflow: TextOverflow.ellipsis),
                            const SizedBox(height: 2),
                            Text(
                              _expiry(x['expiresAt'] as int?),
                              style: context.text.labelSmall?.copyWith(color: context.warning),
                            ),
                          ],
                        ),
                        isThreeLine: true,
                        // Tap reads the message; once selecting, tap adds or removes it.
                        onTap: () =>
                            selecting ? setState(() => sel ? _selected.remove(id) : _selected.add(id)) : _open(x),
                        onLongPress: () => setState(() => _selected.add(id)),
                      ),
                    ),
                  );
                },
              ),
      ),
      bottomNavigationBar: (e?.isNotEmpty ?? false)
          ? SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(AppDesign.screenH, 8, AppDesign.screenH, 12),
                child: Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        style: OutlinedButton.styleFrom(foregroundColor: context.danger),
                        onPressed: _deleteForever,
                        child: Text(selecting ? 'Delete' : 'Empty bin'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: FilledButton(onPressed: _restore, child: Text(selecting ? 'Restore' : 'Restore all')),
                    ),
                  ],
                ),
              ),
            )
          : null,
    );
  }
}
