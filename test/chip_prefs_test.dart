import 'package:flutter_test/flutter_test.dart';
import 'package:mysms/engine.dart';

void main() {
  test('first run: Bills and Spam hidden, opens on All, old order kept', () {
    final p = ChipPrefs.fromJson(null, [InboxChip.ALL, InboxChip.OTP, InboxChip.PERSONAL]);
    expect(p.visible.take(3), ['ALL', 'OTP', 'PERSONAL']);
    expect(p.visible, isNot(contains('BILLS')));
    expect(p.visible, isNot(contains('SPAM')));
    expect(p.defaultChip, 'ALL');
  });

  test('custom chips round-trip and show in the row', () {
    final c = CustomChip(id: 'x', name: 'Work', senders: ['AX-ACME'], keywords: ['invoice']);
    final p = ChipPrefs.fromJson(null, InboxChip.values).copyWith(custom: [c], order: ['c:x', 'PERSONAL']);
    final back = ChipPrefs.fromJson(p.toJson(), InboxChip.values);
    expect(back.custom.single.keywords, ['invoice']);
    expect(back.visible[1], 'c:x');
    expect(back.labelOf('c:x'), 'Work');
  });

  test('messages removed from a chip are remembered', () {
    final c = CustomChip(id: 'x', name: 'Lounge', keywords: ['lounge']).copyWith(excluded: [42, 7]);
    final p = ChipPrefs.fromJson(null, InboxChip.values).copyWith(custom: [c]);
    final back = ChipPrefs.fromJson(p.toJson(), InboxChip.values).custom.single;
    expect(back.excluded, [42, 7]);
    expect(back.keywords, ['lounge']);
  });

  test('hiding the default chip, or Spam as default, falls back to All', () {
    final p = ChipPrefs.fromJson(null, InboxChip.values).copyWith(defaultChip: 'OTP');
    expect(p.copyWith(hidden: {...p.hidden, 'OTP'}).defaultChip, 'ALL');
    final spam = ChipPrefs.fromJson(p.copyWith(hidden: {}, defaultChip: 'SPAM').toJson(), InboxChip.values);
    expect(spam.defaultChip, 'ALL');
  });
}
