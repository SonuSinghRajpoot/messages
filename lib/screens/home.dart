import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_model.dart';
import '../theme/icons.dart';
import '../theme/motion.dart';
import '../widgets/common.dart';
import 'bills.dart';
import 'inbox.dart';
import 'settings.dart';
import 'update.dart';

enum HomeTab { messages, bills, settings }

/// Bottom tabs, as in Expenses: a [PageView] that slides between tabs (tap or swipe).
/// Each tab is kept alive, so it keeps its scroll position.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  static final _tab = ValueNotifier(HomeTab.messages);
  static void selectTab(HomeTab t) => _tab.value = t;

  /// While rows are selected, a tab puts its action bar here; it replaces the tab bar so the
  /// actions sit under the thumb.
  static final selectionBar = ValueNotifier<Widget?>(null);

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  late final PageController _pages = PageController(initialPage: HomeScreen._tab.value.index);

  /// Set while the page slides after a tab tap, so the in-between pages don't re-select tabs.
  bool _animating = false;

  @override
  void initState() {
    super.initState();
    HomeScreen._tab.addListener(_onTab);
    // A few seconds after launch, so it never competes with the first screen.
    Future.delayed(const Duration(seconds: 4), () {
      if (mounted) autoCheckForUpdate(context);
    });
  }

  @override
  void dispose() {
    HomeScreen._tab.removeListener(_onTab);
    _pages.dispose();
    super.dispose();
  }

  /// A tab was chosen (tab bar, back button or a notification): slide to it.
  Future<void> _onTab() async {
    final i = HomeScreen._tab.value.index;
    if (!_pages.hasClients || _pages.page?.round() == i) return;
    final dur = Motion.pick(context, Motion.medium);
    if (dur == Duration.zero) {
      _pages.jumpToPage(i);
      return;
    }
    _animating = true;
    await _pages.animateToPage(i, duration: dur, curve: Motion.emphasized);
    _animating = false;
  }

  @override
  Widget build(BuildContext context) {
    final m = AppScope.of(context);
    final due = m.billsDueSoon.length;
    return ValueListenableBuilder(
      valueListenable: HomeScreen.selectionBar,
      builder: (context, selectionBar, _) => ValueListenableBuilder(
        valueListenable: HomeScreen._tab,
        builder: (context, tab, _) => PopScope(
          canPop: tab == HomeTab.messages,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) HomeScreen.selectTab(HomeTab.messages);
          },
          child: Scaffold(
            // Grey page for the grouped lists on the tabs.
            backgroundColor: context.groupedPage,
            body: PageView(
              controller: _pages,
              // No swiping to another tab mid-selection.
              physics: selectionBar != null ? const NeverScrollableScrollPhysics() : null,
              onPageChanged: (i) {
                if (!_animating) HomeScreen.selectTab(HomeTab.values[i]);
              },
              children: const [
                _KeepAlive(child: InboxScreen()),
                _KeepAlive(child: BillsScreen()),
                _KeepAlive(child: SettingsScreen()),
              ],
            ),
            bottomNavigationBar: AnimatedSwitcher(
              duration: Motion.pick(context, Motion.fast),
              switchInCurve: Motion.decelerate,
              switchOutCurve: Motion.accelerate,
              transitionBuilder: (child, a) => FadeTransition(
                opacity: a,
                child: SlideTransition(
                  position: Tween(begin: const Offset(0, 0.25), end: Offset.zero).animate(a),
                  child: child,
                ),
              ),
              child:
                  selectionBar ??
                  NavigationBar(
                    key: const ValueKey('tabs'),
                    selectedIndex: tab.index,
                    onDestinationSelected: (i) {
                      HapticFeedback.selectionClick();
                      HomeScreen.selectTab(HomeTab.values[i]);
                    },
                    destinations: [
                      NavigationDestination(icon: HeroIcon(AppIcons.chats), label: 'Messages'),
                      NavigationDestination(
                        icon: Badge(
                          isLabelVisible: due > 0,
                          label: Text('$due'),
                          child: HeroIcon(AppIcons.calendarDays),
                        ),
                        label: 'Bills',
                      ),
                      NavigationDestination(icon: HeroIcon(AppIcons.settings), label: 'Settings'),
                    ],
                  ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Keeps a tab's state (scroll position, chip choice) while another tab is shown.
class _KeepAlive extends StatefulWidget {
  const _KeepAlive({required this.child});
  final Widget child;

  @override
  State<_KeepAlive> createState() => _KeepAliveState();
}

class _KeepAliveState extends State<_KeepAlive> with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return widget.child;
  }
}
