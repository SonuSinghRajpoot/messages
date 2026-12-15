import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/design.dart';
import '../theme/icons.dart';
import '../theme/motion.dart';

export 'toast.dart';

/// Round avatar: initials for people, an icon for business senders.
class Avatar extends StatelessWidget {
  const Avatar({super.key, required this.name, required this.address, this.business = false, this.size = 48});
  final String name, address;
  final bool business;
  final double size;

  static const _palette = [
    (Color(0xFFDBEAFE), Color(0xFF1E40AF)),
    (Color(0xFFE0E7FF), Color(0xFF3730A3)),
    (Color(0xFFD1FAE5), Color(0xFF065F46)),
    (Color(0xFFFEF3C7), Color(0xFF92400E)),
    (Color(0xFFFCE7F3), Color(0xFF9D174D)),
    (Color(0xFFEDE9FE), Color(0xFF5B21B6)),
    (Color(0xFFCFFAFE), Color(0xFF155E75)),
  ];
  // Dark mode: a faint tint of each hue over the surface, like the light-mode pastels.
  static const _paletteDark = [
    (Color(0x293B82F6), Color(0xFFBFDBFE)),
    (Color(0x296366F1), Color(0xFFC7D2FE)),
    (Color(0x2910B981), Color(0xFFA7F3D0)),
    (Color(0x29F59E0B), Color(0xFFFDE68A)),
    (Color(0x29EC4899), Color(0xFFFBCFE8)),
    (Color(0x298B5CF6), Color(0xFFDDD6FE)),
    (Color(0x2906B6D4), Color(0xFFA5F3FC)),
  ];

  @override
  Widget build(BuildContext context) {
    if (business) return _businessTile(context);
    // Colour follows the person (their name), so one contact keeps one colour across numbers.
    final key = (name.trim().isNotEmpty ? name.trim().toLowerCase() : address).hashCode.abs();
    final (bg, fg) = (context.isDark ? _paletteDark : _palette)[key % _palette.length];
    final words = name
        .trim()
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty && RegExp(r'[A-Za-z]').hasMatch(w[0]))
        .toList();
    final initials = words.isEmpty ? '' : (words.first[0] + (words.length > 1 ? words[1][0] : '')).toUpperCase();
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: bg, shape: BoxShape.circle),
      child: initials.isEmpty
          ? HeroIcon(AppIcons.user, size: size * 0.5, color: fg)
          : Text(
              initials,
              style: TextStyle(
                fontFamily: AppDesign.font,
                fontSize: size * 0.36,
                fontWeight: FontWeight.w700,
                color: fg,
              ),
            ),
    );
  }

  /// Businesses: one quiet neutral tile (rounded square, so they read apart from people) with the
  /// brand's first letter. No colour, so the sender name and message carry the row.
  Widget _businessTile(BuildContext context) {
    final letter = RegExp(r'[A-Za-z0-9]').firstMatch(name.trim())?.group(0)?.toUpperCase();
    final fg = context.textSecondary;
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: context.colors.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(size * 0.3),
      ),
      child: letter == null
          ? HeroIcon(AppIcons.building, size: size * 0.44, color: fg)
          : Text(
              letter,
              style: TextStyle(
                fontFamily: AppDesign.font,
                fontSize: size * 0.4,
                fontWeight: FontWeight.w600,
                color: fg,
              ),
            ),
    );
  }
}

class SectionLabel extends StatelessWidget {
  const SectionLabel(this.text, {super.key, this.padding = const EdgeInsets.fromLTRB(16, 20, 16, 8), this.trailing});
  final String text;
  final EdgeInsets padding;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
    padding: padding,
    child: Row(
      children: [
        Expanded(
          child: Text(
            text.toUpperCase(),
            style: context.text.labelMedium?.copyWith(color: context.textSecondary, letterSpacing: 0.8),
          ),
        ),
        ?trailing,
      ],
    ),
  );
}

/// Loading indicator that appears only if loading takes longer than [delay], so fast loads
/// (the usual case) don't flash a spinner.
class DelayedProgress extends StatefulWidget {
  const DelayedProgress({super.key, this.delay = const Duration(milliseconds: 300)});
  final Duration delay;

  @override
  State<DelayedProgress> createState() => _DelayedProgressState();
}

class _DelayedProgressState extends State<DelayedProgress> {
  bool _show = false;

  @override
  void initState() {
    super.initState();
    Future.delayed(widget.delay, () {
      if (mounted) setState(() => _show = true);
    });
  }

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topCenter,
    child: AnimatedOpacity(
      opacity: _show ? 1 : 0,
      duration: Motion.fast,
      child: const LinearProgressIndicator(minHeight: 2),
    ),
  );
}

/// Expenses-style bordered card.
class AppCard extends StatelessWidget {
  const AppCard({
    super.key,
    required this.child,
    this.onTap,
    this.padding = const EdgeInsets.all(AppDesign.cardPadding),
    this.color,
    this.radius = AppDesign.cardRadius,
    this.border,
  });
  final Widget child;

  /// Edge colour; defaults to the theme border.
  final Color? border;
  final VoidCallback? onTap;
  final EdgeInsets padding;
  final Color? color;
  final double radius;

  @override
  Widget build(BuildContext context) => Material(
    color: color ?? context.card,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(radius),
      side: BorderSide(color: border ?? context.border),
    ),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onTap,
      child: Padding(padding: padding, child: child),
    ),
  );
}

class EmptyState extends StatelessWidget {
  const EmptyState({super.key, required this.icon, required this.title, this.body, this.action});
  final String icon;
  final String title;
  final String? body;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 72,
            height: 72,
            decoration: BoxDecoration(color: context.colors.primaryContainer, shape: BoxShape.circle),
            alignment: Alignment.center,
            child: HeroIcon(icon, size: 32, color: context.colors.onPrimaryContainer),
          ),
          const SizedBox(height: 16),
          Text(title, style: context.text.titleMedium, textAlign: TextAlign.center),
          if (body != null) ...[
            const SizedBox(height: 6),
            Text(
              body!,
              style: context.text.bodyMedium?.copyWith(color: context.textSecondary),
              textAlign: TextAlign.center,
            ),
          ],
          if (action != null) ...[const SizedBox(height: 20), action!],
        ],
      ),
    ),
  );
}

/// One row in an action sheet.
class SheetAction {
  const SheetAction(this.label, this.icon, this.onTap, {this.danger = false});
  final String label;
  final String icon;
  final VoidCallback onTap;
  final bool danger;
}

Future<void> showActionSheet(BuildContext context, {String? title, required List<SheetAction> actions}) {
  HapticFeedback.mediumImpact();
  return showModalBottomSheet<void>(
    context: context,
    builder: (ctx) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (title != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
              child: Text(title, style: ctx.text.titleMedium, maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
          for (final a in actions)
            ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 24),
              leading: HeroIcon(a.icon, color: a.danger ? ctx.danger : ctx.textSecondary),
              title: Text(a.label, style: TextStyle(color: a.danger ? ctx.danger : null)),
              onTap: () {
                Navigator.pop(ctx);
                a.onTap();
              },
            ),
          const SizedBox(height: 8),
        ],
      ),
    ),
  );
}

/// Confirmation as a bottom sheet (thumb-first): primary action bottom-right.
Future<bool> confirmSheet(
  BuildContext context, {
  required String title,
  String? body,
  required String confirm,
  bool danger = false,
}) async {
  final ok = await showModalBottomSheet<bool>(
    context: context,
    builder: (ctx) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: ctx.text.titleLarge),
            if (body != null) ...[
              const SizedBox(height: 8),
              Text(body, style: ctx.text.bodyMedium?.copyWith(color: ctx.textSecondary)),
            ],
            const SizedBox(height: 24),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton(
                    style: danger
                        ? FilledButton.styleFrom(backgroundColor: ctx.danger, foregroundColor: ctx.onDanger)
                        : null,
                    onPressed: () => Navigator.pop(ctx, true),
                    child: Text(confirm),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
  return ok == true;
}

/// Pick one option from a list in a bottom sheet.
Future<T?> pickSheet<T>(
  BuildContext context, {
  required String title,
  required List<(T, String)> options,
  T? selected,
  String? subtitle,
}) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.75),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: ctx.text.titleLarge),
                  if (subtitle != null) ...[
                    const SizedBox(height: 4),
                    Text(subtitle, style: ctx.text.bodyMedium?.copyWith(color: ctx.textSecondary)),
                  ],
                ],
              ),
            ),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final (v, label) in options)
                    ListTile(
                      contentPadding: const EdgeInsets.symmetric(horizontal: 24),
                      title: Text(label),
                      trailing: v == selected ? HeroIcon(AppIcons.check, color: ctx.colors.primary) : null,
                      onTap: () {
                        HapticFeedback.selectionClick();
                        Navigator.pop(ctx, v);
                      },
                    ),
                ],
              ),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    ),
  );
}

/// Body text with matches of [terms] highlighted.
class Highlighted extends StatelessWidget {
  const Highlighted(this.text, {super.key, required this.terms, this.style, this.maxLines});
  final String text;
  final List<String> terms;
  final TextStyle? style;
  final int? maxLines;

  @override
  Widget build(BuildContext context) {
    final base = style ?? DefaultTextStyle.of(context).style;
    final cleaned = terms.map((t) => t.trim()).where((t) => t.length >= 2).toList();
    if (cleaned.isEmpty) {
      return Text(text, style: base, maxLines: maxLines, overflow: maxLines == null ? null : TextOverflow.ellipsis);
    }
    final re = RegExp(cleaned.map(RegExp.escape).join('|'), caseSensitive: false);
    var src = text;
    // Show the first match even when it is deep in a long message.
    final first = re.firstMatch(src);
    if (maxLines != null && first != null && first.start > 60) src = '…${src.substring(first.start - 30)}';
    final spans = <TextSpan>[];
    var i = 0;
    for (final m in re.allMatches(src)) {
      if (m.start > i) spans.add(TextSpan(text: src.substring(i, m.start)));
      spans.add(
        TextSpan(
          text: m.group(0),
          style: TextStyle(
            backgroundColor: context.colors.primaryContainer,
            color: context.colors.onPrimaryContainer,
            fontWeight: FontWeight.w700,
          ),
        ),
      );
      i = m.end;
    }
    if (i < src.length) spans.add(TextSpan(text: src.substring(i)));
    return Text.rich(
      TextSpan(style: base, children: spans),
      maxLines: maxLines,
      overflow: maxLines == null ? null : TextOverflow.ellipsis,
    );
  }
}

/// The app's switch, one size down from Material's default (about 80%: a 42 x 26 dp track).
/// The row it sits in toggles it too, so the smaller target stays easy to hit.
class AppSwitch extends StatelessWidget {
  const AppSwitch({super.key, required this.value, required this.onChanged});
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 48,
    height: 48,
    child: FittedBox(
      fit: BoxFit.contain,
      child: Switch(value: value, onChanged: onChanged),
    ),
  );
}

/// A list row with an [AppSwitch]: tapping anywhere on the row toggles it, and TalkBack reads
/// the row as one switch (as with [SwitchListTile]).
class AppSwitchTile extends StatelessWidget {
  const AppSwitchTile({
    super.key,
    required this.title,
    required this.value,
    required this.onChanged,
    this.subtitle,
    this.leading,
    this.contentPadding,
    this.dense = false,
  });
  final Widget title;
  final Widget? subtitle, leading;
  final bool value;
  final ValueChanged<bool>? onChanged;
  final EdgeInsetsGeometry? contentPadding;
  final bool dense;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: ListTile(
      visualDensity: dense ? VisualDensity.compact : null,
      contentPadding: contentPadding,
      leading: leading,
      title: title,
      subtitle: subtitle,
      enabled: onChanged != null,
      trailing: AppSwitch(value: value, onChanged: onChanged),
      onTap: onChanged == null ? null : () => onChanged!(!value),
    ),
  );
}
