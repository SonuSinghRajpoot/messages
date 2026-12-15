import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mysms/widgets/expressive.dart';

void main() {
  Widget host(Widget child) => MaterialApp(home: Scaffold(body: Center(child: child)));

  testWidgets('loading indicator and wavy bars paint through their cycle', (t) async {
    await t.pumpWidget(
      host(
        const Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            LoadingIndicator(),
            SizedBox(width: 300, child: WavyProgress(value: 0.4)),
            SizedBox(width: 300, child: WavyProgress()),
            SizedBox(width: 300, child: WavyProgress(value: 1)),
          ],
        ),
      ),
    );
    for (var i = 0; i < 30; i++) {
      await t.pump(const Duration(milliseconds: 170));
    }
    expect(t.takeException(), isNull);
  });

  testWidgets('menu opens, shows groups and runs the tapped item', (t) async {
    var tapped = '';
    await t.pumpWidget(
      host(
        ExpressiveMenu(
          groups: [
            [MenuEntry('One', () => tapped = 'one')],
            [MenuEntry('Two', () => tapped = 'two', checked: true)],
          ],
        ),
      ),
    );
    await t.tap(find.byType(IconButton));
    await t.pumpAndSettle();
    expect(find.text('One'), findsOneWidget);
    await t.tap(find.text('Two'));
    await t.pumpAndSettle();
    expect(tapped, 'two');
  });
}
