import 'package:flutter/material.dart';

/// Material 3 motion tokens (Flutter's [Durations] and [Easing]), under short names.
class Motion {
  Motion._();
  static const Duration fast = Durations.short4; // 200 ms
  static const Duration medium = Durations.medium2; // 300 ms
  static const Duration slow = Durations.long1; // 450 ms
  static const Curve emphasized = Curves.easeInOutCubicEmphasized; // M3 "emphasized"
  static const Curve decelerate = Easing.emphasizedDecelerate;
  static const Curve accelerate = Easing.emphasizedAccelerate;
  static const Curve standard = Easing.standard;

  /// Respects Android's "Remove animations" accessibility setting.
  static Duration pick(BuildContext context, Duration d) => MediaQuery.disableAnimationsOf(context) ? Duration.zero : d;
}

/// Fades a sliver in when it is first built. Give it a key that changes with the content
/// (e.g. the selected chip) so switching shows a quick fade instead of a one-frame swap.
class SliverFadeIn extends StatefulWidget {
  const SliverFadeIn({super.key, required this.sliver});
  final Widget sliver;

  @override
  State<SliverFadeIn> createState() => _SliverFadeInState();
}

class _SliverFadeInState extends State<SliverFadeIn> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: Motion.fast);
  late final Animation<double> _a = CurvedAnimation(parent: _c, curve: Motion.decelerate);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_c.isDismissed) {
      Motion.pick(context, Motion.fast) == Duration.zero ? _c.value = 1 : _c.forward();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SliverFadeTransition(opacity: _a, sliver: widget.sliver);
}

/// List row that leaves by fading and lifting up while its space closes, so the rows below
/// slide up into place. With [appearing] it plays the same motion in reverse (undo).
class RowTransition extends StatefulWidget {
  const RowTransition({super.key, required this.removing, this.appearing = false, this.onRemoved, required this.child});
  final bool removing, appearing;
  final VoidCallback? onRemoved;
  final Widget child;

  static const duration = Duration(milliseconds: 480);

  @override
  State<RowTransition> createState() => _RowTransitionState();
}

class _RowTransitionState extends State<RowTransition> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: RowTransition.duration,
    value: widget.appearing ? 0 : 1,
  );

  // Value 1 = fully shown. Leaving runs 1 → 0: fade and lift first, then the gap closes.
  late final Animation<double> _fade = CurvedAnimation(
    parent: _c,
    curve: const Interval(0.45, 1, curve: Curves.easeOut),
  );
  late final Animation<double> _size = CurvedAnimation(
    parent: _c,
    curve: const Interval(0, 0.8, curve: Curves.easeInOutCubic),
  );
  late final Animation<Offset> _lift = Tween(begin: const Offset(0, -0.25), end: Offset.zero).animate(_fade);
  bool _initDone = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initDone) return;
    _initDone = true;
    if (widget.appearing) {
      if (MediaQuery.disableAnimationsOf(context)) {
        _c.value = 1;
      } else {
        _c.forward();
      }
    }
    if (widget.removing) _leave();
  }

  @override
  void didUpdateWidget(RowTransition old) {
    super.didUpdateWidget(old);
    if (widget.removing && !old.removing) _leave();
  }

  void _leave() {
    if (MediaQuery.disableAnimationsOf(context)) {
      _c.value = 0;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.onRemoved?.call();
      });
      return;
    }
    _c.reverse().whenComplete(() {
      if (mounted) widget.onRemoved?.call();
    });
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizeTransition(
    sizeFactor: _size,
    alignment: Alignment.topCenter,
    child: FadeTransition(
      opacity: _fade,
      child: SlideTransition(position: _lift, child: widget.child),
    ),
  );
}
