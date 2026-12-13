import 'package:flutter_test/flutter_test.dart';
import 'package:mysms/engine.dart';
import 'package:mysms/screens/bills.dart';

Bill bill({double? total = 1999, double? min, int due = 20000, String biller = 'HDFC Bank Credit Card', bool manual = false}) =>
    Bill({
      'id': 1, 'biller': biller, 'kind': 'CREDIT_CARD', 'totalDue': total, 'minDue': min,
      'dueEpochDay': due, 'paidAmount': 0, 'manual': manual, 'repeat': 'MONTHLY',
    });

Map<String, Object?> auto(double amount, int day, [String currency = 'INR']) =>
    {'amount': amount, 'currency': currency, 'dateEpochDay': day};

void main() {
  test('auto-debit of the bill amount near the due date pays the bill', () {
    expect(autoDebitFor(bill(), [auto(1999, 20002)]), isNotNull);
  });

  test('other amounts, far dates and foreign currency do not match', () {
    expect(autoDebitFor(bill(), [auto(499, 20000)]), isNull);
    expect(autoDebitFor(bill(), [auto(1999, 20009)]), isNull);
    expect(autoDebitFor(bill(), [auto(1999, 20000, 'USD')]), isNull);
  });

  test('display name drops the kind the second line shows, but not for bills named by hand', () {
    expect(bill().displayName, 'HDFC Bank');
    expect(bill(biller: 'My Credit Card', manual: true).displayName, 'My Credit Card');
  });
}
