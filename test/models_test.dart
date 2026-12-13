import 'package:flutter_test/flutter_test.dart';
import 'package:mysms/engine.dart';

void main() {
  test('rupees use Indian grouping', () {
    expect(Fmt.rupees(1499), '₹1,499');
    expect(Fmt.rupees(125000), '₹1,25,000');
    expect(Fmt.rupees(8400.5), '₹8,400.50');
  });

  test('reminder minutes format as 12-hour time', () {
    expect(Fmt.minutes(540), '9:00 AM');
    expect(Fmt.minutes(14 * 60), '2:00 PM');
    expect(Fmt.minutes(0), '12:00 AM');
    expect(Fmt.minutes(12 * 60 + 5), '12:05 PM');
  });

  test('bill parses engine map', () {
    final b = Bill({
      'id': 7,
      'biller': 'HDFC Credit Card',
      'kind': 'CREDIT_CARD',
      'accountRef': '4821',
      'totalDue': 14610.0,
      'minDue': 731.0,
      'dueEpochDay': 20500,
      'paidAmount': 0.0,
      'paidAt': null,
      'repeat': 'MONTHLY',
      'amountText': 'Total ₹14,610 · Min ₹731',
      'dueText': '2 days overdue',
      'daysUntil': -2,
    });
    expect(b.isPaid, false);
    expect(b.overdue, true);
    expect(b.title, 'HDFC ••4821');
    expect(b.repeat, BillRepeat.MONTHLY);
    expect(b.kindLabel, 'Credit card');
  });

  test('chips map to categories', () {
    expect(InboxChip.ALL.category, isNull);
    expect(InboxChip.OTP.category, Category.OTP);
    expect(InboxChip.SPAM.label, 'Spam');
  });
}
