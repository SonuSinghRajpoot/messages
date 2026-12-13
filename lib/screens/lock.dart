import 'package:flutter/material.dart';

import '../app_model.dart';
import '../engine.dart';
import '../theme/design.dart';
import '../theme/icons.dart';

/// App lock (SPEC §15): locks on open and after 1 minute in the background.
class LockGate extends StatefulWidget {
  const LockGate({super.key, required this.child});
  final Widget child;

  @override
  State<LockGate> createState() => _LockGateState();
}

class _LockGateState extends State<LockGate> {
  bool? _locked;
  DateTime? _backgroundAt;
  bool _asking = false;
  late final AppLifecycleListener _life;

  @override
  void initState() {
    super.initState();
    _life = AppLifecycleListener(
      onHide: () => _backgroundAt ??= DateTime.now(),
      onShow: () {
        final m = AppScope.read(context);
        final at = _backgroundAt;
        _backgroundAt = null;
        if (m.appLock && at != null && DateTime.now().difference(at) > const Duration(minutes: 1)) {
          setState(() => _locked = true);
          _ask();
        }
      },
    );
  }

  @override
  void dispose() {
    _life.dispose();
    super.dispose();
  }

  Future<void> _ask() async {
    if (_asking) return;
    _asking = true;
    final ok = await Engine.call<bool>('authenticate', {'title': 'Unlock Messages'}) ?? false;
    _asking = false;
    if (ok && mounted) setState(() => _locked = false);
  }

  @override
  Widget build(BuildContext context) {
    final m = AppScope.of(context);
    if (!m.loaded) return widget.child;
    if (_locked == null) {
      _locked = m.appLock;
      if (_locked!) WidgetsBinding.instance.addPostFrameCallback((_) => _ask());
    }
    if (!m.appLock) _locked = false;
    return Stack(
      children: [
        widget.child,
        if (_locked == true)
          Positioned.fill(
            child: Material(
              color: context.colors.surface,
              child: SafeArea(
                child: Column(
                  children: [
                    const Spacer(),
                    Container(
                      width: 88,
                      height: 88,
                      decoration: BoxDecoration(color: context.colors.primaryContainer, shape: BoxShape.circle),
                      alignment: Alignment.center,
                      child: HeroIcon(AppIcons.lock, size: 40, color: context.colors.onPrimaryContainer),
                    ),
                    const SizedBox(height: 20),
                    Text('Messages is locked', style: context.text.headlineSmall),
                    const SizedBox(height: 6),
                    Text(
                      'Use your fingerprint, face or screen lock',
                      style: context.text.bodyMedium?.copyWith(color: context.textSecondary),
                    ),
                    const Spacer(),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
                      child: Align(
                        alignment: Alignment.centerRight,
                        child: FilledButton(onPressed: _ask, child: const Text('Unlock')),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}
