import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/design.dart';
import '../theme/icons.dart';
import '../theme/motion.dart';
import 'expressive.dart';

export 'toast.dart';

/// Round avatar: initials for people, an icon for business senders.
class Avatar extends StatelessWidget {
  const Avatar({super.key, required this.name, required this.address, this.business = false, this.size = 48});
  final String name, address;
  final bool business;
  final double size;

  /// Java/Kotlin String.hashCode (signed 32-bit). Dart's `%` never goes negative, so
  /// `_javaHash(s) % n` matches Kotlin's Math.floorMod(s.hashCode(), n).
  static int _javaHash(String s) {
    var h = 0;
    for (final u in s.codeUnits) {
      h = (31 * h + u) & 0xFFFFFFFF;
    }
    return h >= 0x80000000 ? h - 0x100000000 : h;
  }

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
    // Same rule as the notification picture (Kotlin String.hashCode), so a person has one colour.
    final key = _javaHash(name.trim().isNotEmpty ? name.trim().toLowerCase() : address);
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

/// A grouped list, as current Android draws one (Android 16 Settings, Gmail): each row its own
/// tile with a small gap, rounder corners at the top and bottom of the group, no divider lines.
/// Sits on [GroupedPage.color].
class GroupedList extends StatelessWidget {
  const GroupedList({super.key, required this.children, this.margin = const EdgeInsets.symmetric(horizontal: 12)});
  final List<Widget> children;
  final EdgeInsets margin;

  static const outer = Radius.circular(20);
  static const inner = Radius.circular(6);
  static const gap = 3.0;

  /// The shape of row [i] of [n].
  static BorderRadius radiusOf(int i, int n) =>
      BorderRadius.vertical(top: i == 0 ? outer : inner, bottom: i == n - 1 ? outer : inner);

  @override
  Widget build(BuildContext context) => Padding(
    padding: margin,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (i, child) in children.indexed)
          Padding(
            padding: EdgeInsets.only(bottom: i == children.length - 1 ? 0 : gap),
            child: Material(
              color: context.card,
              clipBehavior: Clip.antiAlias,
              shape: RoundedRectangleBorder(borderRadius: radiusOf(i, children.length)),
              child: child,
            ),
          ),
      ],
    ),
  );
}

/// One row of a grouped list built lazily (ListView.builder): row [index] of [count].
class GroupedTile extends StatelessWidget {
  const GroupedTile({super.key, required this.index, required this.count, required this.child});
  final int index, count;
  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(12, 0, 12, index == count - 1 ? 0 : GroupedList.gap),
    child: Material(
      color: context.card,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(borderRadius: GroupedList.radiusOf(index, count)),
      child: child,
    ),
  );
}

/// Connected button group (Material 3 Expressive), in place of a segmented button: pill buttons
/// side by side with a small gap. The selected one is filled and fully round; the others are pale,
/// with tighter corners where they meet a neighbour. Shapes spring between the two.
class ConnectedButtons<T> extends StatelessWidget {
  const ConnectedButtons({super.key, required this.segments, required this.selected, required this.onChanged});
  final List<(T, String)> segments;
  final T selected;
  final ValueChanged<T> onChanged;

  static const _round = Radius.circular(20);
  static const _inner = Radius.circular(8);

  @override
  Widget build(BuildContext context) {
    final n = segments.length;
    return Row(
      children: [
        for (final (i, (value, label)) in segments.indexed) ...[
          if (i > 0) const SizedBox(width: 2),
          Expanded(child: _segment(context, value, label, i, n)),
        ],
      ],
    );
  }

  Widget _segment(BuildContext context, T value, String label, int i, int n) {
    final on = value == selected;
    final radius = on
        ? const BorderRadius.all(_round)
        : BorderRadius.horizontal(left: i == 0 ? _round : _inner, right: i == n - 1 ? _round : _inner);
    final fg = on ? context.colors.onPrimary : context.colors.onSurface;
    return Semantics(
      button: true,
      selected: on,
      child: AnimatedContainer(
        duration: Motion.pick(context, Motion.medium),
        curve: Curves.easeOutBack,
        // At least 40 dp; grows with large text instead of clipping the label.
        constraints: const BoxConstraints(minHeight: 40),
        decoration: BoxDecoration(color: on ? context.colors.primary : context.card, borderRadius: radius),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            customBorder: RoundedRectangleBorder(borderRadius: radius),
            onTap: on
                ? null
                : () {
                    HapticFeedback.selectionClick();
                    onChanged(value);
                  },
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 40),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                child: Center(
                  child: Text(
                    label,
                    textAlign: TextAlign.center,
                    style: context.text.labelLarge?.copyWith(color: fg),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Large title that shrinks into the top bar as the page scrolls (Material 3 large top app bar,
/// as Android 16 Settings and Google's apps use), on the grouped-list grey. [back] adds the back
/// button for pushed screens.
Widget largeTitleBar(BuildContext context, String title, {List<Widget>? actions, bool back = false}) =>
    CollapsingTitleBar(
      title: title,
      actions: actions,
      leading: back
          ? IconButton(tooltip: 'Back', icon: HeroIcon(AppIcons.back), onPressed: () => Navigator.maybePop(context))
          : null,
    );

/// Pinned top bar whose big title shrinks and slides into the bar as the page scrolls, so the
/// title is always on screen (Android 16 Settings style). Flutter's own large app bar instead
/// clips the big title under the bar and only shows the small one once fully collapsed,
/// leaving a stretch of scrolling with no title at all.
class CollapsingTitleBar extends StatelessWidget {
  const CollapsingTitleBar({super.key, required this.title, this.leading, this.actions});
  final String title;
  final Widget? leading;
  final List<Widget>? actions;

  @override
  Widget build(BuildContext context) => SliverPersistentHeader(
    pinned: true,
    delegate: _CollapsingTitleDelegate(
      title: title,
      leading: leading,
      actions: actions ?? const [],
      top: MediaQuery.paddingOf(context).top,
      background: context.groupedPage,
      big: context.text.headlineMedium!,
      small: context.text.titleLarge!,
      textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.5),
    ),
  );
}

class _CollapsingTitleDelegate extends SliverPersistentHeaderDelegate {
  _CollapsingTitleDelegate({
    required this.title,
    required this.leading,
    required this.actions,
    required this.top,
    required this.background,
    required this.big,
    required this.small,
    required this.textScaler,
  });
  final String title;
  final Widget? leading;
  final List<Widget> actions;
  final double top;
  final Color background;
  final TextStyle big, small;
  final TextScaler textScaler;

  static const _bar = 64.0;
  static const _extra = 72.0;

  @override
  double get minExtent => top + _bar;

  @override
  double get maxExtent => top + _bar + _extra;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlapsContent) {
    final t = (shrinkOffset / _extra).clamp(0.0, 1.0);
    final height = (maxExtent - shrinkOffset).clamp(minExtent, maxExtent);
    // The title is laid out at the big size and scaled down, so it moves as one piece.
    final scale = 1 - t * (1 - small.fontSize! / big.fontSize!);
    final painter = TextPainter(
      text: TextSpan(text: title, style: big),
      maxLines: 1,
      textScaler: textScaler,
      textDirection: TextDirection.ltr,
    )..layout();
    final textH = painter.height;
    painter.dispose();
    final left = lerpDouble(20, leading != null ? 64 : 20, t)!;
    // Expanded: 20 dp above the bottom edge. Collapsed: centred in the bar.
    final bottom = lerpDouble(20, (_bar - textH * scale) / 2, t)!;
    final reserve = actions.length * 48.0 * t + 16;

    return Material(
      color: background,
      child: SizedBox(
        height: height,
        child: Stack(
          children: [
            Positioned(
              left: left,
              right: reserve,
              bottom: bottom,
              child: Transform.scale(
                scale: scale,
                alignment: Alignment.bottomLeft,
                child: Semantics(
                  header: true,
                  child: Text(
                    title,
                    style: big.copyWith(color: Theme.of(context).colorScheme.onSurface),
                    textScaler: textScaler,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
            ),
            Positioned(
              top: top,
              left: 4,
              right: 4,
              height: _bar,
              child: Row(children: [?leading, const Spacer(), ...actions]),
            ),
          ],
        ),
      ),
    );
  }

  @override
  bool shouldRebuild(_CollapsingTitleDelegate old) =>
      old.title != title ||
      old.leading != leading ||
      old.actions != actions ||
      old.top != top ||
      old.background != background ||
      old.big != big ||
      old.textScaler != textScaler;
}

/// Page colour behind grouped lists: light grey so white tiles stand out; in dark mode the page
/// stays dark and tiles are a shade lighter.
extension GroupedPage on BuildContext {
  Color get groupedPage => isDark ? colors.surface : colors.surfaceContainer;
}

/// Section title, as current Android draws them: sentence case in the accent colour, lined up
/// with the content inside the tiles below (12 dp margin + 16 dp padding).
class SectionLabel extends StatelessWidget {
  const SectionLabel(this.text, {super.key, this.padding = const EdgeInsets.fromLTRB(28, 20, 16, 8), this.trailing});
  final String text;
  final EdgeInsets padding;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
    padding: padding,
    child: Row(
      children: [
        Expanded(
          child: Text(text, style: context.text.titleSmall?.copyWith(color: context.colors.primary)),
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
    alignment: const Alignment(0, -0.4),
    child: AnimatedOpacity(opacity: _show ? 1 : 0, duration: Motion.fast, child: const LoadingIndicator()),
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
    sheetAnimationStyle: sheetMotion(context),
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
    sheetAnimationStyle: sheetMotion(context),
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
    sheetAnimationStyle: sheetMotion(context),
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
