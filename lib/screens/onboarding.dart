import 'package:animations/animations.dart';
import 'package:flutter/material.dart';

import '../app_model.dart';
import '../engine.dart';
import '../theme/design.dart';
import '../theme/icons.dart';
import '../theme/motion.dart';
import '../widgets/expressive.dart';

/// First run (SPEC §4): default SMS app, then each permission with its reason. Everything optional
/// except the default role, which Android needs for receiving and sending.
class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key});

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _Step {
  const _Step(this.key, this.icon, this.title, this.body, this.button, this.run, this.done);
  final String key, icon, title, body, button;
  final Future<void> Function() run;
  final bool Function(AppModel) done;
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  int _i = 0;

  late final List<_Step> _steps = [
    _Step(
      'welcome',
      AppIcons.chats,
      'Welcome to Messages',
      'Messages sorted into Personal, Transactions, OTP, Bills and Offers. Bill reminders, OTP copy in one tap and scam warnings.\n\nEverything stays on your phone.',
      'Get started',
      () async {},
      (_) => false,
    ),
    _Step(
      'default',
      AppIcons.sparkles,
      'Set Messages as your default SMS app',
      'Android only lets the default SMS app receive and send messages. You can switch back any time in system settings.',
      'Set as default',
      () => Engine.call('requestDefaultSms'),
      (m) => m.isDefault,
    ),
    _Step(
      'preview',
      AppIcons.mailOpen,
      'Look around first?',
      "Messages isn't your default SMS app yet. Allow it to read your messages so you can try it. Sending, new-message alerts and bill reminders start once it is the default.",
      'Allow reading',
      () => Engine.call('requestPermission', {'name': 'sms'}),
      (m) => m.isDefault || m.state['sms'] == true,
    ),
    _Step(
      'notifications',
      AppIcons.bell,
      'Allow notifications',
      'So you see new messages and OTPs as soon as they arrive.',
      'Allow',
      () => Engine.call('requestPermission', {'name': 'notifications'}),
      (m) => m.state['notifications'] == true,
    ),
    _Step(
      'contacts',
      AppIcons.user,
      'Allow contacts',
      'Shows names instead of numbers. Contacts never leave your phone.',
      'Allow',
      () => Engine.call('requestPermission', {'name': 'contacts'}),
      (m) => m.state['contacts'] == true,
    ),
    _Step(
      'phone',
      AppIcons.sim,
      'Allow SIM access',
      'Lets you pick which SIM sends each message on a dual-SIM phone.',
      'Allow',
      () => Engine.call('requestPermission', {'name': 'phone'}),
      (m) => m.state['phone'] == true,
    ),
    _Step(
      'alarms',
      AppIcons.clock,
      'Allow alarms & reminders',
      'Bill reminders need this to arrive at exactly the right time.',
      'Allow',
      () => Engine.call('openExactAlarm'),
      (m) => m.state['exactAlarm'] == true,
    ),
    _Step(
      'done',
      AppIcons.check,
      "You're all set",
      'Your messages are ready.',
      'Open Messages',
      () async {},
      (_) => false,
    ),
  ];

  Future<void> _primary() async {
    final m = AppScope.read(context);
    final step = _steps[_i];
    if (step.key == 'done') {
      await m.set('onboardingDone', true);
      return;
    }
    await step.run();
    await m.refreshState();
    if ((step.key == 'default' && m.isDefault) || step.key == 'preview') {
      Engine.call('syncSearch');
      if (m.isDefault) Engine.call('startScan');
      m.refreshConversations();
    }
    if (step.key == 'alarms') return; // Comes back through onResume; user taps Next.
    _next();
  }

  void _next() {
    final m = AppScope.read(context);
    var n = _i + 1;
    while (n < _steps.length - 1 && _steps[n].done(m)) {
      n++;
    }
    setState(() => _i = n);
  }

  @override
  Widget build(BuildContext context) {
    final m = AppScope.of(context);
    final step = _steps[_i];
    final granted = step.done(m);
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 24, 24, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Standard Material 3 progress bar, animating between steps.
              TweenAnimationBuilder<double>(
                tween: Tween(end: (_i + 1) / _steps.length),
                duration: Motion.medium,
                curve: Motion.standard,
                builder: (context, v, _) => WavyProgress(value: v),
              ),
              const SizedBox(height: 8),
              Text(
                'Step ${_i + 1} of ${_steps.length}',
                style: context.text.labelMedium?.copyWith(color: context.textSecondary),
              ),
              Expanded(
                // Material's shared-axis (horizontal) transition for step-by-step flows.
                child: PageTransitionSwitcher(
                  duration: Motion.slow,
                  transitionBuilder: (child, a, b) => SharedAxisTransition(
                    animation: a,
                    secondaryAnimation: b,
                    transitionType: SharedAxisTransitionType.horizontal,
                    fillColor: Colors.transparent,
                    child: child,
                  ),
                  child: Column(
                    key: ValueKey(_i),
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: 80,
                        height: 80,
                        decoration: BoxDecoration(
                          color: context.colors.primaryContainer,
                          borderRadius: BorderRadius.circular(AppDesign.cardRadius),
                        ),
                        alignment: Alignment.center,
                        child: HeroIcon(step.icon, size: 38, color: context.colors.onPrimaryContainer),
                      ),
                      const SizedBox(height: 28),
                      Text(step.title, style: context.text.headlineMedium),
                      const SizedBox(height: 12),
                      Text(
                        step.body,
                        style: context.text.bodyLarge?.copyWith(color: context.textSecondary, height: 1.45),
                      ),
                      if (granted) ...[
                        const SizedBox(height: 16),
                        Row(
                          children: [
                            HeroIcon(AppIcons.check, size: 20, color: context.success),
                            const SizedBox(width: 6),
                            Text('Done', style: context.text.labelLarge?.copyWith(color: context.success)),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              // Thumb zone: secondary left, primary right.
              Row(
                children: [
                  if (step.key != 'welcome' && step.key != 'done')
                    TextButton(onPressed: _next, child: Text(granted || step.key == 'alarms' ? 'Next' : 'Not now')),
                  const Spacer(),
                  if (!granted)
                    FilledButton(onPressed: _primary, child: Text(step.button))
                  else
                    FilledButton(onPressed: _next, child: const Text('Continue')),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
