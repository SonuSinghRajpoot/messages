import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../engine.dart';

/// Slides away a keyboard space Flutter is still holding after the app returns
/// (see MainActivity.resyncKeyboardInsets), with the same motion as closing the keyboard.
///
/// When Android reports the keyboard closed but Flutter still has a bottom inset, this
/// animates that inset to zero; Android's real insets then arrive and take over.
class KeyboardResync extends StatefulWidget {
  const KeyboardResync({super.key, required this.child});
  final Widget child;

  static const duration = Duration(milliseconds: 280);

  static DateTime? _keyboardExpectedUntil;

  /// Called when a screen is about to reopen the keyboard (you were typing when you left):
  /// the keyboard space is then kept rather than slid away.
  static void expectKeyboard() => _keyboardExpectedUntil = DateTime.now().add(const Duration(milliseconds: 1500));

  @override
  State<KeyboardResync> createState() => _KeyboardResyncState();
}

class _KeyboardResyncState extends State<KeyboardResync> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: KeyboardResync.duration);
  StreamSubscription<EngineEvent>? _sub;

  /// The stale keyboard height being slid away; null when nothing is overridden.
  double? _from;

  @override
  void initState() {
    super.initState();
    _sub = Engine.events.where((e) => e.type == 'keyboardClosed').listen((_) {
      if (!mounted) return;
      final until = KeyboardResync._keyboardExpectedUntil;
      if (until != null && DateTime.now().isBefore(until)) {
        // The keyboard is coming back. Safety net: if it didn't, use the real insets.
        Future.delayed(const Duration(milliseconds: 1200), () => Engine.call('applyInsets'));
        return;
      }
      final stale = MediaQuery.viewInsetsOf(context).bottom;
      if (stale <= 0) return;
      if (MediaQuery.disableAnimationsOf(context)) {
        Engine.call('applyInsets');
        return;
      }
      setState(() => _from = stale);
      _c.forward(from: 0).whenComplete(() => Engine.call('applyInsets'));
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final from = _from;
    if (from == null) return widget.child;
    final mq = MediaQuery.of(context);
    // Real insets have caught up: stop overriding.
    if (_c.isCompleted && mq.viewInsets.bottom == 0) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() => _from = null);
      });
    }
    return AnimatedBuilder(
      animation: _c,
      builder: (context, child) {
        // Android's keyboard-close easing.
        final slid = from * (1 - Easing.emphasizedDecelerate.transform(_c.value));
        final bottom = math.min(mq.viewInsets.bottom, slid);
        return MediaQuery(
          data: mq.copyWith(viewInsets: mq.viewInsets.copyWith(bottom: bottom)),
          child: child!,
        );
      },
      child: widget.child,
    );
  }
}
