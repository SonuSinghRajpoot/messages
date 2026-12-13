import 'package:flutter_test/flutter_test.dart';
import 'package:mysms/engine.dart';

Account acct(String biller, String ref, {String? name, bool manual = false}) =>
    Account({'key': '$biller|$ref', 'biller': biller, 'kind': 'CREDIT_CARD', 'accountRef': ref, 'name': name, 'manual': manual});

void main() {
  final all = [
    acct('SBI Card Credit Card', '••4821', name: 'SBI Cashback'),
    acct('SBI Card Credit Card', '••5310', name: 'SBI Prime'),
    acct('HDFC Bank Credit Card', '••1111'),
  ];

  test('auto-debits and balances get the name of the same bank and card', () {
    expect(Account.nameFor(all, 'SBI Card', '4821'), 'SBI Cashback');
    expect(Account.nameFor(all, 'SBI Card', 'XX5310'), 'SBI Prime');
  });

  test('no name for another bank, unnamed cards or too few digits', () {
    expect(Account.nameFor(all, 'ICICI Bank', '4821'), isNull);
    expect(Account.nameFor(all, 'HDFC Bank', '1111'), isNull);
    expect(Account.nameFor(all, 'SBI Card', '21'), isNull);
  });

  test('bills use the saved name', () {
    final b = Bill({'id': 1, 'biller': 'SBI Card Credit Card', 'kind': 'CREDIT_CARD', 'dueEpochDay': 1, 'accountRef': '••4821', 'nickname': 'SBI Cashback'});
    expect(b.displayName, 'SBI Cashback');
    expect(b.title, 'SBI Cashback ••4821');
  });
}
