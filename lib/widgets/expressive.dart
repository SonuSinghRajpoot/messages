import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/icons.dart';
import '../theme/motion.dart';

/// Material 3 Expressive loading indicator: a rounded shape that turns while it morphs through
/// a few soft forms (flower, pentagon, cookie, clover...). For short waits whose length is
/// unknown. With "Remove animations" on it shows one still shape. Flutter has none built in.
class LoadingIndicator extends StatefulWidget {
  const LoadingIndicator({super.key, this.size = 48, this.color});
  final double size;
  final Color? color;

  @override
  State<LoadingIndicator> createState() => _LoadingIndicatorState();
}

class _LoadingIndicatorState extends State<LoadingIndicator> with SingleTickerProviderStateMixin {
  // One full cycle through all the shapes.
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 4550));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _c.stop();
      _c.value = 0;
    } else if (!_c.isAnimating) {
      _c.repeat();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Loading',
    child: SizedBox.square(
      dimension: widget.size,
      child: RepaintBoundary(
        child: CustomPaint(painter: _MorphPainter(_c, widget.color ?? Theme.of(context).colorScheme.primary)),
      ),
    ),
  );
}

/// Each shape is a circle with [lobes] soft bumps of depth [depth] (share of the radius).
const _shapes = <(int lobes, double depth)>[(8, 0.10), (5, 0.09), (9, 0.07), (4, 0.15), (12, 0.05), (6, 0.11), (0, 0)];

class _MorphPainter extends CustomPainter {
  _MorphPainter(this.anim, this.color) : super(repaint: anim);
  final Animation<double> anim;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final n = _shapes.length;
    final pos = anim.value * n;
    final i = pos.floor() % n;
    final next = (i + 1) % n;
    // Hold each shape briefly, then a quick springy morph into the next.
    final f = pos - pos.floor();
    final t = Curves.easeOutBack.transform(((f - 0.45) / 0.55).clamp(0.0, 1.0));
    // Turns steadily, with a little extra spin during each morph.
    final turn = anim.value * 2 * math.pi * 3 + t * math.pi / 4;

    final c = size.center(Offset.zero);
    // The shape fills about 80% of the box, as in the spec (38 dp shape in a 48 dp box).
    final base = size.shortestSide * 0.40 * 0.88;
    double radius(int s, double a) {
      final (lobes, depth) = _shapes[s];
      return base * (1 + depth * math.cos(lobes * a));
    }

    final path = Path();
    const steps = 120;
    for (var k = 0; k <= steps; k++) {
      final a = k / steps * 2 * math.pi;
      final r = radius(i, a) + (radius(next, a) - radius(i, a)) * t;
      final p = c + Offset(math.cos(a + turn), math.sin(a + turn)) * r;
      k == 0 ? path.moveTo(p.dx, p.dy) : path.lineTo(p.dx, p.dy);
    }
    path.close();
    canvas.drawPath(path, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_MorphPainter old) => old.color != color;
}

/// Material 3 Expressive progress bar: the done part is a wave that ripples while it fills,
/// then a gap, the flat track and a stop dot. With no [value] a wavy stretch sweeps across.
/// With "Remove animations" on the wave holds still.
class WavyProgress extends StatefulWidget {
  const WavyProgress({super.key, this.value, this.color, this.trackColor, this.thickness = 4});
  final double? value;
  final Color? color, trackColor;
  final double thickness;

  @override
  State<WavyProgress> createState() => _WavyProgressState();
}

class _WavyProgressState extends State<WavyProgress> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1800));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _c.stop();
    } else if (!_c.isAnimating) {
      _c.repeat();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = Theme.of(context).colorScheme;
    final v = widget.value;
    return Semantics(
      label: 'Progress',
      value: v == null ? null : '${(v.clamp(0, 1) * 100).round()}%',
      child: SizedBox(
        height: widget.thickness * 2.5,
        width: double.infinity,
        child: RepaintBoundary(
          child: CustomPaint(
            painter: _WavePainter(
              _c,
              v?.clamp(0.0, 1.0).toDouble(),
              widget.color ?? s.primary,
              widget.trackColor ?? s.secondaryContainer,
              widget.thickness,
            ),
          ),
        ),
      ),
    );
  }
}

class _WavePainter extends CustomPainter {
  _WavePainter(this.anim, this.value, this.color, this.track, this.thickness) : super(repaint: anim);
  final Animation<double> anim;
  final double? value;
  final Color color, track;
  final double thickness;

  static const _wavelength = 40.0;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, mid = size.height / 2;
    final amp = (size.height - thickness) / 2 * 0.9;
    final gap = thickness;
    final phase = anim.value * 2 * math.pi;
    Paint stroke(Color c) => Paint()
      ..color = c
      ..strokeWidth = thickness
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;

    // The wave from x0 to x1, flattening for the last bit so its ends meet the track smoothly.
    void wave(double x0, double x1) {
      if (x1 - x0 < 1) return;
      final p = Path()..moveTo(x0, mid);
      for (var x = x0; x <= x1; x += 2) {
        final edge = math.min(1.0, math.min(x - x0, x1 - x) / 12);
        p.lineTo(x, mid + math.sin(x / _wavelength * 2 * math.pi - phase) * amp * edge);
      }
      canvas.drawPath(p, stroke(color));
    }

    void line(double x0, double x1, Color c) {
      if (x1 - x0 > 0) canvas.drawLine(Offset(x0, mid), Offset(x1, mid), stroke(c));
    }

    final r = thickness / 2;
    final v = value;
    if (v != null) {
      final end = r + (w - 2 * r) * v;
      wave(r, end);
      if (v < 1) {
        line(math.min(w - r, end + gap + thickness), w - r, track);
        // Stop dot at the end of the track.
        canvas.drawCircle(Offset(w - r, mid), r, Paint()..color = color);
      }
    } else {
      // A wavy stretch, 40% of the width, sweeping across on the track.
      final len = w * 0.4;
      final x0 = -len + (w + len) * anim.value;
      final a = x0.clamp(r, w - r), b = (x0 + len).clamp(r, w - r);
      line(r, a - gap - thickness, track);
      wave(a, b);
      line(b + gap + thickness, w - r, track);
    }
  }

  @override
  bool shouldRepaint(_WavePainter old) => old.value != value || old.color != color || old.track != track;
}

/// Shared Expressive spring for sheets: a quick rise with a small overshoot that settles.
const sheetSpring = AnimationStyle(
  curve: Cubic(0.25, 1.12, 0.45, 1.0),
  duration: Duration(milliseconds: 380),
  reverseCurve: Easing.emphasizedAccelerate,
  reverseDuration: Duration(milliseconds: 200),
);

/// Sheet motion that also honours "Remove animations".
AnimationStyle sheetMotion(BuildContext context) =>
    Motion.pick(context, Motion.fast) == Duration.zero ? AnimationStyle.noAnimation : sheetSpring;

/// One item of an [ExpressiveMenu]. A non-null [checked] makes it an on/off item.
class MenuEntry {
  const MenuEntry(this.label, this.onTap, {this.checked});
  final String label;
  final VoidCallback onTap;
  final bool? checked;
}

/// Material 3 Expressive ⋮ menu: a rounder container, a rounded highlight inset on each item,
/// small gaps between groups of items, and a check on on/off items. Flutter's popup menu is
/// the older style, so this is built on MenuAnchor.
class ExpressiveMenu extends StatelessWidget {
  const ExpressiveMenu({super.key, required this.groups, this.tooltip = 'More options'});
  final List<List<MenuEntry>> groups;
  final String tooltip;

  @override
  Widget build(BuildContext context) {
    final s = Theme.of(context).colorScheme;
    final shown = [
      for (final g in groups)
        if (g.isNotEmpty) g,
    ];
    return MenuAnchor(
      style: MenuStyle(
        backgroundColor: WidgetStatePropertyAll(s.surfaceContainerLow),
        surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
        elevation: const WidgetStatePropertyAll(3),
        shape: const WidgetStatePropertyAll(
          RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(20))),
        ),
        padding: const WidgetStatePropertyAll(EdgeInsets.all(4)),
      ),
      menuChildren: [
        for (final (gi, g) in shown.indexed) ...[
          if (gi > 0)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 12),
              child: Divider(height: 1, thickness: 1, color: s.outlineVariant.withValues(alpha: 0.5)),
            ),
          for (final e in g)
            MenuItemButton(
              onPressed: e.onTap,
              style: ButtonStyle(
                shape: const WidgetStatePropertyAll(
                  RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(12))),
                ),
                minimumSize: const WidgetStatePropertyAll(Size(200, 48)),
                padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 12)),
                backgroundColor: WidgetStatePropertyAll(e.checked == true ? s.secondaryContainer : null),
              ),
              trailingIcon: e.checked == true
                  ? HeroIcon(AppIcons.check, size: 20, color: s.onSecondaryContainer)
                  : null,
              semanticsLabel: e.checked == null ? null : '${e.label}, ${e.checked! ? 'on' : 'off'}',
              child: Text(e.label, style: Theme.of(context).textTheme.bodyLarge),
            ),
        ],
      ],
      builder: (context, c, _) =>
          IconButton(tooltip: tooltip, icon: HeroIcon(AppIcons.more), onPressed: () => c.isOpen ? c.close() : c.open()),
    );
  }
}

/// Gives its child a small spring (a dip, a slight overshoot, then settle) each time
/// [active] turns on, as Expressive chips and toggles do. Still with "Remove animations".
class SpringOnSelect extends StatefulWidget {
  const SpringOnSelect({super.key, required this.active, required this.child});
  final bool active;
  final Widget child;

  @override
  State<SpringOnSelect> createState() => _SpringOnSelectState();
}

class _SpringOnSelectState extends State<SpringOnSelect> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 380),
    value: 1,
  );

  @override
  void didUpdateWidget(SpringOnSelect old) {
    super.didUpdateWidget(old);
    if (widget.active && !old.active && !MediaQuery.disableAnimationsOf(context)) _c.forward(from: 0);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _c,
    child: widget.child,
    builder: (context, child) =>
        Transform.scale(scale: 0.92 + 0.08 * Curves.easeOutBack.transform(_c.value), child: child),
  );
}
