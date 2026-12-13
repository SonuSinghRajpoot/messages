import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/design.dart';
import '../theme/icons.dart';
import '../theme/motion.dart';

enum ToastKind { success, info, error }

OverlayEntry? _current;
GlobalKey<_TopToastState>? _currentKey;

/// A small themed notification that rises in near the bottom (thumb reach), then hides on its own.
/// Success shows an animated check; an optional [action] (e.g. Undo) sits on the right.
void showToast(
  BuildContext context,
  String text, {
  String? subtitle,
  String? action,
  VoidCallback? onAction,
  ToastKind kind = ToastKind.success,
}) {
  final overlay = Overlay.maybeOf(context, rootOverlay: true);
  if (overlay == null) return;
  _current?.remove();
  final key = GlobalKey<_TopToastState>();
  late final OverlayEntry entry;
  entry = OverlayEntry(
    builder: (_) => _TopToast(
      key: key,
      text: text,
      subtitle: subtitle,
      action: action,
      onAction: onAction,
      kind: kind,
      onGone: () {
        if (_current == entry) {
          _current = null;
          _currentKey = null;
        }
        if (entry.mounted) entry.remove();
      },
    ),
  );
  _current = entry;
  _currentKey = key;
  overlay.insert(entry);
}

/// Hides the visible toast, if any.
void hideToast() => _currentKey?.currentState?.dismiss();

class _TopToast extends StatefulWidget {
  const _TopToast({
    super.key,
    required this.text,
    required this.kind,
    required this.onGone,
    this.subtitle,
    this.action,
    this.onAction,
  });
  final String text;
  final String? subtitle, action;
  final VoidCallback? onAction;
  final ToastKind kind;
  final VoidCallback onGone;

  @override
  State<_TopToast> createState() => _TopToastState();
}

class _TopToastState extends State<_TopToast> with SingleTickerProviderStateMixin {
  /// Height of the tab bar / chat composer plus a gap.
  static const _clearance = 84.0;

  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 350),
    reverseDuration: const Duration(milliseconds: 240),
  );
  late final Animation<double> _curve = CurvedAnimation(
    parent: _c,
    curve: Motion.decelerate,
    reverseCurve: Motion.accelerate,
  );
  Timer? _timer;
  double _drag = 0;
  bool _leaving = false;
  bool _initDone = false;

  @override
  void initState() {
    super.initState();
    _timer = Timer(Duration(milliseconds: widget.action != null ? 4000 : 2500), dismiss);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initDone) return;
    _initDone = true;
    if (MediaQuery.disableAnimationsOf(context)) {
      _c.value = 1;
    } else {
      _c.forward();
    }
  }

  void dismiss() {
    if (_leaving || !mounted) return;
    _leaving = true;
    _timer?.cancel();
    if (MediaQuery.disableAnimationsOf(context)) {
      widget.onGone();
    } else {
      _c.reverse().whenComplete(widget.onGone);
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Sits above the tab bar / message box and the keyboard, so it never covers them.
    final mq = MediaQuery.of(context);
    final bottom = math.max(mq.viewInsets.bottom, mq.padding.bottom) + _clearance;
    final scheme = Theme.of(context).colorScheme;
    final accent = switch (widget.kind) {
      ToastKind.success => context.success,
      ToastKind.info => scheme.primary,
      ToastKind.error => context.danger,
    };

    final card = Material(
      color: context.isDark ? scheme.surfaceContainerHigh : scheme.surfaceContainerLowest,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppDesign.itemRadius),
        side: BorderSide(color: context.border),
      ),
      shadowColor: Colors.transparent,
      child: Padding(
        padding: EdgeInsets.fromLTRB(14, 12, widget.action != null ? 6 : 16, 12),
        child: Row(
          children: [
            switch (widget.kind) {
              ToastKind.success => AnimatedCheck(color: accent),
              ToastKind.info => HeroIcon(AppIcons.info, size: 26, color: accent),
              ToastKind.error => HeroIcon(AppIcons.warning, size: 26, color: accent),
            },
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(widget.text, style: context.text.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
                  if (widget.subtitle != null) ...[
                    const SizedBox(height: 1),
                    Text(
                      widget.subtitle!,
                      style: context.text.bodySmall?.copyWith(
                        color: context.textSecondary,
                        fontWeight: FontWeight.w400,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (widget.action != null)
              TextButton(
                onPressed: () {
                  HapticFeedback.selectionClick();
                  widget.onAction?.call();
                  dismiss();
                },
                child: Text(widget.action!),
              ),
          ],
        ),
      ),
    );

    return Positioned(
      bottom: bottom,
      left: AppDesign.screenH,
      right: AppDesign.screenH,
      child: SafeArea(
        top: false,
        bottom: false,
        child: GestureDetector(
          // Swipe down to dismiss early.
          onVerticalDragUpdate: (d) => setState(() => _drag = math.max(0, _drag + d.delta.dy)),
          onVerticalDragEnd: (d) {
            if (_drag > 24 || (d.primaryVelocity ?? 0) > 300) {
              dismiss();
            } else {
              setState(() => _drag = 0);
            }
          },
          child: AnimatedBuilder(
            animation: _curve,
            builder: (context, child) => Transform.translate(
              offset: Offset(0, _drag + (1 - _curve.value) * (bottom + 72)),
              child: Opacity(opacity: _curve.value.clamp(0, 1), child: child),
            ),
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(AppDesign.itemRadius),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: context.isDark ? 0.35 : 0.08),
                    blurRadius: 18,
                    offset: const Offset(0, 6),
                  ),
                ],
              ),
              child: Semantics(liveRegion: true, child: card),
            ),
          ),
        ),
      ),
    );
  }
}

/// Success mark: a circle draws itself, then the check strokes in and pops with a small bounce.
class AnimatedCheck extends StatefulWidget {
  const AnimatedCheck({super.key, required this.color, this.size = 28});
  final Color color;
  final double size;

  @override
  State<AnimatedCheck> createState() => _AnimatedCheckState();
}

class _AnimatedCheckState extends State<AnimatedCheck> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 420));
  late final Animation<double> _circle = CurvedAnimation(
    parent: _c,
    curve: const Interval(0.0, 0.55, curve: Curves.easeInOutCubic),
  );
  late final Animation<double> _check = CurvedAnimation(
    parent: _c,
    curve: const Interval(0.4, 0.85, curve: Curves.easeOutCubic),
  );
  // Subtle settle at the end: 1 → 1.08 → 1.
  late final Animation<double> _scale = TweenSequence([
    TweenSequenceItem(tween: ConstantTween(1.0), weight: 60),
    TweenSequenceItem(tween: Tween(begin: 1.0, end: 1.08).chain(CurveTween(curve: Curves.easeOut)), weight: 20),
    TweenSequenceItem(tween: Tween(begin: 1.08, end: 1.0).chain(CurveTween(curve: Curves.easeInOut)), weight: 20),
  ]).animate(_c);
  bool _initDone = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initDone) return;
    _initDone = true;
    if (MediaQuery.disableAnimationsOf(context)) {
      _c.value = 1;
    } else {
      _c.forward();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _c,
    builder: (context, _) => Transform.scale(
      scale: _scale.value,
      child: CustomPaint(
        size: Size.square(widget.size),
        painter: _CheckPainter(widget.color, _circle.value, _check.value),
      ),
    ),
  );
}

class _CheckPainter extends CustomPainter {
  _CheckPainter(this.color, this.circle, this.check);
  final Color color;
  final double circle, check;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width;
    final stroke = s * 0.085;
    final rect = Rect.fromLTWH(stroke / 2, stroke / 2, s - stroke, s - stroke);
    // Soft fill appears with the circle, so the mark reads as a badge.
    canvas.drawOval(rect, Paint()..color = color.withValues(alpha: 0.14 * circle));
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    if (circle > 0) canvas.drawArc(rect, -math.pi / 2, 2 * math.pi * circle, false, paint);
    if (check > 0) {
      final path = Path()
        ..moveTo(s * 0.29, s * 0.52)
        ..lineTo(s * 0.44, s * 0.66)
        ..lineTo(s * 0.72, s * 0.37);
      for (final m in path.computeMetrics()) {
        canvas.drawPath(m.extractPath(0, m.length * check), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_CheckPainter old) => old.circle != circle || old.check != check || old.color != color;
}
