import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mysms/widgets/common.dart';

void main() {
  testWidgets('title stays visible inside the bar at every scroll position', (t) async {
    final scroll = ScrollController();
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CustomScrollView(
            controller: scroll,
            slivers: [
              const CollapsingTitleBar(title: 'Settings', leading: BackButton()),
              SliverList.list(children: [for (var i = 0; i < 60; i++) ListTile(title: Text('Row $i'))]),
            ],
          ),
        ),
      ),
    );
    final bar = find.byType(CollapsingTitleBar);
    for (var y = 0.0; y <= 160; y += 4) {
      scroll.jumpTo(y);
      await t.pump();
      final title = t.getRect(find.text('Settings'));
      final header = t.getRect(find.descendant(of: bar, matching: find.byType(Material)).first);
      // Fully inside the bar: never clipped under it or pushed out of it.
      expect(title.top, greaterThanOrEqualTo(header.top - 0.5), reason: 'at $y');
      expect(title.bottom, lessThanOrEqualTo(header.bottom + 0.5), reason: 'at $y');
      expect(title.height, greaterThan(10), reason: 'at $y');
    }
  });
}
